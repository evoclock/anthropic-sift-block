# Additional Sift audit checks

Start with [David Bellamy's repository](https://github.com/DavidBellamy/claude-sift-beacon-evidence) for the core cache audit. Examples below are from our checks on macOS (`mac-1`, `mac-2`) and Linux (`linux-1`, `gpu-1`, `gpu-2`), shown in the format of these commands. Missing cached data does not prove that nothing was sent.

Commands run in bash or zsh. Run them from this repository's folder; checks 3, 4 and 8 use `audit-anthropic-sift.py` and require Python 3.9 or later. Checks 1–7 do not change your data; check 4 uses temporary copies that are deleted afterwards.

Select the Claude Desktop data folder:

```bash
export CLAUDE_DESKTOP_DIR="$HOME/.config/Claude"
if [ "$(uname -s)" = "Darwin" ]; then
  export CLAUDE_DESKTOP_DIR="$HOME/Library/Application Support/Claude"
fi
```

On Linux with a custom `XDG_CONFIG_HOME`, set `CLAUDE_DESKTOP_DIR` to `$XDG_CONFIG_HOME/Claude`.

## 1. CNAME and certificate

Check which company serves the script; this makes one connection to that server.

```bash
dig +short CNAME s-cdn.anthropic.com
echo | openssl s_client -connect s-cdn.anthropic.com:443 -servername s-cdn.anthropic.com 2>/dev/null \
  | openssl x509 -noout -subject -issuer
```

**Example output — mac-1, before blocking:**

```text
b-0.hexagon-cdn.com.
subject= /C=US/ST=California/L=San Francisco/O=Sift Science, Inc./CN=b-0.hexagon-cdn.com
issuer= /C=US/O=DigiCert Inc/CN=DigiCert Global G2 TLS RSA SHA256 2020 CA1
```

The certificate check usually prints nothing after blocking.

## 2. HTTP cache and code cache

Count files referring to Sift in the HTTP cache and the separate compiled JavaScript cache.

```bash
for d in "$CLAUDE_DESKTOP_DIR/Cache" "$CLAUDE_DESKTOP_DIR/Code Cache/js"; do
  if [ -d "$d" ]; then
    n=$(LC_ALL=C grep -a -r -l -E 's-cdn\.anthropic\.com/|hexagon-cdn\.com|hexagon-analytics\.com' "$d" 2>/dev/null | wc -l | tr -d ' ')
    printf '%s: %s files\n' "$d" "$n" | sed "s|$HOME|$(dirname "$HOME")/<user>|g"
  fi
done
```

**Example output — mac-1:**

```text
/Users/<user>/Library/Application Support/Claude/Cache: 3 files
/Users/<user>/Library/Application Support/Claude/Code Cache/js: 1 files
```

## 3. Beacon summary

Show parameter counts and identifier lengths without printing values; a 36-character `ui` indicates a full account UUID.

```bash
python3 audit-anthropic-sift.py beacons
```

**Example output — mac-1:**

```text
beacon 1: params=77 ui_len=absent uu_len=36 S_len=32 title_present=yes
beacon 2: params=77 ui_len=absent uu_len=36 S_len=32 title_present=yes
unique beacons: 2
earliest HTTP date: 2026-11-13
latest HTTP date:   2026-11-13
```

Manual inspection showed that these beacons sent the titles `Claude` and `Sign in or create an account | Claude.ai`. No cached beacons were found on `mac-2`, `linux-1`, `gpu-1` or `gpu-2`.

## 4. Cookies

List cookie names and domains in Claude Desktop, Chrome, Brave and Firefox; cookie values are not queried.

```bash
python3 audit-anthropic-sift.py cookies
```

**Example output — tracking cookies:**

```text
mac-1
Claude Desktop: 2 matching cookies
  .claude.ai  __ssid
  claude.ai   anthropic-device-id
Chrome profile 1: could not read (PermissionError)

mac-2
Claude Desktop: 2 matching cookies
  .claude.ai  __ssid
  claude.ai   anthropic-device-id
Chrome profile 1: 2 matching cookies
  .claude.ai  __ssid
  claude.ai   anthropic-device-id
Firefox profile 1: 2 matching cookies
  .claude.ai  __ssid
  claude.ai   anthropic-device-id

linux-1, gpu-1, gpu-2
Claude Desktop: 0 matching cookies
```

Only cookies on `claude.ai`, `claude.com`, `anthropic.com` and their subdomains are reported. `__ssid` cookies set by other websites are not listed. Browser profiles are labelled with generic numbers, not their directory names, and no file paths are printed. The mac-2 excerpt omits other cookies for the same domains. On mac-1, macOS denied access to Chrome, so those cookies remain unverified. Close your browsers first for a consistent copy.

## 5. Device-ID files

Check for Claude Desktop device identifier files without reading them.

```bash
for f in "$CLAUDE_DESKTOP_DIR/ant-did" "$CLAUDE_DESKTOP_DIR/ant-device-registry.json"; do
  if [ -e "$f" ]; then
    echo "$(basename "$f"): present"
  else
    echo "$(basename "$f"): not found"
  fi
done
```

**Example output — mac-1 and mac-2:**

```text
ant-did: present
ant-device-registry.json: present
```

## 6. Claude Code CLI

Check for Claude Code and its local data without starting it.

```bash
if command -v claude >/dev/null 2>&1; then echo "claude: on PATH"; else echo "claude: not on PATH"; fi
for name in .local/share/claude/versions .local/bin/claude .claude .claude.json; do
  if [ -e "$HOME/$name" ] || [ -L "$HOME/$name" ]; then echo "~/$name: present"
  else echo "~/$name: not found"; fi
done
```

**Example output — linux-1:**

```text
claude: on PATH
~/.local/share/claude/versions: present
~/.local/bin/claude: present
~/.claude: present
~/.claude.json: present
```

## 7. Redact output before sharing

Print cached beacon URLs with every parameter value redacted, including identifiers, titles and URLs.

```bash
LC_ALL=C grep -a -r -h -o -E 'https?://s-cdn\.anthropic\.com/images/[^[:space:][:cntrl:]]+' \
  "$CLAUDE_DESKTOP_DIR/Cache/Cache_Data" 2>/dev/null \
  | LC_ALL=C sed -E 's/([?&][^=&]+)=[^&[:space:]]*/\1=<REDACTED>/g'
```

**Example output — mac-1, selected parameters:**

```text
https://s-cdn.anthropic.com/images/<n>.gif?S=<REDACTED>&uu=<REDACTED>&t=<REDACTED>&u=<REDACTED>
```

Each value is redacted up to the next `&` or whitespace, or to the end of the line. Quotes, `#` and other characters inside a value are redacted with it, so text after them cannot leak.

To redact only the identifiers, titles and URLs (`S`, `ui`, `uu`, `t` and `u`) with a filter based on David Bellamy's, use `LC_ALL=C sed -E 's/([?&](S|ui|uu|t|u)=)[^&[:space:]]*/\1<REDACTED>/g'` instead. That version leaves other parameter values visible.

Inspect the output and remove usernames, hostnames and IP addresses before sharing.

## 8. Optional private archive

Quit Claude Desktop and create a private archive; original files remain unchanged and symbolic links are skipped.

```bash
python3 audit-anthropic-sift.py archive
```

**Example output:**

```text
Archive written and verified; checksum saved to SHA256SUMS.txt.
```

The archive has permission `600` and is stored in `~/quarantine/claude-evidence`. Keep it private because it may contain login sessions and conversations.
