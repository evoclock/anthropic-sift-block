#!/usr/bin/env python3
# Companion to AUDIT.md. Beacon and cookie checks are read-only.
# "archive" creates a new private archive and never overwrites an existing one.
import os, sys

usage = "Usage: python3 audit-anthropic-sift.py {beacons|cookies|archive}"
if len(sys.argv) != 2 or sys.argv[1] not in ("beacons", "cookies", "archive"):
    sys.exit(usage)

home_dir = os.path.expanduser("~")
if sys.platform == "darwin":
    default = os.path.join(home_dir, "Library", "Application Support", "Claude")
else:
    default = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(home_dir, ".config"), "Claude")
os.environ.setdefault("CLAUDE_DESKTOP_DIR", default)

if sys.argv[1] == 'beacons':
    import os, re
    from email.utils import parsedate_to_datetime

    root = os.path.join(os.environ["CLAUDE_DESKTOP_DIR"], "Cache", "Cache_Data")
    # Beacon summaries only count image requests; the --check scan covers any path.
    beacon = re.compile(rb"https?://s-cdn\.anthropic\.com/images/[^\x00-\x20?]+\?[^\x00-\x20]+")
    date = re.compile(rb"(?im)(?:^|[\x00\r\n])date:\s*([A-Z][a-z]{2}, \d{2} [A-Z][a-z]{2} \d{4} \d{2}:\d{2}:\d{2} GMT)")
    seen, dates = {}, []
    for base, _, names in os.walk(root):
        for name in names:
            try:
                with open(os.path.join(base, name), "rb") as f:
                    data = f.read()
            except OSError:
                print("Could not read one cache file.")
                continue
            matches = beacon.findall(data)
            if matches:
                dates += [parsedate_to_datetime(d.decode("ascii")) for d in date.findall(data)]
            for url in matches:
                if url in seen:
                    continue
                parts = [p for p in url.decode("latin-1").split("?", 1)[1].split("&") if p]
                seen[url] = (parts, dict(p.partition("=")[::2] for p in parts))

    for i, (parts, params) in enumerate(seen.values(), 1):
        lengths = " ".join(k + "_len=" + (str(len(params[k])) if k in params else "absent")
                           for k in ("ui", "uu", "S"))
        print(f"beacon {i}: params={len(parts)} {lengths} title_present={'yes' if params.get('t') else 'no'}")
    print("unique beacons:", len(seen))
    if dates:
        # Dates only: exact times could be matched against server logs.
        print("earliest HTTP date:", min(dates).strftime("%Y-%m-%d"))
        print("latest HTTP date:  ", max(dates).strftime("%Y-%m-%d"))

if sys.argv[1] == 'cookies':
    import os, glob, shutil, sqlite3, tempfile
    from pathlib import Path

    home = Path.home()
    desktop = Path(os.environ["CLAUDE_DESKTOP_DIR"])
    if os.uname().sysname == "Darwin":
        base = home / "Library/Application Support"
        chrome = [base / "Google/Chrome"]
        brave = [base / "BraveSoftware/Brave-Browser"]
        firefox = [base / "Firefox/Profiles"]
    else:
        base = Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config")
        chrome = [base / "google-chrome", home / "snap/chromium/common/chromium",
                  home / ".var/app/com.google.Chrome/config/google-chrome"]
        brave = [base / "BraveSoftware/Brave-Browser",
                 home / "snap/brave/current/.config/BraveSoftware/Brave-Browser",
                 home / ".var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser"]
        firefox = [home / ".mozilla/firefox", home / "snap/firefox/common/.mozilla/firefox",
                   home / ".var/app/org.mozilla.firefox/.mozilla/firefox"]

    paths = [(desktop / "Cookies", False), (desktop / "Network/Cookies", False)]
    for root in chrome + brave:
        paths += [(Path(p), False) for pattern in ("*/Cookies", "*/Network/Cookies")
                  for p in sorted(glob.glob(str(root / pattern)))]
    for root in firefox:
        paths += [(Path(p), True) for p in sorted(glob.glob(str(root / "*/cookies.sqlite")))]

    def browser_name(root):
        s = str(root).lower()
        if "brave" in s:
            return "Brave"
        if "firefox" in s or ".mozilla" in s:
            return "Firefox"
        return "Chrome"

    # Report protected browser directories, which glob otherwise skips.
    for root in chrome + brave + firefox:
        try:
            os.listdir(root)
        except FileNotFoundError:
            pass
        except OSError:
            print(browser_name(root) + ": access denied")

    # Only Anthropic and Claude domains are reported. Sift's __ssid cookie is
    # also set by many unrelated websites, so it is not reported for other domains.
    anthropic_domains = ("claude.ai", "claude.com", "anthropic.com")
    domains = anthropic_domains

    def on_domain(host, names):
        h = host.lower().lstrip(".")
        return any(h == d or h.endswith("." + d) for d in names)

    def profile_dir(path):
        return path.parent.parent if path.parent.name == "Network" else path.parent

    # Label each cookie database by browser and a generic profile number, so
    # that profile directory names (which can contain personal names) are not printed.
    labels = {}
    counters = {}
    for path, _ in paths:
        if path == desktop / "Cookies" or path == desktop / "Network/Cookies" or desktop in path.parents:
            labels[path] = "Claude Desktop"
            continue
        browser = browser_name(path)
        key = (browser, str(profile_dir(path)))
        if key not in counters:
            counters[browser] = counters.get(browser, 0) + 1
            counters[key] = counters[browser]
        labels[path] = f"{browser} profile {counters[key]}"
    found = 0
    for path, is_firefox in paths:
        try:
            if not path.is_file():
                continue
            found += 1
            with tempfile.TemporaryDirectory(prefix="cookie-audit-") as tmp:
                copy = Path(tmp) / "cookies.sqlite"
                shutil.copyfile(path, copy)
                for suffix in ("-wal", "-journal"):
                    side = Path(str(path) + suffix)
                    if side.is_file():
                        shutil.copyfile(side, str(copy) + suffix)
                con = sqlite3.connect(copy)
                try:
                    query = ("SELECT host, name FROM moz_cookies" if is_firefox
                             else "SELECT host_key, name FROM cookies")
                    rows = con.execute(query).fetchall()
                finally:
                    con.close()
            hits = sorted({(h, n) for h, n in rows if on_domain(h, domains)})
            print(labels[path] + f": {len(hits)} matching cookies")
            for h, n in hits:
                print(f"  {h}  {n}")
        except (OSError, sqlite3.Error) as e:
            print(labels[path] + f": could not read ({type(e).__name__})")
    if not found:
        print("No readable cookie databases found.")

if sys.argv[1] == 'archive':
    sys.argv = [sys.argv[0], os.environ["CLAUDE_DESKTOP_DIR"], os.path.join(home_dir, "quarantine", "claude-evidence")]
    os.umask(0o077)
    import os, sys, zipfile, hashlib

    src, out = sys.argv[1:]
    if not os.path.isdir(src):
      sys.exit("Claude Desktop data folder not found.")
    os.makedirs(out, mode=0o700, exist_ok=True)
    os.chmod(out, 0o700)
    dest = os.path.join(out, "claude-desktop.zip")
    if os.path.lexists(dest):
        sys.exit("Archive already exists; nothing changed.")
    with os.fdopen(os.open(dest, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as f:
      with zipfile.ZipFile(f, "w", zipfile.ZIP_DEFLATED) as z:
          for base, dirs, files in os.walk(src):
              dirs[:] = [d for d in dirs if not os.path.islink(os.path.join(base, d))]
              for name in files:
                  p = os.path.join(base, name)
                  if os.path.isfile(p) and not os.path.islink(p):
                      z.write(p, os.path.join("Claude", os.path.relpath(p, src)))
    with zipfile.ZipFile(dest) as z:
      if z.testzip() is not None:
          sys.exit("Archive verification failed.")
    h = hashlib.sha256()
    with open(dest, "rb") as f:
      for chunk in iter(lambda: f.read(1024 * 1024), b""):
          h.update(chunk)
    with open(os.path.join(out, "SHA256SUMS.txt"), "w") as f:
      f.write(h.hexdigest() + "  claude-desktop.zip\n")
    print("Archive written and verified; checksum saved to SHA256SUMS.txt.")
