<div align="center">

# TinyBox

**One-click sing-box proxy installer and management panel for any VPS**

[![ShellCheck](https://github.com/Vesper36/tinybox/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/Vesper36/tinybox/actions/workflows/shellcheck.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/Vesper36/tinybox?sort=semver)](https://github.com/Vesper36/tinybox/releases)

[简体中文](README.md) | English

</div>

TinyBox is a pure-Bash deployment and management tool for [sing-box](https://github.com/SagerNet/sing-box). A single command detects the environment, tunes the system, installs the core, configures protocols, builds subscriptions and opens firewall ports. Day-to-day management happens in the `tinybox` (or `tb`) menu. It only manages files and services it created, coexists with other proxies on the same machine, and leaves the system as it found it when uninstalled.

**Why TinyBox**: multi-user quotas, traffic accounting, health checks, Telegram notifications, WARP routing, port hopping and multi-server subscriptions in one Bash tool, while **the only resident processes are sing-box itself and a ~1 MB busybox subscription server**: no web panel, no database, no resident nginx; Caddy runs only with a domain and cloudflared is downloaded only for an Argo node. Traffic is counted by kernel nftables counters and background work runs from a systemd timer every 5 minutes. On a 925 MB VPS with 5 protocols, 3 users and WARP routing enabled, sing-box stayed between 55 and 70 MB RSS.

## Contents

- [Features](#features)
- [Compared with similar tools](#compared-with-similar-tools)
- [Supported systems](#supported-systems)
- [Install modes](#install-modes) (quick / custom wizard / options)
- [Panel](#panel)
- [Command line](#command-line)
- [Subscriptions and clients](#subscriptions-and-clients)
- [Users and traffic](#users-and-traffic)
- [Monitoring and notifications](#monitoring-and-notifications)
- [Unlock checks, WARP and port hopping](#unlock-checks-warp-and-port-hopping)
- [Updates, snapshots and rollback](#updates-snapshots-and-rollback)
- [Domain and HTTPS](#domain-and-https)
- [NAT VPS](#nat-vps)
- [Optimization](#optimization)
- [Security and privacy](#security-and-privacy)
- [FAQ](#faq)
- [Uninstall](#uninstall)
- [Disclaimer](#disclaimer)
- [License](#license)

## Features

**Deployment**
- **Two install modes**: quick mode is one fully automatic command; custom mode is a tick-box wizard (dialog / whiptail with mouse clicks where the terminal allows, a text interface otherwise) for protocols, node names and ports, protocol options, feature modules, subscription layout and domain, ending with the equivalent command line. Every choice is also an option, and everything can be changed later with the same screens or `tinybox set`, rolled back on failure.
- **Two protocols by default**: VLESS + Reality + Vision (TCP 443) and Hysteria2 (UDP 443, Salamander obfuscation, self-signed certificate pinned with `pinSHA256`).
- **Optional protocols**: TUIC v5, Shadowsocks-2022 (good for NAT boxes and relays), AnyTLS, VLESS-WS-TLS behind a CDN (needs a domain), VMess-WS (optional TLS, CDN address and Host), VMess-WS-Argo (Cloudflare temporary or fixed tunnel, no open port needed).
- **Reverse proxy**: with a domain, Caddy can serve the subscription and the VLESS-WS / VMess-TLS nodes on one HTTPS port; when Reality holds TCP 443 it suggests 8443.
- **Reality target picked by measurement**: candidates are tested from the server for TLS 1.3 + HTTP/2 and the fastest handshake wins; `tinybox sni` re-tests and switches at any time.
- **Environment aware**: OS, package manager, init system (systemd / OpenRC), CPU architecture, virtualization (KVM / OpenVZ / LXC / incus / Docker), RAM, disk, IPv4 / IPv6, NAT, BBR support and ports in use.
- **Low-memory mode**: `GOMEMLIMIT` and systemd `MemoryMax` scaled to RAM, suited to machines from 128 MB.
- **Revertible tuning**: BBR + fq, TCP buffers scaled by RAM, swap on small machines, journald cap, file descriptor limits; restricted items are skipped inside containers; `tinybox optimize --revert` undoes everything.

**Subscriptions**
- **Aggregated and per-protocol subscriptions**: one subscription with every node, one per protocol, or both; the aggregated one takes a custom display name (`Content-Disposition` file name and `profile-title`), and its port is fixed or random (above 50000).
- **One URL for every client**: `…/<token>/` returns Clash Meta / mihomo YAML, a sing-box profile or base64 depending on the User-Agent; the fixed file URLs keep working.
- **Usage in the client**: users with a quota or expiry get a `Subscription-Userinfo` header, so clients that support it show usage and expiry.
- **Scanner resistant**: random high port plus a 128-bit random path, 404 for anything else; optional IP allow-list (`tinybox sub-allow`); HTTPS once a domain is set.
- **Several servers, one subscription**: `tinybox merge add <other server's URL>` merges its nodes, refreshed hourly; an unreachable server keeps its last copy.

**Users and traffic**
- **Multiple users**: own UUID / password and subscription URL per user; traffic quota, expiry date, monthly reset day; disabled automatically on quota or expiry and re-enabled when the block no longer applies.
- **Traffic accounting without a daemon**: one routing mark per user counted by kernel nftables counters, per user and per node (`tinybox traffic`).

**Operations**
- **Status dashboard**: uptime, memory, listening state and traffic per node, usage per user (`tinybox status`).
- **Health checks**: every 5 minutes the service and every port are checked; problems are re-checked, then the config is validated and the service restarted; certificate expiry warnings.
- **Telegram notifications**: service down, certificate expiring, user over quota / expired, daily report, each event switchable.
- **Safe updates**: sing-box archives are verified against the official SHA256 and rolled back when the config check or the start fails; script updates install the latest release only after every file matches the release commit, take a snapshot first and roll back on failure; `tinybox snapshot` for manual snapshots.

**Routing**
- **Availability check**: ChatGPT, Claude, Gemini, Netflix, Disney+, YouTube Premium, TikTok, from the server exit and from WARP.
- **WARP routing**: only the services you choose (e.g. OpenAI, Claude, Gemini, Netflix) leave through Cloudflare WARP, using sing-box's built-in WireGuard with no extra process; a custom unlock DNS works too.
- **Hysteria2 port hopping**: nftables forwards a UDP range, skips ports in use, survives reboots, and is written into links, mihomo and sing-box profiles.
- **Privacy first**: sing-box logging off by default; BitTorrent and private-address blocking; configurable server DNS.

**Everything else**
- **Full lifecycle**: add/remove protocols, change ports, rename nodes, rotate the subscription path, regenerate keys, backup/restore, clean uninstall (timer and nftables table included).
- **Bilingual**: Chinese by default; English when the locale is English or with `--lang en`.

## Compared with similar tools

Similar tools come in two kinds: Bash one-click scripts (such as fscarmen/sing-box, 233boy/sing-box, mack-a/v2ray-agent) and web panels with a database (such as 3x-ui, s-ui). TinyBox keeps the footprint of a script while adding the user, traffic and operations features panels are known for, without adding resident processes.

| Capability | How TinyBox does it | Extra resident cost |
| --- | --- | --- |
| Users, quotas, expiry | users live in the same sing-box inbounds; the timer disables and re-enables them | none |
| Traffic accounting | one routing mark per user, counted by kernel nftables | none |
| Subscription format by client | a small sh CGI under busybox httpd (header matchers under Caddy) | none (same ~1 MB server as 1.0) |
| Health checks, Telegram | systemd timer / cron, about 1-2 s every 5 minutes | none |
| WARP routing | sing-box's built-in WireGuard endpoint | no new process |
| Port hopping | a private nftables table, restored before the service starts | none |
| Multi-server subscription | remote subscriptions fetched hourly and cached | none |
| Update rollback | snapshot before updating, automatic restore on failure | none |
| Install wizard and settings | dialog / whiptail screens, snapshot before every change, rollback on failure | none (dialog runs only while used) |
| Argo tunnel | cloudflared, installed only with an Argo node | cloudflared, about 35 MB |

Deliberately left out: a web panel and database, a dozen protocols at once, resident nginx, per-IP device limits. cloudflared runs only when an Argo node is chosen (about 35 MB of RAM). If you need those, the projects above are a better fit. Notes on each project (Chinese): [docs/comparison.md](docs/comparison.md).

## Supported systems

| System | Versions | Init | Notes |
| --- | --- | --- | --- |
| Debian | 10 / 11 / 12 / 13 | systemd | recommended |
| Ubuntu | 20.04 / 22.04 / 24.04 | systemd | recommended |
| CentOS / RHEL | 7 / 8 / 9 | systemd | on CentOS 7 a static jq is downloaded automatically |
| Rocky / AlmaLinux | 8 / 9 | systemd | |
| Fedora | 38+ | systemd | |
| Alpine | 3.16+ | OpenRC | run `apk add bash curl` first |
| Arch Linux | rolling | systemd | |

Tested for v1.2.1: a Debian 12 VPS (upgraded from 1.2.0 with unchanged nodes and subscriptions); install, changes and uninstall on Debian 11 / 12 / 13 and Ubuntu 20.04 / 22.04 / 24.04 in chroots with a simulated init. Other systems are supported by design but were not tested for this release.

Architectures: any for which sing-box publishes Linux builds, including amd64, arm64, armv7, s390x (also 386 and riscv64).

Virtualization: everything works on KVM / Xen / VMware / Hyper-V / bare metal. On OpenVZ / LXC / incus / Docker, items the container does not allow (swap, some sysctls) are skipped.

## Install modes

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Vesper36/tinybox/main/install.sh)
```

In a terminal the installer asks once (no answer within 15 seconds means quick mode):

```text
== TinyBox 1.2.1 ==
  1) Quick mode (default): detects everything and installs, no questions
  2) Custom mode: a wizard for protocols, nodes, modules, subscription and domain
Install mode (quick after 15 seconds) [1]:
```

| Way | Command | Notes |
| --- | --- | --- |
| Quick mode | press Enter, or add `--quick` | fully automatic, no questions |
| Custom mode | choose 2, or add `--custom` | 6-step wizard, needs a terminal |
| Scripted install | add any install option, e.g. `--protocols reality,hy2 --sub-port random` | no questions; anything not given is handled as in quick mode. Non-interactive runs (pipes, cron, CI) always work this way |

You can also clone the repository and run it locally: `git clone https://github.com/Vesper36/tinybox.git && cd tinybox && sudo bash install.sh`.

Layout: scripts in `/etc/tinybox/script`, configuration and certificates in `/etc/tinybox`, command `/usr/local/bin/tinybox` (alias `tb`), log `/var/log/tinybox.log`.

### Quick mode

One command, suitable for almost every VPS:

- detects OS, architecture, virtualization, RAM, public IPv4 / IPv6, NAT, BBR and ports in use;
- enables VLESS-Reality-Vision (TCP 443) and Hysteria2 (UDP 443), moving to another port when 443 is taken;
- measures candidate sites from the server and uses the fastest TLS 1.3 + HTTP/2 site as the Reality target;
- applies the revertible system optimization (BBR, buffers, swap on small servers); low-memory mode engages at 1 GB RAM or less;
- builds the aggregated subscription on a random free port above 50000 with a 128-bit random path;
- the only possible question: the provider's port range when NAT is detected (it cannot be detected).

Reinstalling keeps existing keys, ports, names and subscription URLs.

### Custom mode

The wizard uses `dialog` when it can (installed automatically, about 300 KB; space ticks, arrow keys move, Tab switches buttons, and where the terminal reports the mouse you can click items and buttons), then `whiptail`, then a numbered text interface with the same steps. `TB_UI=dialog|whiptail|text` forces one. Every step has Next and Back.

**Step 1: tick protocols**

```text
+-------------------------- Step 1/6: Protocols ---------------------------+
| Space ticks, Enter continues. Low-memory servers do best with 2-3        |
|   [*] reality  VLESS-Reality-Vision   TCP, no domain, recommended        |
|   [*] hy2      Hysteria2              UDP, fast on lossy links, hopping  |
|   [ ] tuic     TUIC v5                UDP, QUIC                          |
|   [ ] anytls   AnyTLS                 TCP, padded TLS                    |
|   [ ] ss       Shadowsocks-2022       TCP/UDP, relays and NAT            |
|   [ ] ws       VLESS-WS-TLS (CDN)     needs a domain, CDN ready          |
|   [*] vmess    VMess-WS               optional TLS / CDN address         |
|   [ ] argo     VMess-WS-Argo          Cloudflare tunnel, no open port    |
|                  < Next >                     < Back >                   |
+--------------------------------------------------------------------------+
```

**Step 2: node settings** (pick an entry to change it, then Next)

```text
+------------------------ Step 2/6: Node settings -------------------------+
|   next     >> Next                                                       |
|   name     Name prefix    LA                                             |
|   reality  VLESS-Reality-Vision  LA-Reality | Port auto | SNI auto       |
|   hy2      Hysteria2             LA-Hy2 | Port auto | obfs on | hop off  |
|   vmess    VMess-WS              LA-VMess | Port auto | TLS off | /vmws  |
|                  < Next >                     < Back >                   |
+--------------------------------------------------------------------------+
```

```text
+-------------------------------- VMess-WS --------------------------------+
|   done     << Done                                                       |
|   name     Node name        LA-VMess                                     |
|   port     Port             auto      (number / auto / random)           |
|   tls      TLS              off       (needs a domain)                   |
|   path     WebSocket path   /vmws                                        |
|   host     Host header      off       (CDN without TLS: your hostname)   |
|   cdn      CDN address      off       (e.g. www.visa.com.sg)             |
|                  < Next >                     < Back >                   |
+--------------------------------------------------------------------------+
```

Every node takes a name and a port (`auto` picks smartly: 443 for Reality / Hysteria2, Cloudflare ports for CDN nodes; `random` picks a random free port). Protocol options:

| Protocol | Options |
| --- | --- |
| Reality | target site: fastest automatically / measure now and pick from the list / custom |
| Hysteria2 | Salamander obfuscation on or off, port hopping range |
| Shadowsocks-2022 | method (aes-128-gcm / aes-256-gcm / chacha20-poly1305) |
| VLESS-WS-TLS | WebSocket path, CDN address |
| VMess-WS | TLS on or off, path, Host header, CDN address |
| VMess-WS-Argo | temporary tunnel / fixed tunnel (token + hostname), CDN address |

**Step 3: feature modules**

```text
+----------------------- Step 3/6: Feature modules ------------------------+
|   [*] optimize      System optimization (BBR, buffers, swap; revertible) |
|   [ ] users         Multiple users (own credentials, quota, expiry)      |
|   [*] traffic       Traffic accounting (nftables, no daemon)             |
|   [*] watchdog      Watchdog (checks every 5 minutes, restarts)          |
|   [ ] tg            Telegram notifications                               |
|   [ ] warp          WARP routing (choose services)                       |
|   [ ] unlockdns     Unlock DNS (custom resolver for chosen services)     |
|   [*] blockbt       Block BitTorrent                                     |
|   [*] blockprivate  Block private IPs                                    |
|   [*] lowmem        Low-memory mode                                      |
|   [ ] log           sing-box logging                                     |
|   [ ] suballow      Subscription allow-list                              |
|                  < Next >                     < Back >                   |
+--------------------------------------------------------------------------+
```

Ticked modules then ask for what they need: user names, bot token and chat ID, WARP services, unlock DNS server and services, low-memory mode (automatic / always), allowed networks.

**Step 4: subscription**

```text
+------------------------- Step 4/6: Subscription -------------------------+
| Aggregated: one subscription with every node; separate: one per protocol. |
| Both may be chosen.                                                      |
|   [*] aggregated  Aggregated (all nodes)                                 |
|   [*] separate    Separate (one per protocol)                            |
|                  < Next >                     < Back >                   |
+--------------------------------------------------------------------------+
```
```text
  Subscription name  [LA-Proxy]   profile name in clients (Clash file name / profile-title)
  Subscription port  [random]     a number, or random (a free port above 50000)
  Merge other servers []          other TinyBox subscription URLs, PREFIX=URL allowed
```

**Step 5: domain and reverse proxy** (may be skipped)

```text
+-------------------- Step 5/6: Domain & reverse proxy --------------------+
| With a domain the subscription uses HTTPS, Hysteria2/TUIC use a real     |
| certificate, VLESS-WS / VMess-TLS become available and Caddy can put the |
| WS nodes and the subscription on one port.                               |
|                   < Use a domain >            < Skip >                   |
+--------------------------------------------------------------------------+
```
```text
  domain -> certificate method (acme.sh HTTP-01 / Cloudflare DNS API / Caddy) -> email
  -> reverse proxy? -> reverse proxy port (8443 suggested when Reality holds TCP 443)
```

**Step 6: summary** lists every choice and the **equivalent command**; Install starts the installation, which ends with every node's link and QR code plus the aggregated and per-protocol subscription URLs.

```text
+--------------------------- Step 6/6: Summary ----------------------------+
| Protocols:                                                               |
|   - VLESS-Reality-Vision   LA-Reality | Port auto | SNI auto             |
|   - Hysteria2              LA-Hy2 | Port auto | obfs on | hop off        |
|   - VMess-WS               LA-VMess | Port auto | TLS off | /vmws        |
| Feature modules: [x] traffic [x] watchdog [x] block BT [x] low-mem: auto |
| Subscription: both | name: LA-Proxy | port: random                       |
| Equivalent command (for scripted installs):                              |
| bash <(curl -fsSL .../install.sh) --protocols reality,hy2,vmess --name LA |
|   --vmess-path /vmws --sub-mode both --sub-name LA-Proxy --sub-port random |
|                  < Install >                  < Back >                   |
+--------------------------------------------------------------------------+
```

### Every choice is an option

Each wizard choice has a command-line option for scripted installs; after installation `tinybox set` takes the same options:

| Group | Options |
| --- | --- |
| Protocols | `--protocols reality,hy2,tuic,anytls,ss,ws,vmess,argo` |
| Nodes | `--name PREFIX` `--node-name PROTO=NAME` `--port PROTO=PORT\|random\|auto` (repeatable) |
| Protocol options | `--sni HOST\|auto` `--hy2-obfs on\|off` `--hop START-END\|off` `--ss-method METHOD` `--ws-path /PATH` `--ws-cdn ADDR\|off` |
| VMess / Argo | `--vmess-tls on\|off` `--vmess-path /PATH` `--vmess-host HOST\|off` `--vmess-cdn ADDR\|off` `--argo temp\|fixed` `--argo-token T` `--argo-domain HOST` `--argo-cdn ADDR\|off` |
| Modules | `--optimize [on\|off]` / `--no-optimize` `--users a,b` `--traffic on\|off` `--watchdog on\|off` `--tg-token T --tg-chat ID` / `--tg off` `--warp SERVICES\|off` `--unlock-dns SERVER\|off` `--unlock-services LIST` `--block-bt on\|off` `--block-private on\|off` `--low-mem auto\|on\|off` `--log [on\|off]` `--sub-allow CIDR,..\|off` |
| Subscription | `--sub-mode aggregated\|separate\|both` `--sub-name NAME` `--sub-port PORT\|random` `--merge [PREFIX=]URL` (repeatable) |
| Domain | `--domain DOMAIN\|off` `--cert-method http\|cloudflare\|caddy` `--cf-token T` `--email E` `--redirect [on\|off]` `--reverse-proxy on\|off` `--proxy-port PORT` |
| Other | `--dns SERVER` `--host HOST\|auto` `--nat-range START-END\|off` `--regen` `--quick` / `--custom` `--yes` `--lang zh\|en` |

Every choice is saved in `/etc/tinybox/tinybox.conf` and kept by reinstalls and updates.

### Changing settings later

- Panel entry 19 "Settings wizard" or `tinybox config [protocols|nodes|modules|sub|domain|all]`: the same screens as the installer; only what changed is applied.
- Command line: `tinybox set OPTIONS`, e.g. `tinybox set --sub-mode both --sub-name HK-Home --port tuic=random`.

Both take a snapshot first, rebuild the configuration, run `sing-box check` and make sure the service starts; if any step fails, the snapshot taken before the change is restored. You can add or remove protocols, rename nodes, change ports, toggle modules, switch between aggregated and per-protocol subscriptions, rename the subscription, change its port, and set or remove the domain and reverse proxy.

Step-by-step notes (Chinese): [docs/quick-start.md](docs/quick-start.md).

## Panel

Run `tinybox` without arguments:

```text
  v1.2.1  sing-box 1.14.10  |  Proxy running  |  203.0.113.10
  Protocols: reality,hy2,tuic,ss,anytls  |  Users: 3
------------------------------------------------------------
   1) Install / reinstall
   2) Show nodes & subscription
   3) Add protocol
   4) Remove protocol
   5) Change port
   6) Rename nodes
   7) Domain & HTTPS
   8) DNS & routing
   9) Optimization / SSH hardening
  10) Status / logs / speed test
  11) Rotate token / regenerate keys
  12) Update TinyBox
  13) Update sing-box
  14) Backup / restore
  15) Uninstall
  16) Users (quota / expiry)
  17) Traffic / health / notifications
  18) Tools: Reality target / unlock / WARP / hopping / merge / snapshots
  19) Settings wizard (protocols / nodes / modules / subscription / domain)
   0) Exit
------------------------------------------------------------
? Choose:
```

`tinybox status`:

```text
== Status ==
  TinyBox          1.2.1
  sing-box         1.14.10
  Proxy            running  up 2d 4h
  Subscription     running (busybox)
  Timer            running
  RSS              56.3 MB   (system 552 / 925 MB)
  Memory limit     220MiB 500M
  BBR              bbr
  DNS              1.1.1.1
  Logs             off
  Link host        203.0.113.10
  Port hopping     20000-20999 -> 443
  WARP             openai,claude,gemini
  Accounting       on

  Node                   Protocols                Port   State                  Traffic
  UK-Tiny-Reality        VLESS-Reality-Vision     443    tcp:listen             15.92 GB
  UK-Tiny-Hy2            Hysteria2                443    udp:listen             16.49 GB
  UK-Tiny-TUIC           TUIC v5                  28850  udp:listen             1.02 GB
  UK-Tiny-SS2022         Shadowsocks-2022         41861  tcp:listen udp:listen  3.90 GB
  UK-Tiny-AnyTLS         AnyTLS                   37254  tcp:listen             1.96 GB
  subscription           busybox                  45253  tcp:listen

  User                   State        Used (since 2026-12-01)
  default                owner        17.42 GB
  alice                  active       11.62 GB / 100 GB
  bob                    expired      2.10 GB
```

## Command line

| Command | Purpose |
| --- | --- |
| `tinybox install [--quick\|--custom\|options]` | install or reinstall (keys and ports are kept), see [Install modes](#install-modes) |
| `tinybox config [protocols\|nodes\|modules\|sub\|domain\|all]` | change settings with the wizard screens (snapshot + rollback) |
| `tinybox set OPTIONS` | change settings with the install options (snapshot + rollback) |
| `tinybox sub [--qr]` | share links and subscription URLs (optionally as QR codes) |
| `tinybox add <proto> [port]` / `remove <proto>` | enable / disable `reality` `hy2` `tuic` `ss` `anytls` `ws` `vmess` `argo` |
| `tinybox port <proto> <port>\|random` | change a port |
| `tinybox rename <proto> <name>` / `rename --prefix <prefix>` | rename one node / all nodes |
| `tinybox domain set <domain> [--method http\|cloudflare\|caddy]` | domain and certificate |
| `tinybox dns <server>` | server DNS: `local`, `1.1.1.1`, `https://…`, `tls://…` |
| `tinybox block-bt on\|off` / `block-private on\|off` | BitTorrent / private address blocking |
| `tinybox log on\|off` / `low-mem auto\|on\|off` | logging / low-memory mode |
| `tinybox rotate-token` / `regen-keys` | new subscription path / new keys |
| `tinybox host <host>\|auto` | address used in links (e.g. a DDNS name) |
| `tinybox user list\|add\|show\|set\|enable\|disable\|reset\|rotate\|del` | users, quotas, expiry |
| `tinybox traffic [show\|reset\|on\|off]` | usage per user / per node |
| `tinybox health` | health check now (restarts what is down) |
| `tinybox notify tg <token> <chat id>` / `test` / `events` / `report-hour` / `off` | Telegram notifications |
| `tinybox sni [test\|auto\|set domain]` | measure and pick the Reality target |
| `tinybox unlock [--warp]` | availability of streaming services and ChatGPT / Claude / Gemini |
| `tinybox warp on [services]\|off\|services\|domains\|status` | WARP routing for selected services |
| `tinybox hop <start-end>\|off` | Hysteria2 port hopping |
| `tinybox merge add <url> [--prefix P]` / `list` / `remove N` / `refresh` | merge other servers into this subscription |
| `tinybox sub-allow <cidr,…>\|off` | subscription allow-list |
| `tinybox snapshot list\|create\|restore N` | configuration snapshots |
| `tinybox status` / `logs [-f]` / `speedtest` / `env` | status / logs / speed test / environment |
| `tinybox optimize [--revert\|--status]` / `ssh` | tuning / SSH hardening submenu |
| `tinybox update` / `update-core` | update to the latest release (files verified, snapshot first, automatic rollback) / update sing-box (rolled back when the check or start fails) |
| `tinybox backup [file]` / `restore <file>` | backup / restore |
| `tinybox uninstall [--yes] [--purge]` | uninstall |

Every option of `install` and `tinybox set` is listed in [Every choice is an option](#every-choice-is-an-option) and in `tinybox help`.

## Subscriptions and clients

Use the first URL: it returns the right format for each client.

| URL | For |
| --- | --- |
| `http(s)://HOST:PORT/<token>/` | auto: Clash-family clients get YAML, sing-box gets JSON, everything else base64 (`?format=` overrides) |
| `http(s)://HOST:PORT/<token>/sub` | universal base64: v2rayN, v2rayNG, Shadowrocket, NekoBox, Sub-Store |
| `http(s)://HOST:PORT/<token>/clash.yaml` | Clash Verge Rev, mihomo, FlClash, Stash |
| `http(s)://HOST:PORT/<token>/singbox.json` | official sing-box clients (SFA / SFI / SFM, 1.12 or newer) |
| `http(s)://HOST:PORT/<token>/links.txt` | plain links |
| `http(s)://HOST:PORT/<token>/<protocol>/` | per-protocol subscription (`--sub-mode separate` or `both`), e.g. `…/hy2/`, format picked by client as well |

The aggregated subscription shows up in clients under the node prefix unless `--sub-name` sets another name (sent as the `Content-Disposition` file name and `Profile-Title`); per-protocol subscriptions are named after their node. With only per-protocol subscriptions chosen, the aggregated URL is not served.

| Client | How to import |
| --- | --- |
| **v2rayN** | Subscription group → Settings → add `…/sub` → Update |
| **Shadowrocket** | `+` → type Subscribe → `…/sub`, or scan the QR code from `tinybox sub --qr` |
| **Clash Verge Rev / mihomo** | Profiles → New → Remote → `…/clash.yaml`; enable TUN mode |
| **sing-box** (SFA / SFI / SFM) | Profiles → New Profile → Remote → `…/singbox.json` |
| **Sub-Store** | new single subscription, type remote, `…/sub` |
| **NekoBox** | Groups → New group → type Subscription → `…/sub` |
| **Stash** | Configurations → Download from URL → `…/clash.yaml` |

Merge several servers into one subscription:

```bash
tinybox merge add http://203.0.113.20:41234/<token>/ --prefix JP
```

## Users and traffic

```bash
tinybox user add alice --quota 100 --expire 2027-06-30   # 100 GB, expiry date
tinybox user add bob --expire 30d --reset-day 1          # 30 days, usage reset on the 1st
tinybox user show alice --qr                             # links, personal subscription URL, QR
tinybox user list
tinybox traffic
```

- Every user has their own credentials and subscription URL and shares the same ports; Shadowsocks-2022 is owner-only.
- Over quota or past expiry means disabled automatically; raising the quota, extending the expiry or the monthly reset re-enables.
- Usage is counted by kernel nftables counters in TinyBox's own `inet tinybox` table (existing rules are not touched), with no daemon and no database. Some containers do not allow nftables; users still work there, without usage figures.

## Monitoring and notifications

- `tinybox status`: uptime, memory, listening state and traffic per node, usage per user.
- The `tinybox-tick` timer runs every 5 minutes: usage collection, quota / expiry enforcement, health check (re-checked, then restart), certificate expiry warning, merged-subscription refresh.
- Telegram: `tinybox notify tg <bot token> <chat id>`; events: service down, certificate expiring, user over quota / expired, daily report.

## Unlock checks, WARP and port hopping

```bash
tinybox sni                    # measure Reality candidates; tinybox sni auto applies the fastest
tinybox unlock                 # ChatGPT / Claude / Gemini / Netflix / Disney+ / YouTube / TikTok
tinybox warp on openai,claude,gemini,netflix   # only these services leave through WARP
tinybox unlock --warp          # check again through the WARP exit
tinybox hop 20000-20999        # Hysteria2 port hopping
```

## Updates, snapshots and rollback

```bash
tinybox update                 # snapshot first; rolled back if the new version cannot rebuild or start
tinybox snapshot list
tinybox snapshot restore 1
```

Updating from 1.0 / 1.1 keeps UUIDs, passwords, keys, ports, node names and subscription URLs unchanged; clients need no action. New settings start with the old behaviour (aggregated subscription named after the node prefix, Hysteria2 obfuscation on).

Detailed guides (Chinese): [users](docs/users.md), [monitoring](docs/monitoring.md), [routing](docs/routing.md), [subscriptions](docs/subscription.md).

## Domain and HTTPS

Everything works without a domain. With one:

- the subscription is served over HTTPS (Caddy; certificates renewed by acme.sh or Caddy);
- Hysteria2 / TUIC use the real certificate, no `insecure`;
- VLESS-WS-TLS and VMess-WS-TLS can be enabled behind Cloudflare or another CDN (default ports such as 2053, Cloudflare HTTPS ports);
- the reverse proxy can be turned on: Caddy serves the subscription on one HTTPS port and forwards the WS paths to VLESS-WS / VMess inbounds that listen on loopback only, so nodes and subscription share one domain and port. Reality holds TCP 443 by default and two services cannot share one TCP port, so with Reality on 443 the reverse proxy suggests 8443 (also a Cloudflare port); to give the reverse proxy 443, move Reality first (`tinybox port reality 8443`).

```bash
tinybox domain set example.com                                   # A/AAAA points here, port 80 free
tinybox domain set example.com --method cloudflare --cf-token T  # CDN-proxied domain or NAT box
tinybox add ws
tinybox domain redirect on
tinybox set --reverse-proxy on --proxy-port 8443 --protocols reality,hy2,ws,vmess --vmess-tls on   # one port for WS nodes + subscription
```

## NAT VPS

NAT is detected by comparing the public IP with the local interface addresses. When found, TinyBox asks for the external port range your provider mapped and picks every port from it:

```bash
tinybox install --nat-range 20000-20020 --protocols reality,ss --yes
```

## Optimization

| Item | Value | When |
| --- | --- | --- |
| Congestion control | BBR + fq | kernel supports BBR |
| TCP / UDP buffers | ceiling by RAM: ≤512M 4 MB, ≤1G 8 MB, ≤2G 16 MB, ≤4G 32 MB, otherwise 64 MB | sysctl allowed |
| Other network knobs | fastopen, mtu_probing, notsent_lowat, backlogs, port range | sysctl allowed |
| Swap | 256 MB–1 GB file when RAM < 1G and no swap exists | not a container |
| journald | 50 MB (RAM < 1G) or 100 MB | systemd |
| File descriptors | nofile 1048576 | |

Changes live in their own files (`/etc/sysctl.d/99-tinybox.conf`, …) with original values backed up under `/etc/tinybox/backup`; `tinybox optimize --revert` and uninstall restore them. SSH hardening (port change, key-only login) is an opt-in submenu, never applied by default; every step asks for confirmation, `sshd_config` is backed up, and a failed `sshd -t` restores it.

## Security and privacy

- **No logs** by default (`log.disabled`); turn on with `tinybox log on` only while debugging.
- **Unguessable subscription** path (128-bit random) on a random port; `tinybox rotate-token` (or `tinybox user rotate` for a user) invalidates a leaked URL; `tinybox sub-allow` restricts who may fetch it.
- **Certificate pinning** without a domain: `pinSHA256` in Hysteria2 links, `fingerprint` for mihomo, the certificate embedded in the sing-box profile.
- **Leak prevention**: use the client in TUN mode with fake-ip and IPv6 disabled; the generated mihomo and sing-box profiles do this.
- **Abuse prevention**: BitTorrent is rejected by default, and so are connections to the server itself, private and link-local addresses (including `169.254.169.254`), also through domain names that resolve to them (such as `localtest.me`).
- **Least privilege**: under systemd the service keeps only network capabilities and the subscription server runs in a systemd sandbox; files TinyBox creates are owner-only, and config, keys, backups and the log are mode 600.
- **Verified downloads**: sing-box and Caddy archives are checked against the published SHA256, acme.sh and jq are pinned with SHA256 checksums; without a checksum the download is refused (`TB_ALLOW_UNVERIFIED=1` overrides).
- **Filtered remote subscriptions**: subscriptions merged with `tinybox merge` are size-limited, reduced to known node types and stripped of risky fields.

The security review and its fixes: [docs/security-audit.md](docs/security-audit.md).

## FAQ

**Can it run next to x-ui / 3x-ui / another sing-box?** Yes. It uses its own service names (`tinybox`, `tinybox-sub`) and directory, avoids ports in use, and never touches other services.

**Port 443 is taken.** A random port is chosen; set one with `tinybox port reality 8443`.

**Hysteria2 does not connect.** Open the UDP port in the provider's security group; some networks throttle UDP, use Reality there.

## Uninstall

```bash
tinybox uninstall
```

Stops and removes the services and timer TinyBox created, deletes its nftables table, closes the firewall ports it opened, reverts tuning, removes certificates and the acme.sh schedule, and deletes `/etc/tinybox`. Generic packages installed through the package manager (curl, jq, …) are kept.

## Disclaimer

For learning and for protecting your own privacy and security. Use it in compliance with the laws of your country or region.

## License

[MIT](LICENSE) © TinyBox contributors
