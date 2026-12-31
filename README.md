# anthropic-sift-block

Check for and block Sift tracking on macOS and Linux if you use claude.ai or Claude Desktop. This repository also includes audit checks and templates for requesting your data or filing a complaint with a regulator.

By **evoclock**. Released under the [Apache License 2.0](LICENSE).

[How it works](#how-it-works) · [Why blocks miss it](#why-path-or-vendor-domain-blocks-miss-it) · [Usage](#usage) · [Hardening](#hardening) · [Optional extra block](#optional-extra-block) · [Auditing](#auditing) · [Templates](#sar-and-complaint-templates) · [Limits](#limits) · [Spyware assessment](#why-we-call-this-spyware) · [Credits](#credits) · [License](#license)

## Quick start

Download or clone this repository. Read the script before you run it:

```bash
bash block-anthropic-sift.sh
```

The script uses `/bin/bash`. It works with the bash 3.2 that ships with macOS and with Linux bash. Blocking needs no extra tools. The diagnostic checks use `dig` and `openssl` if available. On some Linux distributions they come in the `dnsutils` (or `bind-utils`) and `openssl` packages.

Only answer `y` when you want to change `/etc/hosts`. Anything else leaves it unchanged. Running the script again does not add a duplicate block.

<details><summary><strong>How it works</strong></summary>

## How it works

### What is happening

The claude.ai web app and the Claude Desktop app load a script from `s-cdn.anthropic.com`. The script has been served from different paths, including `/s.js` and `/js/s-122.js` (the latter was live on 31 December 2026). That name is a DNS alias (a **CNAME**) for `b-0.hexagon-cdn.com`. The server's TLS certificate is issued to **Sift Science, Inc.** Sift is a fraud-detection company, and Anthropic lists it as a subprocessor for fraud and abuse detection.

This is called **CNAME cloaking**. Because the browser sees an `anthropic.com` address, the request looks as if it belongs to Anthropic. Tools that only look at the requested name can miss the other company behind it.

The script bundles FingerprintJS 2 and refers to `hexagon-analytics.com`. It sends beacons to `s-cdn.anthropic.com/images/<number>.gif` containing:

- `t=`: the title of the page or chat;
- `u=`: the page URL;
- `ui`, `uu` and `S`: identifiers;
- about 75–79 parameters. David Bellamy's [captured beacon](https://github.com/DavidBellamy/claude-sift-beacon-evidence) has about 75 fingerprint parameters; our two captured beacons each had 77 parameters in total; [@krismatterz reported](https://x.com/krismatterz/status/2138429362756292837) 78–79 parameters per beacon.

Sift also uses a device cookie named `__ssid`. We found beacons sent from the sign-in page, before anyone logged in.

### What the script does

1. **Checks where the address goes.** It looks up the CNAME of `s-cdn.anthropic.com` with `dig` and prints the subject of the TLS certificate. This makes one connection to that server. After blocking, the certificate check may print nothing because the connection is blocked.
2. **Counts cached beacons.** It searches the Claude Desktop cache for `s-cdn.anthropic.com/images/` and prints only the number of matching files. It does not print their contents.
   - macOS: `~/Library/Application Support/Claude/Cache/Cache_Data`
   - Linux: `~/.config/Claude/Cache/Cache_Data`

   If neither folder exists, this step prints nothing. Zero files does not prove that nothing was sent: caches expire and can be cleared.
3. **Asks before editing `/etc/hosts`.** If you agree, it uses `sudo` to append the following lines and then flushes the DNS cache. If `/etc/hosts` does not end with a newline, it adds one first. If the write fails, it reports the failure and does not flush the DNS cache. It refuses to edit `/etc/hosts` if it is a symbolic link.

```text
# Sift CNAME block
0.0.0.0 s-cdn.anthropic.com
0.0.0.0 b-0.hexagon-cdn.com
0.0.0.0 hexagon-analytics.com
0.0.0.0 cdn.sift.com
0.0.0.0 cdn.siftscience.com
:: s-cdn.anthropic.com
:: b-0.hexagon-cdn.com
:: hexagon-analytics.com
:: cdn.sift.com
:: cdn.siftscience.com
```

The `::` lines block the same names over IPv6.

4. **Checks the result.** It resolves the name with `ping` and reminds you to check your browser.

The `/etc/hosts` file maps names to addresses on your own computer. Mapping these names to `0.0.0.0` and `::` prevents programs that use the system's name resolution from reaching them. It does not include Anthropic's main `claude.ai` or `api.anthropic.com` hosts.

</details>

<details><summary><strong>Why path or vendor-domain blocks miss it</strong></summary>

## Why path or vendor-domain blocks miss it

![Sift loading from s-cdn.anthropic.com/js/s-122.js despite blocks on Sift domains and /s.js](docs/img/krismatterz-sift-s-122.jpg)

*Screenshot: [@krismatterz on X, 31 Dec 2026](https://x.com/krismatterz/status/2138429362756292837).* Kris reported that Sift was still active "after the 28 December patch". We have not verified that claim. We verified that `s-cdn.anthropic.com/js/s-122.js` was live on 31 December 2026 behind the same CNAME to Sift (`b-0.hexagon-cdn.com`).

- **Blocking a vendor's domain can miss the alias.** A rule that matches only the requested domain, such as `sift.com` or `siftscience.com`, does not match. The browser requests `s-cdn.anthropic.com`, and DNS resolves the CNAME in the background. A blocker must inspect the CNAME itself to catch this.
- **Blocking one file path breaks when the file moves.** A URL or path rule for `s-cdn.anthropic.com/s.js` does not block `s-cdn.anthropic.com/js/s-122.js`.
- **Blocking the whole hostname covers every path.** The `/etc/hosts` entries added by this script map `s-cdn.anthropic.com` to `0.0.0.0` and `::`, regardless of which file or URL path an app requests.

</details>

<details><summary><strong>Usage</strong></summary>

## Usage

### Run the default block

Follow the quick start to check for Sift and apply the default block.

### Preview without making changes

```bash
echo N | bash block-anthropic-sift.sh
```

### Check for changes

Use `--check` to look for changes without modifying system settings. This mode requires Python 3.9 or later and `dig`.

```bash
bash block-anthropic-sift.sh --check
```

This mode:

1. Looks up the current CNAME chain of `s-cdn.anthropic.com`.
2. Warns if that name no longer resolves locally to a blocking address.
3. Scans Claude Desktop's `Cache` and `Code Cache/js`, including gzip-compressed responses, for Sift and Hexagon markers and any URL on `s-cdn.anthropic.com`, regardless of script path.
4. Identifies each matching cached resource by its cache key. Partitioned keys such as `_dk_https://claude.ai https://claude.ai https://s-cdn.anthropic.com/...` are handled, so the resource is the last URL in the key, not the page that loaded it.
5. Lists the hostnames of matching cached resources and referenced Sift domains, and flags hostnames outside the standard block list. Other `anthropic.com` subdomains found in matching entries are checked by CNAME, so a new alias that points to Sift or Hexagon is reported. Anthropic's own hosts, such as `claude.ai`, are listed as first-party and do not cause a warning.
6. Reports a failed DNS lookup (timeout or resolver error) separately from a missing CNAME.

It prints hostnames only, not full URLs, titles or identifiers. It does not use `sudo` or change any files. Set `CLAUDE_DESKTOP_DIR` to scan a nonstandard Claude Desktop data folder. Exit status is `0` when there are no warnings and `1` when there are warnings. A missing `python3` or invalid arguments return an error.

A cached Claude page may itself mention Sift, so an unfamiliar hostname is a prompt to investigate, not proof that the hostname belongs to Sift. **Do not block `claude.ai` on the basis of this warning alone.** Compressed data other than gzip, such as Brotli, may not be detected.

### Verify the block

```bash
ping -c 1 s-cdn.anthropic.com
grep -n 'Sift CNAME block' /etc/hosts
```

The first line of the `ping` output should show `0.0.0.0`, or `127.0.0.1` on some Linux systems. The ping itself is expected to fail or show no reply. `dig +short s-cdn.anthropic.com` still shows the real DNS answer because `dig` queries DNS directly and ignores `/etc/hosts`.

Then restart your browser and open `https://s-cdn.anthropic.com/js/s-122.js`, or any other path on `s-cdn.anthropic.com`.

- **Blocked:** the browser shows a connection error, such as `ERR_CONNECTION_REFUSED`, `ERR_ADDRESS_INVALID` or `ERR_NAME_NOT_RESOLVED` in Chrome, Brave and Edge, or "Unable to connect" in Firefox.
- **Not blocked:** the script loads, or the browser shows an HTTP error page such as "404 Not Found" or "403 Forbidden". An HTTP error page means the browser reached the server, even though the page did not load normally. The file name can change, so a 404 alone does not show that the block works.

If the script loads or an HTTP error page appears, the browser is probably using secure DNS (DNS over HTTPS) or a proxy that bypasses `/etc/hosts`. Turn off secure DNS in that browser, or configure your secure DNS provider to block these domains. Repeat on every computer and user setup where you want the block.

### Undo

```bash
bash block-anthropic-sift.sh --unblock
```

This lists the lines it would remove and describes the change it will make. It changes nothing unless you answer `y`. Before removing anything, it asks for `sudo` and then checks again that `/etc/hosts` has not changed. It saves the previous file as `/etc/hosts.bak-anthropic-sift-<timestamp>`, so an existing backup is never overwritten, and flushes the DNS cache. It removes only the marked block, including its IPv6 (`::`) lines, and leaves unrelated entries alone. It refuses to edit `/etc/hosts` if it is a symbolic link.

You can also edit `/etc/hosts` with `sudo` and delete the block by hand.

</details>

<details><summary><strong>Hardening</strong></summary>

## Hardening

These measures are optional. None are installed automatically. Set these browser policies only on a computer you administer. Browsers will indicate that they are managed. Check existing policies first. Merge settings into existing files where needed. To undo a change, remove only the settings you added.

### 1. Stop browsers from bypassing the hosts file with secure DNS

Disabling secure DNS makes the browser use local and system DNS, but DNS queries then depend on the system's own DNS transport. Alternatively, keep secure DNS enabled and set the browser to use a DNS provider that already filters Sift.

**Linux: Chrome, Chromium and Brave.** Create a file named `anthropic-sift-doh.json` in the browser's policy directory:

| Browser | Directory |
| --- | --- |
| Chrome | `/etc/opt/chrome/policies/managed/` |
| Chromium | `/etc/chromium/policies/managed/` |
| Brave | `/etc/brave/policies/managed/` |

```json
{ "DnsOverHttpsMode": "off" }
```

For example, for Chrome, the following creates the policy only if you confirm, and refuses to overwrite an existing file:

```bash
(
  d=/etc/opt/chrome/policies/managed
  f="$d/anthropic-sift-doh.json"
  if [ -e "$f" ] || [ -L "$f" ]; then
    echo "$f already exists. Nothing changed."
    exit 1
  fi
  printf 'Create %s to disable DNS over HTTPS in Chrome? [y/N] ' "$f"
  read -r answer
  case "$answer" in
    y|Y)
      sudo mkdir -p "$d" &&
      printf '%s\n' '{ "DnsOverHttpsMode": "off" }' | sudo tee "$f" >/dev/null &&
      sudo chmod 644 "$f"
      ;;
    *) echo "No changes made." ;;
  esac
)
```

To undo it, use `sudo rm` on that specific file. Restart the browser and check `chrome://policy` or `brave://policy`. Chromium packages such as Snap or Flatpak may use different directories.

**Firefox on Linux.** Create or merge `/etc/firefox/policies/policies.json`. The same file can be placed in the `distribution` folder of the Firefox installation directory. Flatpak uses a different location.

```json
{
  "policies": {
    "DNSOverHTTPS": {
      "Enabled": false,
      "Locked": true
    }
  }
}
```

This corresponds to `network.trr.mode = 5`. Check `about:policies` after restarting. To undo, remove this policy. A less extensive option is to leave DNS over HTTPS enabled and add the known Sift hostnames to the policy's `ExcludedDomains` list, which sends those lookups to the system resolver.

**macOS.** Deploy a configuration profile for the relevant browser:

| Browser | Preference domain and settings |
| --- | --- |
| Chrome | `com.google.Chrome`: `DnsOverHttpsMode` = `off` |
| Microsoft Edge | `com.microsoft.Edge`: `DnsOverHttpsMode` = `off` |
| Brave | `com.brave.Browser`: `DnsOverHttpsMode` = `off` |
| Firefox | `org.mozilla.firefox`: `EnterprisePoliciesEnabled` = true, and `DNSOverHTTPS` with `Enabled` = false and `Locked` = true |

Microsoft lists Edge's `DnsOverHttpsMode` policy for Windows, macOS and Android, but not Linux. On a personal computer, you can instead turn off secure DNS in each browser's settings. Remove the configuration profile to undo a managed setting.

Disabling browser secure DNS does not control proxies or VPNs. An HTTP or SOCKS proxy, or a VPN, may resolve hostnames on its own side. Check the browser and operating system for proxy settings, and apply the same domain blocks on any proxy you control. Test in the actual browser by opening `https://s-cdn.anthropic.com/js/s-122.js` and confirming that it, and any other path on that host, fails with a connection error rather than showing an HTTP error page (see [Verify the block](#verify-the-block)); add uBlock Origin filters for known URLs as another layer.

References: [Chrome DNS policy](https://chromeenterprise.google/policies/dns-over-https-mode/), [Chromium Linux policies](https://www.chromium.org/administrators/linux-quick-start/), [Brave policies](https://support.brave.app/hc/en-us/articles/360039248271-Group-Policy), [Edge DNS policy](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/dnsoverhttpsmode), [Firefox DNS policy](https://firefox-admin-docs.mozilla.org/reference/policies/dnsoverhttps/), [Firefox policy locations](https://firefox-admin-docs.mozilla.org/guides/policies-configuration/).

### 2. Claude Desktop

Claude Desktop uses Electron, which uses Chromium's network stack. [Electron's documentation](https://www.electronjs.org/docs/latest/api/app) says its built-in resolver is enabled by default on macOS and disabled by default on Windows and Linux. It also documents secure DNS mode `automatic` as the default. In that mode, secure DNS can be tried first, with fallback to ordinary DNS.

A static check of the main `app.asar` from one archived macOS copy of Claude Desktop (version 5.11492.2, Electron 45.2.1) found no call to `configureHostResolver`. That check did not observe live network traffic and does not establish the behaviour of other versions or other bundled components. Do not assume that browser policies apply to Claude Desktop.

Because the behaviour can vary, use a DNS filter on your router as well, and check that filter's query logs while using Claude Desktop. If you need certainty that Claude Desktop sends nothing, do not run it.

### 3. Block aliases by their DNS target

If Anthropic uses a new hostname that still points to Sift, a DNS filter that inspects CNAME records can block the new hostname. Add these domains to the denylist:

- `hexagon-cdn.com`
- `hexagon-analytics.com`
- `cdn.sift.com`
- `cdn.siftscience.com`
- `s-cdn.anthropic.com`

Keep the explicit `s-cdn.anthropic.com` entry as well.

| Filter | Setup |
| --- | --- |
| Pi-hole | Add the domains as denied domains. An exact denied domain does not match subdomains, so add regex filters for the Sift domains: `(^\|\.)hexagon-cdn\.com$` and `(^\|\.)hexagon-analytics\.com$`. These match each domain and all of its subdomains, such as `b-0.hexagon-cdn.com`. On Pi-hole v6, enable `dns.CNAMEdeepInspect` with `sudo pihole-FTL --config dns.CNAMEdeepInspect true`. See [Pi-hole configuration](https://docs.pi-hole.net/ftldns/configfile/). |
| AdGuard Home | Under **Filters → Custom filtering rules**, add `||hexagon-cdn.com^`, `||hexagon-analytics.com^` and the other domains in the same form. AdGuard Home checks CNAME records in DNS responses. See the [AdGuard Home FAQ](https://adguard-dns.io/kb/adguard-home/faq/). |
| NextDNS | Add the domains to the Denylist. Add newly discovered aliases too, and check the NextDNS logs to confirm which requests are blocked. See [NextDNS domain lists](https://docs.nextdns.io/api-reference/profiles/domain-lists). |

**Local dnsmasq or Unbound.** Standard rules in these resolvers block queries for the names you list. A response that aliases a different hostname to a blocked Sift domain can still be returned. Use one of the filters above if you need CNAME inspection. If you already run dnsmasq or Unbound, you can still use them to block known names and their subdomains.

dnsmasq:

```ini
address=/s-cdn.anthropic.com/
address=/hexagon-cdn.com/hexagon-analytics.com/
address=/cdn.sift.com/cdn.siftscience.com/
```

These lines return NXDOMAIN for those domains and their subdomains. Test the configuration with `dnsmasq --test`. See the [dnsmasq manual](https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html).

Unbound:

```text
server:
  local-zone: "s-cdn.anthropic.com." always_nxdomain
  local-zone: "hexagon-cdn.com." always_nxdomain
  local-zone: "hexagon-analytics.com." always_nxdomain
  local-zone: "cdn.sift.com." always_nxdomain
  local-zone: "cdn.siftscience.com." always_nxdomain
```

Test with `unbound-checkconf`. See the [Unbound manual](https://unbound.docs.nlnetlabs.nl/en/latest/manpages/unbound.conf.html).

A local resolver only has an effect when the operating system or router sends DNS queries to it. If you use a local resolver, make it listen only on the local loopback address unless other devices are meant to use it. Record the previous DNS settings so you can restore them. If the local resolver stops while the system depends on it, DNS lookups will fail. DNS filtering also does not stop Sift from being served through the same hostname as claude.ai itself; in that case, content blocking or not using the service is required.

### 4. Schedule daily checks

**Optional daily check on macOS.** Save the following as `~/Library/LaunchAgents/org.evoclock.anthropic-sift-check.plist`. Replace the path placeholders with absolute paths. launchd may not be able to access scripts or logs in protected folders such as Desktop or Documents.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>org.evoclock.anthropic-sift-check</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>/ABSOLUTE/PATH/block-anthropic-sift.sh</string>
    <string>--check</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
  </dict>
  <key>StartCalendarInterval</key>
  <dict>
    <key>Hour</key><integer>10</integer>
    <key>Minute</key><integer>0</integer>
  </dict>
  <key>StandardOutPath</key>
  <string>/ABSOLUTE/PATH/anthropic-sift-check.log</string>
  <key>StandardErrorPath</key>
  <string>/ABSOLUTE/PATH/anthropic-sift-check.log</string>
</dict>
</plist>
```


Review the log file, which can grow over time and contains the check output. Enable the job with:

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/org.evoclock.anthropic-sift-check.plist
```

Remove it with `launchctl bootout gui/$(id -u)/org.evoclock.anthropic-sift-check` and delete the plist.

**Optional daily check on Linux.** Save `~/.config/systemd/user/anthropic-sift-check.service`:

```ini
[Unit]
Description=Check Anthropic Sift blocking

[Service]
Type=oneshot
ExecStart=/bin/bash %h/path/to/block-anthropic-sift.sh --check
```

Save `~/.config/systemd/user/anthropic-sift-check.timer`:

```ini
[Unit]
Description=Daily check of Anthropic Sift blocking

[Timer]
OnCalendar=daily
Persistent=true

[Install]
WantedBy=timers.target
```

Adjust the script path, then enable the timer:

```bash
systemctl --user daemon-reload
systemctl --user enable --now anthropic-sift-check.timer
journalctl --user -u anthropic-sift-check.service
```

Remove it with `systemctl --user disable --now anthropic-sift-check.timer`, then delete both unit files and run `systemctl --user daemon-reload`.

### Advanced note: IP addresses and firewalls

Blocking Sift by IP address with `pf` on macOS or `nftables` on Linux is not recommended. Sift can be hosted on shared content delivery networks and change addresses. Blocking those addresses or wider ranges can also block unrelated sites, and stale address lists can miss new servers. Prefer domain-based and CNAME-aware filtering.

### Other ways to block it

**uBlock Origin on Firefox.** Firefox lets uBlock Origin look up the CNAME and block a request when the underlying name is blocked. Chrome's extension platform, including Manifest V3, does not give blockers the same CNAME uncloaking. On Chrome you can still block the visible hostname directly. Add these under uBlock Origin's **My filters**:

```text
||s-cdn.anthropic.com^
||hexagon-cdn.com^
||hexagon-analytics.com^
||cdn.sift.com^
||cdn.siftscience.com^
```

See [uBlock Origin's comparison of Firefox and other browsers](https://github.com/gorhill/uBlock/wiki/uBlock-Origin-works-best-on-Firefox). Browser filters may not cover Claude Desktop; use `/etc/hosts` or a DNS filter for that.

**DNS filtering for a whole network.** Add the same domains to your denylist:

- **Pi-hole:** add them as denied domains. To cover subdomains, add the regex filters `(^\|\.)hexagon-cdn\.com$` and `(^\|\.)hexagon-analytics\.com$`. Keep [CNAME deep inspection](https://docs.pi-hole.net/ftldns/configfile/#cnames) enabled. On Pi-hole v6: `sudo pihole-FTL --config dns.CNAMEdeepInspect true`.
- **NextDNS:** add them to the Denylist. NextDNS inspects CNAME chains; see its [CNAME cloaking blocklist](https://github.com/nextdns/cname-cloaking-blocklist).

Make sure your devices and browsers actually use that DNS filter.

</details>

<details><summary><strong>Optional extra block</strong></summary>

## Optional extra block

### Anthropic telemetry and Datadog

This block is **not** part of the default script block. Leave these entries out unless you specifically want to try blocking this additional telemetry.

- `a-api.anthropic.com`: In our DNS and TLS check on 31 December 2026, this name had an A record pointing to an Anthropic address. It was not a CNAME, and its certificate was issued for `a-api.anthropic.com`. We therefore treat the telemetry sent to it as **first-party**; DNS and TLS did not show CNAME cloaking to a third party. A saved copy of Claude Desktop contained references to this hostname.
- Datadog: Saved copies of Claude Desktop, its data, and Claude Code data contained references to Datadog, including `us5.datadoghq.com` and `http-intake.logs.us5.datadoghq.com`. These stored references do not show whether any data was actually sent. Datadog is separate from Sift.

**Warning:** Blocking these hosts may affect Claude features, diagnostics or other app behaviour. Blocking Datadog also affects other apps on the same computer that use those Datadog hosts.

```text
0.0.0.0 a-api.anthropic.com
0.0.0.0 us5.datadoghq.com
0.0.0.0 api.us5.datadoghq.com
0.0.0.0 http-intake.logs.us5.datadoghq.com
```

To use this optional block, edit `/etc/hosts` yourself with `sudo`, add the lines above under a separate comment such as `# Optional Anthropic and Datadog block`, and flush the DNS cache. The hosts file matches exact names, so other Datadog hostnames are not covered. Remove these lines by hand to undo the extra block; `--unblock` removes only the default Sift block.

</details>

<details><summary><strong>Auditing</strong></summary>

## Auditing

See [AUDIT.md](AUDIT.md) for extra audit checks and redacted examples. Run [audit-anthropic-sift.py](audit-anthropic-sift.py) for the longer checks.

</details>

<details><summary><strong>SAR and complaint templates</strong></summary>

## SAR and complaint templates

- [templates/sar-anthropic.md](templates/sar-anthropic.md): Request your data from Anthropic under UK or EU GDPR
- [templates/complaint-ico-uk.md](templates/complaint-ico-uk.md): Complaint to the UK Information Commissioner's Office
- [templates/complaint-eu-dpa.md](templates/complaint-eu-dpa.md): Complaint to an EU data protection authority, with a note for Switzerland

Nothing here is legal advice. Remove any personal information before sharing output publicly.

</details>

<details><summary><strong>Limits</strong></summary>

## Limits

- Blocking only affects future connections. It does not delete data already sent, and it does not remove cookies or device identifiers already stored on your computer.
- Cancelling a Claude subscription or deleting Claude Code does not stop these requests while you open claude.ai or Claude Desktop. The tracking is in the web app and the desktop app, and it can start before sign-in.
- Blocking Sift may affect fraud checks, sign-in or other Claude features. Another option is not to open claude.ai or Claude Desktop.
- The hosts file matches exact names only. Anthropic could change the hostname or the way the script is delivered.
- A browser or app using its own DNS resolver, secure DNS or a proxy may bypass `/etc/hosts`. Verify in the browser you use.

- **This repository blocks Sift only.** Anthropic has also shipped its own fingerprinting code in Claude Desktop, called Glistening Summit (`cai_glistening_summit`, component `SendBrowserReport`). It is written to read browser and device details, including graphics card and canvas data, and to report them to `claude.ai` itself, so a hosts file cannot block it without blocking Claude entirely. Reports say Anthropic switched it off in Desktop 20.3155.2 and removed it from later builds. Whether it runs on the claude.ai website is unconfirmed. Anthropic's earlier native check, Umber Finch, shows that this can change between releases without notice. Sources: [MACCUS](https://maccus.fr/en/claude-desktop-sift-glistening-summit/), [0-Day Chronicles](https://blog.jayakrishnancp.com/post/anthropic-umber-finch-glistening-summit-sift-claude-fingerprinting).
- **Blocking is a mitigation, not a fix.** Anthropic controls what its apps and website load and can add new tracking at any time. The only reliable way to avoid Anthropic's tracking and fingerprinting is to stop using Anthropic products, including claude.ai, Claude Desktop and the mobile apps, and to close your account.

</details>

<details><summary><strong>Why we call this spyware</strong></summary>

## Why we call this spyware

The EU ePrivacy Directive, which UK PECR implements, describes this kind of code directly. [Recital 24 of Directive 2002/58/EC](https://eur-lex.europa.eu/legal-content/EN/TXT/HTML/?uri=CELEX:32002L0058) says:

> So-called spyware, web bugs, hidden identifiers and other similar devices can enter the user's terminal without their knowledge in order to gain access to information, to store hidden information or to trace the activities of the user and may seriously intrude upon the privacy of these users. The use of such devices should be allowed only for legitimate purposes, with the knowledge of the users concerned.

The US National Institute of Standards and Technology [defines spyware](https://csrc.nist.gov/glossary/term/spyware) as "software that is secretly or surreptitiously installed into an information system to gather information on individuals or organizations without their knowledge; a type of malicious code."

Sift's script is served from an `anthropic.com` address that hides the third party behind it, reads dozens of device characteristics, sets a persistent device identifier, and fires before sign-in. In our view, that matches those descriptions. Article 5(3) of the ePrivacy Directive and regulation 6 of PECR prohibit storing or reading device information without valid consent or a strictly necessary basis. The GDPR's transparency, lawfulness and data-minimisation principles (Articles 5, 6 and 13) apply to the data collected. Anthropic says these tools prevent fraud. Regulators and courts decide whether that justifies their use. That's why this repository includes [access-request](templates/sar-anthropic.md) and complaint templates. This section is our assessment, not legal advice.

See [Hardening](#hardening) for ways to detect changed hostnames and reduce bypasses.

To remove stored identifiers, clear site data for `claude.ai`, `claude.com` and `anthropic.com` in each browser. This signs you out of those sites. If you want to keep evidence, audit first.

</details>

<details><summary><strong>Credits</strong></summary>

## Credits

Repository by **evoclock**. Screenshot by **@krismatterz**.

Further evidence and reporting:

- [David Bellamy's Claude Sift beacon evidence](https://github.com/DavidBellamy/claude-sift-beacon-evidence), with the core audit for your own cache.
- [KireiStudios: What Claude Desktop sends before you sign in](https://www.willitrunai.com/lab/investigations/claude-desktop-telemetry-before-sign-in).
- [Lukasz Olejnik on requesting your data from Anthropic](https://x.com/lukOlejnik/status/2138545520297611300).
- [@krismatterz on the s-122.js Sift script](https://x.com/krismatterz/status/2138429362756292837).

</details>

<details><summary><strong>License</strong></summary>

## License

See the [Apache License 2.0](LICENSE).

</details>
