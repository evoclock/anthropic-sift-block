#!/bin/bash
# block-anthropic-sift.sh - check for and block Anthropic's Sift tracking (s-cdn.anthropic.com, a CNAME to Sift's hexagon-cdn.com).
# Works on macOS and Linux. Read-only check first, then asks before editing /etc/hosts (needs sudo).
# Usage: bash block-anthropic-sift.sh [--check | --unblock]
set -u

flush_dns() {
  if [ "$(uname -s)" = "Darwin" ]; then sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder
  else sudo resolvectl flush-caches 2>/dev/null || true; fi
}

show_path() {
  case "$1" in
    "$HOME") printf '~\n' ;;
    "$HOME"/*) printf '~%s\n' "${1#"$HOME"}" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

if [ "$#" -gt 0 ]; then
  case "$1" in
    --check)
      [ "$#" -eq 1 ] || { echo "Usage: bash block-anthropic-sift.sh [--check | --unblock]" >&2; exit 2; }
      command -v python3 >/dev/null 2>&1 || { echo "--check requires python3." >&2; exit 2; }
python3 - <<'PY'
import os, re, sys, subprocess, zlib
from shutil import which

home = os.path.expanduser("~")
if sys.platform == "darwin":
    default = os.path.join(home, "Library", "Application Support", "Claude")
else:
    default = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(home, ".config"), "Claude")
root = os.environ.get("CLAUDE_DESKTOP_DIR") or default
known = {
    "s-cdn.anthropic.com", "b-0.hexagon-cdn.com", "hexagon-cdn.com",
    "hexagon-analytics.com", "cdn.sift.com", "cdn.siftscience.com",
}
target_suffixes = ("hexagon-cdn.com", "hexagon-analytics.com", "sift.com", "siftscience.com")
# Anthropic's own hosts. A cached page from one of these can refer to Sift;
# that is not a new Sift alias.
first_party_exact = {
    "claude.ai", "www.claude.ai", "claude.com", "www.claude.com",
    "anthropic.com", "www.anthropic.com", "api.anthropic.com", "a-api.anthropic.com",
    "console.anthropic.com", "docs.anthropic.com", "support.anthropic.com",
}
block_addrs = ("0.0.0.0", "127.0.0.1", "::", "::1")

# Strict DNS hostname: labels of letters, digits and hyphens, no leading or
# trailing hyphen, at least two labels, at most 253 characters.
label = r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"
host_re = re.compile(r"^" + label + r"(?:\." + label + r")+$")

def valid_host(h):
    return len(h) <= 253 and host_re.fullmatch(h) is not None

def suffix(host, domains):
    return any(host == d or host.endswith("." + d) for d in domains)

blocked = set()
try:
    with open("/etc/hosts", encoding="utf-8", errors="replace") as f:
        for line in f:
            fields = line.split("#", 1)[0].split()
            if len(fields) >= 2 and fields[0] in block_addrs:
                blocked.update(x.lower().rstrip(".") for x in fields[1:])
except OSError:
    print("WARNING: could not read /etc/hosts.")

warnings = 0
def warn(msg):
    global warnings
    warnings += 1
    print("WARNING: " + msg)

def run(cmd):
    # Returns (returncode, stdout, stderr), or None on timeout or failure to start.
    try:
        p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           stdin=subprocess.DEVNULL, timeout=8)
        return p.returncode, p.stdout.decode("utf-8", "replace"), p.stderr.decode("utf-8", "replace")
    except (OSError, subprocess.TimeoutExpired):
        return None

have_dig = which("dig") is not None
# Some dig versions accept "--" before the name; the BIND dig on macOS does not.
dig_dashdash = False
if have_dig:
    probe = run(["dig", "-h"])
    dig_dashdash = probe is not None and "--" in (probe[1] + probe[2])

dns_cache = {}
def lookup(name):
    # Returns (state, cname targets). state is one of:
    # ok, nxdomain, error, invalid.
    if not valid_host(name):
        return "invalid", []
    cmd = ["dig", "+time=2", "+tries=1", "+noall", "+comments", "+answer", "CNAME", name + "."]
    if dig_dashdash:
        cmd.insert(-1, "--")
    res = run(cmd)
    if res is None:
        return "error", []
    rc, out, err = res
    text = out + "\n" + err
    if rc != 0 or "timed out" in text or "no servers could be reached" in text:
        return "error", []
    m = re.search(r"status:\s*([A-Z]+)", text)
    if not m:
        return "error", []
    status = m.group(1)
    if status == "NXDOMAIN":
        return "nxdomain", []
    if status != "NOERROR":
        return "error", []
    targets = []
    for line in out.splitlines():
        fields = line.split()
        if len(fields) >= 5 and fields[3].upper() == "CNAME":
            t = fields[4].lower().rstrip(".")
            if valid_host(t):
                targets.append(t)
    return "ok", targets

def cnames(host):
    # Returns (chain, state). state is ok, nxdomain, error or invalid.
    host = host.lower().rstrip(".")
    if host in dns_cache:
        return dns_cache[host]
    chain = []
    current = host
    state = "ok"
    for _ in range(8):
        state, targets = lookup(current)
        if state != "ok":
            break
        nxt = next((t for t in targets if t != current), None)
        if not nxt or nxt in chain or nxt == host:
            break
        chain.append(nxt)
        current = nxt
    if state in ("nxdomain", "invalid") and chain:
        state = "ok"
    dns_cache[host] = (chain, state)
    return chain, state

def system_status(host):
    if not valid_host(host):
        return "unknown"
    # A subprocess bounds the time spent in the operating system's resolver.
    code = ("import socket,sys\n"
            "try:\n"
            " print(' '.join(sorted(set(x[4][0] for x in socket.getaddrinfo(sys.argv[1],443,type=socket.SOCK_STREAM)))))\n"
            "except socket.gaierror:\n"
            " print('UNRESOLVED')\n")
    res = run([sys.executable, "-c", code, host])
    if res is None or res[0] != 0:
        return "unknown"
    vals = set(res[1].split())
    if not vals:
        return "unknown"
    if vals == {"UNRESOLVED"}:
        return "unresolved"
    if vals.issubset(set(block_addrs) | {"::ffff:0.0.0.0", "::ffff:127.0.0.1"}):
        return "blocked"
    return "reachable"

print("== DNS")
host = "s-cdn.anthropic.com"
status = system_status(host)
if not have_dig:
    chain, state = [], "error"
    warn("dig is not installed; the DNS lookup was skipped.")
else:
    chain, state = cnames(host)
    if chain:
        print(host + " -> " + " -> ".join(chain))
    elif state == "ok":
        print(host + ": no CNAME returned")
    elif state == "nxdomain":
        print(host + ": NXDOMAIN (the name does not exist in DNS, or a DNS filter blocks it)")
    else:
        warn("The DNS lookup for " + host + " failed (timeout or resolver error); this is not the same as no CNAME.")
if chain and not any(suffix(c, target_suffixes) for c in chain):
    warn("The CNAME no longer points to a known Sift domain.")
elif state == "ok" and not chain:
    if status in ("blocked", "unresolved"):
        print(host + ": no CNAME visible; the name is blocked or filtered locally.")
    else:
        warn("No CNAME was returned; Anthropic may be delivering the script differently, or DNS may be filtering it.")

if status == "blocked":
    print(host + ": blocked by local resolution")
elif status == "unresolved":
    print(host + ": does not resolve locally (may be blocked by DNS filtering)")
elif status == "unknown":
    warn("Could not check local resolution for " + host + ".")
else:
    warn(host + " does not resolve to a blocking address such as 0.0.0.0.")

print("== Claude Desktop cache")
marker = re.compile(rb"hexagon-cdn\.com|hexagon-analytics\.com|sift science|siftscience\.com|cdn\.sift\.com|(?:^|[^a-z0-9.-])sift\.com|s-cdn\.anthropic\.com(?:/|\b)", re.I)
url_re = re.compile(rb"https?://([A-Za-z0-9._-]+)(?::[0-9]+)?(?:[/?#][^\x00-\x20]*)?")
simple_magic = b"\x30\x5c\x72\xa7\x1b\x6d\xfb\xfc"  # Chromium Simple Cache header
found = {}
scanned = 0
unreadable = 0

def decompressed(data):
    parts = [data]
    # Chromium can store compressed response bodies. Limit work per file.
    for magic, bits in ((b"\x1f\x8b\x08", 16 + zlib.MAX_WBITS),):
        pos = 0
        attempts = 0
        while attempts < 4:
            pos = data.find(magic, pos)
            if pos < 0:
                break
            attempts += 1
            try:
                dec = zlib.decompressobj(bits).decompress(data[pos:], 8 * 1024 * 1024)
                if dec:
                    parts.append(dec)
            except zlib.error:
                pass
            pos += len(magic)
    return parts

def hosts_in(blob):
    out = []
    for match in url_re.finditer(blob):
        h = match.group(1).decode("ascii", "replace").lower().strip(".").rstrip(".")
        if valid_host(h):
            out.append(h)
    return out

def resource_host(data):
    # The cached resource URL is the cache key, or the last URL in the key.
    # Partitioned keys look like: _dk_<top-level site> <frame site> <resource URL>
    key = None
    if data[:8] == simple_magic and len(data) >= 24:
        klen = int.from_bytes(data[12:16], "little")
        if 0 < klen <= 1024 * 1024 and len(data) >= 24 + klen:
            key = data[24:24 + klen]
    if key is None:
        # Fallback: the key is normally the first text in the entry.
        head = data[:8192]
        nul = head.find(b"\x00", 8)
        key = head[:nul] if nul > 0 else head
    hs = hosts_in(key)
    if hs:
        return hs[-1]
    hs = hosts_in(data[:4096])
    return hs[0] if hs else None

for sub in ("Cache", os.path.join("Code Cache", "js")):
    base = os.path.join(root, sub)
    if not os.path.isdir(base):
        print(sub + ": not found")
        continue
    for directory, dirs, files in os.walk(base):
        for name in files:
            path = os.path.join(directory, name)
            try:
                if os.path.islink(path) or not os.path.isfile(path):
                    continue
                with open(path, "rb") as f:
                    data = f.read(16 * 1024 * 1024)
            except OSError:
                unreadable += 1
                continue
            scanned += 1
            parts = decompressed(data)
            if not any(marker.search(p) for p in parts):
                continue
            primary = resource_host(data)
            if primary:
                found.setdefault(primary, set()).add("cached resource")

            # Also collect referenced Sift hostnames, without printing paths or query data.
            for p in parts:
                for h in hosts_in(p):
                    if suffix(h, target_suffixes + ("s-cdn.anthropic.com",)):
                        found.setdefault(h, set()).add("reference")
                    elif h.endswith(".anthropic.com"):
                        # A new alias under anthropic.com: checked by its CNAME below.
                        found.setdefault(h, set()).add("reference")

print("files scanned: " + str(scanned))
if unreadable:
    warn(str(unreadable) + " cache files could not be read.")

for h in sorted(found):
    roles = found[h]
    labels = []
    if h not in known:
        labels.append("not in the standard block list")
    ch, st = [], ("ok" if have_dig else "error")
    if h != host and h not in known and have_dig:
        ch, st = cnames(h)
        if ch:
            labels.append("CNAME " + " -> ".join(ch))

    direct = h in known or suffix(h, target_suffixes) or any(suffix(c, target_suffixes) for c in ch)
    if direct:
        if h in blocked:
            labels.append("in /etc/hosts as blocked")
        hstatus = system_status(h)
        labels.append(hstatus)
        if hstatus == "reachable":
            warn(h + " is not blocked locally.")
    elif h in first_party_exact or suffix(h, ("claude.ai", "claude.com")):
        # An ordinary page can contain a reference to Sift. Do not suggest
        # blocking the whole site, which may be claude.ai.
        labels.append("Anthropic first-party host; cached content refers to Sift (not a Sift alias)")
    elif st == "error":
        labels.append("DNS lookup failed")
        warn("Could not check whether " + h + " resolves to Sift (DNS timeout or error, or dig missing).")
    else:
        labels.append("review: cached content refers to Sift")
        warn(h + " served cached content containing Sift markers; inspect it before deciding whether to block.")
    print(h + ": " + ", ".join(labels))

if not found:
    print("No Sift markers found. This does not prove that no data was sent.")
print("== Result: " + (str(warnings) + " warning(s)" if warnings else "no warnings"))
sys.exit(1 if warnings else 0)
PY
      exit $?
      ;;
    --unblock)
      [ "$#" -eq 1 ] || { echo "Usage: bash block-anthropic-sift.sh [--check | --unblock]" >&2; exit 2; }
      ;;
    -h|--help)
      echo "Usage: bash block-anthropic-sift.sh [--check | --unblock]"
      echo "  (no option)  Check for Sift tracking and ask before adding a block to /etc/hosts."
      echo "  --check      Read-only check for changed DNS aliases and Sift markers in the Claude Desktop cache."
      echo "  --unblock    Remove the block added to /etc/hosts, after asking."
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: bash block-anthropic-sift.sh [--check | --unblock]" >&2
      exit 2
      ;;
  esac

  if [ -L /etc/hosts ]; then
    echo "/etc/hosts is a symbolic link. Refusing to edit it; remove the block by hand." >&2
    exit 1
  fi

  before=$(cksum < /etc/hosts) || { echo "Could not read /etc/hosts." >&2; exit 1; }

  # Select only known lines directly under a known marker. Stop at any other
  # line, so unrelated entries later in /etc/hosts are preserved.
  # Both the IPv4 (0.0.0.0) and IPv6 (::) lines are recognised.
  selected=$(awk '
    BEGIN {
      split("s-cdn.anthropic.com a-cdn.anthropic.com b-0.hexagon-cdn.com hexagon-analytics.com cdn.sift.com cdn.siftscience.com statsig.anthropic.com", a, " ")
      for (i in a) { known["0.0.0.0 " a[i]] = 1; known[":: " a[i]] = 1 }
    }
    {
      line = $0
      sub(/\r$/, "", line)
      if (inblock && (line in known)) {
        print NR
        next
      }
      inblock = 0
      if (line == "# Sift CNAME block" || line ~ /^# AI telemetry \/ Sift CNAME block \([0-9-]+\)$/) {
        print NR
        inblock = 1
      }
    }
  ' /etc/hosts) || { echo "Could not read /etc/hosts." >&2; exit 1; }

  if [ -z "$selected" ]; then
    echo "No Sift block found in /etc/hosts. Nothing to remove."
    exit 0
  fi

  echo "These lines would be removed from /etc/hosts:"
  SIFT_SELECTED="$selected" awk 'BEGIN { split(ENVIRON["SIFT_SELECTED"], a, " "); for (i in a) del[a[i]] = 1 } del[NR] { print NR ": " $0 }' /etc/hosts
  echo "Command: save a backup as /etc/hosts.bak-anthropic-sift-<timestamp>, then rewrite /etc/hosts without these lines (sudo)."

  read -r -p "Remove these lines from /etc/hosts now? [y/N] " a
  case "${a:-N}" in
    y|Y)
      # Authenticate first, so a password prompt cannot open a gap between
      # the checksum check and the edit.
      if ! sudo -v; then
        echo "sudo failed. /etc/hosts was not changed." >&2
        exit 1
      fi
      if [ -L /etc/hosts ]; then
        echo "/etc/hosts is a symbolic link. Refusing to edit it; remove the block by hand." >&2
        exit 1
      fi
      if [ "$before" != "$(cksum < /etc/hosts)" ]; then
        echo "/etc/hosts changed. Nothing removed; run --unblock again." >&2
        exit 1
      fi
      tmp=$(mktemp "${TMPDIR:-/tmp}/anthropic-sift-hosts.XXXXXX") || { echo "Could not create a temporary file." >&2; exit 1; }
      if ! SIFT_SELECTED="$selected" awk 'BEGIN { split(ENVIRON["SIFT_SELECTED"], a, " "); for (i in a) del[a[i]] = 1 } !del[NR]' /etc/hosts > "$tmp"; then
        rm -f "$tmp"
        echo "Could not prepare the new /etc/hosts. Nothing changed." >&2
        exit 1
      fi
      bak="/etc/hosts.bak-anthropic-sift-$(date +%Y%m%d%H%M%S)"
      n=1
      while [ -e "$bak" ] || [ -L "$bak" ]; do
        bak="/etc/hosts.bak-anthropic-sift-$(date +%Y%m%d%H%M%S)-$n"
        n=$((n + 1))
      done
      if ! sudo cp -p /etc/hosts "$bak"; then
        rm -f "$tmp"
        echo "Could not back up /etc/hosts. Nothing changed." >&2
        exit 1
      fi
      # Write into the existing file so its inode, owner and permissions stay.
      if sudo tee /etc/hosts < "$tmp" >/dev/null; then
        rm -f "$tmp"
        echo "Removed. Previous copy saved as $bak."
        flush_dns
      else
        rm -f "$tmp"
        echo "Could not edit /etc/hosts. The previous copy is $bak." >&2
        exit 1
      fi
      ;;
    *) echo "No changes made." ;;
  esac
  exit 0
fi

echo "== 1. Is s-cdn.anthropic.com really Sift?"
if command -v dig >/dev/null 2>&1; then
  dns_out=$(dig +time=2 +tries=1 +noall +comments +answer CNAME s-cdn.anthropic.com. 2>&1)
  dns_rc=$?
  dns_status=$(printf '%s\n' "$dns_out" | sed -n 's/.*status: \([A-Z]*\).*/\1/p' | head -1)
  if [ "$dns_rc" -ne 0 ] || [ -z "$dns_status" ] || printf '%s\n' "$dns_out" | grep -q 'timed out\|no servers could be reached'; then
    echo "DNS lookup failed (timeout or resolver error). This does not mean there is no CNAME."
  elif [ "$dns_status" = "NXDOMAIN" ]; then
    echo "s-cdn.anthropic.com: NXDOMAIN (the name does not exist in DNS, or a DNS filter blocks it)."
  elif [ "$dns_status" != "NOERROR" ]; then
    echo "DNS lookup failed (status $dns_status). This does not mean there is no CNAME."
  else
    cname=$(printf '%s\n' "$dns_out" | awk '$4 == "CNAME" { print $5 }')
    if [ -n "$cname" ]; then printf '%s\n' "$cname"; else echo "s-cdn.anthropic.com: no CNAME returned."; fi
  fi
else
  echo "dig is not installed; DNS lookup skipped."
fi
if command -v openssl >/dev/null 2>&1; then
  cert=$(echo | openssl s_client -connect s-cdn.anthropic.com:443 -servername s-cdn.anthropic.com 2>/dev/null | openssl x509 -noout -subject 2>/dev/null)
  cert_rc=$?
  if [ "$cert_rc" -eq 0 ] && [ -n "$cert" ]; then
    printf '%s\n' "$cert"
  else
    echo "Certificate check failed: no certificate received. The connection may be blocked, or the server may be unreachable."
  fi
else
  echo "openssl is not installed; certificate check skipped."
fi

echo "== 2. Sift beacons in the Claude Desktop cache (count only)"
if [ -n "${CLAUDE_DESKTOP_DIR:-}" ]; then
  cache_dirs="$CLAUDE_DESKTOP_DIR/Cache/Cache_Data"
elif [ "$(uname -s)" = "Darwin" ]; then
  cache_dirs="$HOME/Library/Application Support/Claude/Cache/Cache_Data"
else
  cache_dirs="${XDG_CONFIG_HOME:-$HOME/.config}/Claude/Cache/Cache_Data"
fi
for d in "$cache_dirs"; do
  [ -d "$d" ] && echo "$(show_path "$d"): $(LC_ALL=C grep -arl 's-cdn\.anthropic\.com/images/' "$d" 2>/dev/null | wc -l | tr -d ' ') beacon files"
done

echo "== 3. Block it in /etc/hosts"
if [ -L /etc/hosts ]; then
  echo "/etc/hosts is a symbolic link. Refusing to edit it; add the block by hand."
elif [ ! -r /etc/hosts ]; then
  echo "Could not read /etc/hosts." >&2
elif grep -q '^# Sift CNAME block$' /etc/hosts; then
  echo "already blocked"
else
  read -r -p "Add the block to /etc/hosts now? [y/N] " a
  case "${a:-N}" in
    y|Y)
      if ! sudo -v; then
        echo "sudo failed. /etc/hosts was not changed." >&2
        exit 1
      fi
      # If the file does not end with a newline, add one first so the block
      # does not merge with the last existing line.
      lead=""
      if [ -s /etc/hosts ] && [ "$(tail -c 1 /etc/hosts | od -An -tu1 | tr -d ' ')" != "10" ]; then
        lead="
"
      fi
      if printf '%s# Sift CNAME block\n0.0.0.0 s-cdn.anthropic.com\n0.0.0.0 b-0.hexagon-cdn.com\n0.0.0.0 hexagon-analytics.com\n0.0.0.0 cdn.sift.com\n0.0.0.0 cdn.siftscience.com\n:: s-cdn.anthropic.com\n:: b-0.hexagon-cdn.com\n:: hexagon-analytics.com\n:: cdn.sift.com\n:: cdn.siftscience.com\n' "$lead" | sudo tee -a /etc/hosts >/dev/null; then
        echo "Block added."
        flush_dns
      else
        echo "Could not add the block to /etc/hosts. Check /etc/hosts before trying again." >&2
        exit 1
      fi
      ;;
    *) echo "No changes made." ;;
  esac
fi

echo "== 4. Check (should show 0.0.0.0 or 127.0.0.1)"
ping -c1 s-cdn.anthropic.com 2>/dev/null | head -1
echo "If a browser uses secure DNS, open https://s-cdn.anthropic.com/js/s-122.js in it."
echo "Blocked: the browser shows a connection error, such as ERR_CONNECTION_REFUSED, ERR_ADDRESS_INVALID, ERR_NAME_NOT_RESOLVED or Unable to connect."
echo "Not blocked: the script loads, or the browser shows an HTTP error page such as 404 or 403. An HTTP error page means the browser reached the server."

# uBlock Origin (Firefox can uncloak CNAMEs) - add under My filters:
#   ||s-cdn.anthropic.com^
#   ||hexagon-cdn.com^
#   ||hexagon-analytics.com^
