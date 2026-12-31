# anthropic-sift-block

Use this script to check for Sift tracking and block it on macOS or Linux. It’s for people who use claude.ai or Claude Desktop. The repository also includes audit checks and templates for data requests and regulatory complaints.

By **evoclock**. Released under the [Apache License 2.0](LICENSE).

[How it works](#how-it-works) · [Why blocks miss it](#why-path-or-vendor-domain-blocks-miss-it) · [Usage](#usage) · [Hardening](#hardening) · [Optional extra block](#optional-extra-block) · [Auditing](#auditing) · [Templates](#sar-and-complaint-templates) · [Limits](#limits) · [Spyware assessment](#why-we-call-this-spyware) · [Credits](#credits) · [License](#license)

## Quick start

Download or clone this repository. Read the script before you run it:

```bash
bash block-anthropic-sift.sh
```

The script runs in `/bin/bash` on Linux and with the bash 3.2 that ships with macOS. You don’t need extra tools to block Sift. Diagnostics use `dig` and `openssl` when available. Some Linux distributions package them as `dnsutils` (or `bind-utils`) and `openssl`, respectively.

Answer `y` to let the script change `/etc/hosts`. Any other answer leaves the file untouched. Rerunning the script won’t duplicate the block.

<details><summary><strong>How it works</strong></summary>

## How it works

### What is happening

Both claude.ai and Claude Desktop load a script from `s-cdn.anthropic.com`. The script has appeared at several paths, including `/s.js` and `/js/s-122.js`. The latter was live on 31 December 2026.

DNS maps that hostname to `b-0.hexagon-cdn.com` through an alias called a **CNAME**. The server presents a TLS certificate issued to **Sift Science, Inc.** Sift is a fraud-detection company. Anthropic lists Sift as a subprocessor for fraud and abuse detection.

This setup is known as **CNAME cloaking**. The request looks first-party because the browser sees an `anthropic.com` address. A tool that checks only the requested name can miss the company behind the alias.

The script includes FingerprintJS 2. It also references `hexagon-analytics.com`. It sends roughly 75–79 parameters per beacon to `s-cdn.anthropic.com/images/<number>.gif`, including:

- `t=` for the page or chat title
- `u=` for the page URL
- `ui`, `uu` and `S` for identifiers

David Bellamy's [captured beacon](https://github.com/DavidBellamy/claude-sift-beacon-evidence) contains about 75 fingerprint parameters. Each of the two beacons we captured contained 77 parameters in total. [@krismatterz reported](https://x.com/krismatterz/status/2138429362756292837) 78–79 per beacon.

Sift uses `__ssid` as a device cookie. We observed beacons from the sign-in page before anyone signed in.

### What the script does

1. **Checks the DNS alias and certificate.** The script uses `dig` to look up the CNAME for `s-cdn.anthropic.com`. It connects to that server once to print the TLS certificate subject. If the block prevents the connection, the certificate check can return no output.
2. **Counts cached beacons.** The script searches the Claude Desktop cache for `s-cdn.anthropic.com/images/`. It prints a count of matching files, not their contents.
   - macOS: `~/Library/Application Support/Claude/Cache/Cache_Data`
   - Linux: `~/.config/Claude/Cache/Cache_Data`

   This check prints nothing if neither folder exists. A count of zero does not rule out past requests. Cache entries expire, and users can clear them.
3. **Asks before editing `/etc/hosts`.** If you confirm, the script uses `sudo` to append the lines below. It inserts a newline first if the file lacks one at the end. It flushes the DNS cache only after a successful write. If the write fails, it reports the error. It won’t edit `/etc/hosts` if it is a symbolic link.
4. **Checks the result.** The script uses `ping` to resolve the name. It then reminds you to test the block in your browser.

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

The `::` entries cover the same hostnames over IPv6.

Your computer uses `/etc/hosts` to map hostnames to addresses locally. The block sends these names to `0.0.0.0` and `::`, so programs using system name resolution cannot reach them. The block leaves `claude.ai` and `api.anthropic.com` alone.

</details>

<details><summary><strong>Why path or vendor-domain blocks miss it</strong></summary>

## Why path or vendor-domain blocks miss it

![Sift loading from s-cdn.anthropic.com/js/s-122.js despite blocks on Sift domains and /s.js](docs/img/krismatterz-sift-s-122.jpg)

*Screenshot: [@krismatterz on X, 31 Dec 2026](https://x.com/krismatterz/status/2138429362756292837).* Kris’s report says Sift remained active "after the 28 December patch". We haven’t verified that report. We did confirm that `s-cdn.anthropic.com/js/s-122.js` was live on 31 December 2026. It used the same CNAME to Sift (`b-0.hexagon-cdn.com`).

- **Vendor-domain rules can miss the alias.** The browser requests `s-cdn.anthropic.com`, not `sift.com` or `siftscience.com`. DNS follows the CNAME separately. To catch that alias using the underlying domain, the blocker must inspect the CNAME.
- **A path rule covers only the path it matches.** Blocking `s-cdn.anthropic.com/s.js` does not catch `s-cdn.anthropic.com/js/s-122.js`.
- **A hostname rule covers all paths.** The script maps `s-cdn.anthropic.com` to `0.0.0.0` and `::` in `/etc/hosts`. The file or path an app requests makes no difference.

</details>

<details><summary><strong>Usage</strong></summary>

## Usage

### Run the default block

Use the quick start to check for Sift, then confirm if you want to apply the default block.

### Preview without making changes

Run the checks and decline the edit automatically:

```bash
echo N | bash block-anthropic-sift.sh
```

### Check for changes

Run `--check` to look for changes and leave system settings alone. You need Python 3.9 or later and `dig`.

```bash
bash block-anthropic-sift.sh --check
```

The check:

1. Traces the current CNAME chain for `s-cdn.anthropic.com`.
2. Warns if the hostname no longer resolves on your computer to a blocking address.
3. Searches Claude Desktop's `Cache` and `Code Cache/js`, including gzip responses. It looks for Sift and Hexagon markers and any URL on `s-cdn.anthropic.com`, whatever the script path.
4. Uses the cache key to identify each matching resource. In partitioned keys like `_dk_https://claude.ai https://claude.ai https://s-cdn.anthropic.com/...`, the last URL identifies the resource, not the page that loaded it.
5. Lists hostnames from matching resources and Sift references. It flags names outside the standard block list. It checks the CNAMEs of other matching `anthropic.com` subdomains and reports new aliases to Sift or Hexagon. It lists Anthropic's own hosts, such as `claude.ai`, as first-party without raising a warning.
6. Distinguishes DNS failures (timeouts or resolver errors) from missing CNAME records.

The output contains hostnames, not full URLs, titles or identifiers. The check leaves files untouched and doesn’t call `sudo`. Set `CLAUDE_DESKTOP_DIR` if your Claude Desktop data lives somewhere else.

- Exit status `0` means no warnings. Status `1` means the check found warnings.
- If `python3` is missing or an argument is invalid, the check returns an error.
- A cached Claude page can mention Sift. Investigate unfamiliar hostnames before drawing conclusions about who owns them. **Do not block `claude.ai` based on this warning alone.**
- The scan can miss other compression formats, such as Brotli.

### Verify the block

```bash
ping -c 1 s-cdn.anthropic.com
grep -n 'Sift CNAME block' /etc/hosts
```

Look for `0.0.0.0` in the first line of `ping` output. On some Linux systems, look for `127.0.0.1` instead. Expect the ping itself to fail or get no reply.

`dig +short s-cdn.anthropic.com` will still show the actual DNS answer. That’s because `dig` asks DNS directly rather than consulting `/etc/hosts`.

Restart your browser. Open `https://s-cdn.anthropic.com/js/s-122.js` or another path on `s-cdn.anthropic.com`.

- **Blocked:** Look for a connection error. Chrome, Brave and Edge can show `ERR_CONNECTION_REFUSED`, `ERR_ADDRESS_INVALID` or `ERR_NAME_NOT_RESOLVED`. Firefox can show "Unable to connect".
- **Not blocked:** The browser loads the script or shows an HTTP error page, such as "404 Not Found" or "403 Forbidden". Either result means the browser reached the server. The file name can change, so don’t treat a 404 as proof of a block.

If the browser reaches the server, it’s likely using secure DNS (DNS over HTTPS) or a proxy that bypasses `/etc/hosts`. Disable secure DNS in that browser or set your secure DNS provider to block these domains. Repeat the setup on each computer and for each user setup that needs the block.

### Undo

```bash
bash block-anthropic-sift.sh --unblock
```

The script previews the change and lists the lines it would remove. Answer `y` to proceed. Any other answer leaves the file unchanged.

- The script asks for `sudo`, then checks again that `/etc/hosts` hasn’t changed.
- It saves the old file as `/etc/hosts.bak-anthropic-sift-<timestamp>` without overwriting an existing backup.
- It removes only the marked block, including the IPv6 (`::`) entries. It leaves unrelated entries untouched.
- It flushes the DNS cache after removal. It won’t edit `/etc/hosts` if the file is a symbolic link.

To undo the block manually, open `/etc/hosts` with `sudo` and delete the marked block.

</details>

<details><summary><strong>Hardening</strong></summary>

## Hardening

The script doesn’t install any of these optional settings. Apply browser policies only on computers you administer. The browser will show that it’s managed.

Review the current policies before making changes. Merge your settings into existing files where needed. When you revert a change, remove only what you added.

### 1. Stop browsers from bypassing the hosts file with secure DNS

With browser secure DNS off, the browser uses local and system DNS. The system then determines how to transport those queries. To keep browser secure DNS on, choose a provider that already filters Sift.

**Linux: Chrome, Chromium and Brave.** Create a file named `anthropic-sift-doh.json` in the browser's policy directory:

| Browser | Directory |
| --- | --- |
| Chrome | `/etc/opt/chrome/policies/managed/` |
| Chromium | `/etc/chromium/policies/managed/` |
| Brave | `/etc/brave/policies/managed/` |

```json
{ "DnsOverHttpsMode": "off" }
```

This Chrome example asks before creating the policy. It leaves any existing file untouched:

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

Restart the browser, then inspect `chrome://policy` or `brave://policy`. Chromium packages such as Snap or Flatpak can use different directories. To revert the change, remove only that file with `sudo rm`.

**Firefox on Linux.** Create `/etc/firefox/policies/policies.json` or merge the policy into the existing file. You can also place the file in the Firefox installation’s `distribution` folder. Flatpak keeps it elsewhere.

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

This policy sets `network.trr.mode = 5`. Restart Firefox and check `about:policies`. Remove the policy to revert the change.

To keep DNS over HTTPS for other sites, add the known Sift hostnames to the policy’s `ExcludedDomains` list instead. Firefox sends lookups for those names to the system resolver.

**macOS.** Deploy a configuration profile for the relevant browser:

| Browser | Preference domain and settings |
| --- | --- |
| Chrome | `com.google.Chrome`: `DnsOverHttpsMode` = `off` |
| Microsoft Edge | `com.microsoft.Edge`: `DnsOverHttpsMode` = `off` |
| Brave | `com.brave.Browser`: `DnsOverHttpsMode` = `off` |
| Firefox | `org.mozilla.firefox`: `EnterprisePoliciesEnabled` = true, and `DNSOverHTTPS` with `Enabled` = false and `Locked` = true |

Microsoft documents Edge’s `DnsOverHttpsMode` policy for Windows, macOS and Android. It does not list Linux. On a personal computer, you can turn off secure DNS in each browser instead. To undo the managed setting, remove its configuration profile.

Browser secure DNS settings do not control proxies or VPNs. An HTTP or SOCKS proxy or a VPN can look up hostnames on its own side.

- Look for proxy settings in both the browser and the operating system. Apply the same domain blocks to any proxy you control.
- Test in the browser you actually use. Open `https://s-cdn.anthropic.com/js/s-122.js` and another path on the same host. Expect a connection error on every path, not an HTTP error page. See [Verify the block](#verify-the-block).
- For another layer, add uBlock Origin filters for known URLs.

References: [Chrome DNS policy](https://chromeenterprise.google/policies/dns-over-https-mode/), [Chromium Linux policies](https://www.chromium.org/administrators/linux-quick-start/), [Brave policies](https://support.brave.app/hc/en-us/articles/360039248271-Group-Policy), [Edge DNS policy](https://learn.microsoft.com/en-us/deployedge/microsoft-edge-policies/dnsoverhttpsmode), [Firefox DNS policy](https://firefox-admin-docs.mozilla.org/reference/policies/dnsoverhttps/), [Firefox policy locations](https://firefox-admin-docs.mozilla.org/guides/policies-configuration/).

### 2. Claude Desktop

Claude Desktop runs on Electron and uses Chromium’s network stack. According to [Electron's documentation](https://www.electronjs.org/docs/latest/api/app), Electron enables its built-in resolver by default on macOS. The resolver is off by default on Windows and Linux. Electron’s default secure DNS mode is `automatic`. That mode can try secure DNS first and fall back to ordinary DNS.

We inspected the main `app.asar` in one archived macOS build of Claude Desktop (version 5.11492.2, Electron 45.2.1). The static check found no call to `configureHostResolver`. It didn’t inspect live traffic or establish how other versions or bundled components behave. Don’t count on browser policies covering Claude Desktop.

Behaviour can vary, so add a DNS filter on your router too. Watch its query logs while you use Claude Desktop. If you need to be certain that the app sends nothing, keep it closed.

### 3. Block aliases by their DNS target

Anthropic could use a new hostname that still points to Sift. A DNS filter that checks CNAME records can block the new alias. Denylist these domains:

- `hexagon-cdn.com`
- `hexagon-analytics.com`
- `cdn.sift.com`
- `cdn.siftscience.com`
- `s-cdn.anthropic.com`

List `s-cdn.anthropic.com` explicitly even if the filter follows its CNAME.

| Filter | Setup |
| --- | --- |
| Pi-hole | Deny the listed domains. Exact entries miss subdomains. Add `(^\|\.)hexagon-cdn\.com$` and `(^\|\.)hexagon-analytics\.com$` to match those domains and their subdomains, including `b-0.hexagon-cdn.com`. For Pi-hole v6, turn on `dns.CNAMEdeepInspect` with `sudo pihole-FTL --config dns.CNAMEdeepInspect true`. See [Pi-hole configuration](https://docs.pi-hole.net/ftldns/configfile/). |
| AdGuard Home | Add rules under **Filters → Custom filtering rules**. See the examples below. |
| NextDNS | Put these domains and any new aliases you find on the Denylist. Check the logs for the requests NextDNS blocked. See [NextDNS domain lists](https://docs.nextdns.io/api-reference/profiles/domain-lists). |

For **AdGuard Home**, add `||hexagon-cdn.com^` and `||hexagon-analytics.com^`. Use that form for the remaining domains. AdGuard Home inspects CNAMEs in DNS answers. See the [AdGuard Home FAQ](https://adguard-dns.io/kb/adguard-home/faq/).

**Local dnsmasq or Unbound.** Standard rules block queries for listed names. The resolver can still return a CNAME from a different hostname to a blocked Sift domain. Choose a filter above if you need it to inspect that CNAME. If you already use dnsmasq or Unbound, you can still block known names and their subdomains there.

dnsmasq:

```ini
address=/s-cdn.anthropic.com/
address=/hexagon-cdn.com/hexagon-analytics.com/
address=/cdn.sift.com/cdn.siftscience.com/
```

With these rules, dnsmasq returns NXDOMAIN for the listed domains and their subdomains. Run `dnsmasq --test` to check the configuration. See the [dnsmasq manual](https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html).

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

A local resolver can filter only the queries your operating system or router sends to it.

- Bind the resolver to the loopback address only, unless you intend to serve other devices.
- Write down your current DNS settings before replacing them. You’ll need them to switch back. If the resolver stops while your system relies on it, DNS lookups will fail.
- A DNS filter cannot distinguish Sift traffic from Claude traffic if both use the hostname claude.ai. In that case, use content blocking or stop using the service.

### 4. Schedule daily checks

**macOS.** To run the optional daily check, save this file as `~/Library/LaunchAgents/org.evoclock.anthropic-sift-check.plist`. Use absolute paths in place of the placeholders. Protected folders such as Desktop or Documents can prevent launchd from accessing the script or log.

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


Read the log for the check output. The file can grow over time. To enable the job, run:

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/org.evoclock.anthropic-sift-check.plist
```

To stop the job, run `launchctl bootout gui/$(id -u)/org.evoclock.anthropic-sift-check`. Then delete the plist.

**Linux.** For an optional daily check, save the service as `~/.config/systemd/user/anthropic-sift-check.service`:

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

Set the script path in the service file. Then run these commands to enable the timer and view the service log:

```bash
systemctl --user daemon-reload
systemctl --user enable --now anthropic-sift-check.timer
journalctl --user -u anthropic-sift-check.service
```

To remove the scheduled check:

1. Run `systemctl --user disable --now anthropic-sift-check.timer`.
2. Delete both unit files.
3. Run `systemctl --user daemon-reload`.

### Advanced note: IP addresses and firewalls

Prefer filtering by domain, with CNAME inspection, to blocking Sift IPs with `pf` on macOS or `nftables` on Linux. Sift can use shared content delivery networks. Its addresses can change. Blocking those IPs or broader ranges can cut off unrelated sites. An outdated list can miss new servers.

### Other ways to block it

**uBlock Origin on Firefox.** On Firefox, uBlock Origin can follow a CNAME and block a request if its target is on the block list. Chrome’s extension platform, including Manifest V3, does not offer blockers the same CNAME lookup. On Chrome, you can still block the hostname the browser requests. Add these rules to uBlock Origin’s **My filters**:

```text
||s-cdn.anthropic.com^
||hexagon-cdn.com^
||hexagon-analytics.com^
||cdn.sift.com^
||cdn.siftscience.com^
```

See [uBlock Origin's comparison of Firefox and other browsers](https://github.com/gorhill/uBlock/wiki/uBlock-Origin-works-best-on-Firefox). Browser filters don’t necessarily cover Claude Desktop. Use `/etc/hosts` or a DNS filter for the desktop app.

**Network-wide DNS filtering.** Put the same domains on your network filter’s denylist:

- **Pi-hole:** Deny the domains and use the regex filters above for subdomains. Leave [CNAME deep inspection](https://docs.pi-hole.net/ftldns/configfile/#cnames) enabled. On Pi-hole v6, use `sudo pihole-FTL --config dns.CNAMEdeepInspect true`.
- **NextDNS:** Put the domains on the Denylist. NextDNS follows CNAME chains. See its [CNAME cloaking blocklist](https://github.com/nextdns/cname-cloaking-blocklist).

Check that each device and browser sends its DNS queries to the filter.

</details>

<details><summary><strong>Optional extra block</strong></summary>

## Optional extra block

### Anthropic telemetry and Datadog

The script doesn’t block these hosts by default. Add them only if you want to try blocking the extra telemetry.

- **Anthropic:** On 31 December 2026, our DNS check found an A record for `a-api.anthropic.com` pointing to an Anthropic address. We found no CNAME. The TLS certificate was issued for `a-api.anthropic.com`. Neither check showed CNAME cloaking to a third party, so we treat this telemetry as **first-party**. A saved copy of Claude Desktop referenced the hostname.
- **Datadog:** Datadog is separate from Sift. Saved copies of Claude Desktop, Claude Desktop data and Claude Code data referenced Datadog hosts such as `us5.datadoghq.com` and `http-intake.logs.us5.datadoghq.com`. Those references don’t tell us whether anything was sent.

**Warning:** This extra block can affect Claude features, diagnostics or other app behaviour. Blocking the listed Datadog hosts also affects other apps on the computer that use them.

```text
0.0.0.0 a-api.anthropic.com
0.0.0.0 us5.datadoghq.com
0.0.0.0 api.us5.datadoghq.com
0.0.0.0 http-intake.logs.us5.datadoghq.com
```

1. Open `/etc/hosts` for editing with `sudo`.
2. Add the lines above under a separate comment, such as `# Optional Anthropic and Datadog block`.
3. Flush the DNS cache.

The hosts file matches exact names only. Other Datadog hostnames remain outside this block. Delete these lines by hand to undo it. The `--unblock` option removes only the default Sift block.

</details>

<details><summary><strong>Auditing</strong></summary>

## Auditing

[AUDIT.md](AUDIT.md) explains additional checks and includes redacted examples. Use [audit-anthropic-sift.py](audit-anthropic-sift.py) to run the longer checks.

</details>

<details><summary><strong>SAR and complaint templates</strong></summary>

## SAR and complaint templates

- [templates/sar-anthropic.md](templates/sar-anthropic.md): Request your data from Anthropic under UK or EU GDPR
- [templates/complaint-ico-uk.md](templates/complaint-ico-uk.md): Complaint to the UK Information Commissioner's Office
- [templates/complaint-eu-dpa.md](templates/complaint-eu-dpa.md): Complaint to an EU data protection authority, with a note for Switzerland

These materials do not constitute legal advice. Redact personal information before posting any output publicly.

</details>

<details><summary><strong>Limits</strong></summary>

## Limits

- **Past data stays put.** The block covers future connections only. It neither deletes data already sent nor clears existing cookies or device identifiers on your computer.
- **Tracking can start before sign-in.** Both the web app and desktop app can send these requests. Cancelling a subscription or deleting Claude Code won’t stop them if you still open claude.ai or Claude Desktop.
- **Blocking can affect features.** The block can interfere with fraud checks, sign-in or other Claude features. You can also choose not to open claude.ai or Claude Desktop.
- **Hostnames can change.** The hosts file matches only exact names. Anthropic could change the hostname or deliver the script another way.
- **Apps can bypass system name resolution.** An app or browser can bypass `/etc/hosts` by using its own resolver, secure DNS or a proxy. Test the block in the browser you use.

**The default block targets Sift only.** Anthropic also shipped its own fingerprinting code, Glistening Summit, in Claude Desktop (`cai_glistening_summit`, component `SendBrowserReport`). The code is designed to collect browser and device details, including graphics card and canvas data. It is designed to report those details to `claude.ai` itself. A hosts file can’t block that destination without blocking Claude entirely.

Reports say Anthropic switched Glistening Summit off in Desktop 20.3155.2 and removed it from later builds. We don’t know whether it runs on the claude.ai website. Umber Finch, Anthropic’s earlier native check, shows how this can change between releases without notice. See [MACCUS](https://maccus.fr/en/claude-desktop-sift-glistening-summit/) and [0-Day Chronicles](https://blog.jayakrishnancp.com/post/anthropic-umber-finch-glistening-summit-sift-claude-fingerprinting).

**Blocking is a mitigation, not a fix.** Anthropic controls what its apps and website load. It can add new tracking at any time. The only reliable way to avoid Anthropic’s tracking and fingerprinting is to close your account and stop using its products. That includes claude.ai, Claude Desktop and the mobile apps.

</details>

<details><summary><strong>Why we call this spyware</strong></summary>

## Why we call this spyware

UK PECR implements the EU ePrivacy Directive. [Recital 24 of Directive 2002/58/EC](https://eur-lex.europa.eu/legal-content/EN/TXT/HTML/?uri=CELEX:32002L0058) describes this kind of code:

> So-called spyware, web bugs, hidden identifiers and other similar devices can enter the user's terminal without their knowledge in order to gain access to information, to store hidden information or to trace the activities of the user and may seriously intrude upon the privacy of these users. The use of such devices should be allowed only for legitimate purposes, with the knowledge of the users concerned.

The US National Institute of Standards and Technology [defines spyware](https://csrc.nist.gov/glossary/term/spyware) as "software that is secretly or surreptitiously installed into an information system to gather information on individuals or organizations without their knowledge; a type of malicious code."

We think Sift’s script fits those descriptions:

- It loads from an `anthropic.com` address that conceals the third party.
- It reads dozens of device characteristics.
- It sets a persistent device identifier.
- It runs before sign-in.

Article 5(3) of the ePrivacy Directive and regulation 6 of PECR restrict storing or reading device information. They prohibit storing or reading that information without valid consent or a strictly necessary basis. The GDPR principles of transparency, lawfulness and data minimisation apply to the collected data (Articles 5, 6 and 13).

Anthropic says it uses these tools to prevent fraud. Whether that justifies their use is for regulators and courts to decide. We provide [access-request](templates/sar-anthropic.md) and complaint templates for that reason. This section is our assessment, not legal advice.

See [Hardening](#hardening) to spot hostname changes and limit ways to bypass the block.

If you want to preserve evidence, audit before clearing site data. To remove stored identifiers, clear the data for `claude.ai`, `claude.com` and `anthropic.com` in each browser. Clearing it signs you out of those sites.

</details>

<details><summary><strong>Credits</strong></summary>

## Credits

**evoclock** created the repository. **@krismatterz** supplied the screenshot.

Evidence and further reading:

- [David Bellamy's Claude Sift beacon evidence](https://github.com/DavidBellamy/claude-sift-beacon-evidence), with the core audit for your own cache.
- [KireiStudios: What Claude Desktop sends before you sign in](https://www.willitrunai.com/lab/investigations/claude-desktop-telemetry-before-sign-in).
- [Lukasz Olejnik on requesting your data from Anthropic](https://x.com/lukOlejnik/status/2138545520297611300).
- [@krismatterz on the s-122.js Sift script](https://x.com/krismatterz/status/2138429362756292837).

</details>

<details><summary><strong>License</strong></summary>

## License

This repository is released under the [Apache License 2.0](LICENSE).

</details>
