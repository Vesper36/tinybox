<div align="center">

# TinyBox

**One-click sing-box proxy installer and management panel for any VPS**

[![ShellCheck](https://github.com/Vesper36/tinybox/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/Vesper36/tinybox/actions/workflows/shellcheck.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/Vesper36/tinybox?sort=semver)](https://github.com/Vesper36/tinybox/releases)

[简体中文](README.md) | English

</div>

TinyBox is a pure-Bash deployment and management tool for [sing-box](https://github.com/SagerNet/sing-box). A single command detects the environment, tunes the system, installs the core, configures protocols, builds subscriptions and opens firewall ports. Day-to-day management happens in the `tinybox` (or `tb`) menu. It only manages files and services it created, coexists with other proxies on the same machine, and leaves the system as it found it when uninstalled.

## Contents

- [Features](#features)
- [Supported systems](#supported-systems)
- [Install](#install)
- [Quick start](#quick-start)
- [Panel](#panel)
- [Command line](#command-line)
- [Subscriptions and clients](#subscriptions-and-clients)
- [Domain and HTTPS](#domain-and-https)
- [NAT VPS](#nat-vps)
- [Optimization](#optimization)
- [Security and privacy](#security-and-privacy)
- [FAQ](#faq)
- [Uninstall](#uninstall)
- [Disclaimer](#disclaimer)
- [License](#license)

## Features

- **Two protocols by default**: VLESS + Reality + Vision (TCP 443) and Hysteria2 (UDP 443, Salamander obfuscation, self-signed certificate pinned with `pinSHA256`).
- **Optional protocols**: TUIC v5, Shadowsocks-2022 (good for NAT boxes and relays), VLESS-WS-TLS behind a CDN (needs a domain).
- **Three subscription formats**: universal base64, Clash Meta / mihomo YAML (fake-ip, IPv6 off, China-direct rules, proxy groups) and a sing-box client profile (TUN + fake-ip).
- **Subscription server**: random high port plus a random 32-hex path; busybox httpd (about 1 MB RAM) when available, Caddy otherwise; HTTPS once a domain is set.
- **Domain mode**: DNS verification, certificates through acme.sh HTTP-01, the Cloudflare DNS API, or Caddy; Hysteria2 / TUIC switch to the real certificate (no `insecure`); optional HTTP to HTTPS redirect.
- **Environment aware**: OS, package manager, init system (systemd / OpenRC), CPU architecture, virtualization (KVM / OpenVZ / LXC / incus / Docker), RAM, disk, IPv4 / IPv6, NAT, BBR support and ports in use.
- **Low-memory mode**: `GOMEMLIMIT` and systemd `MemoryMax` scaled to RAM, suited to machines from 128 MB.
- **Revertible tuning**: BBR + fq, TCP buffers scaled by RAM, swap on small machines, journald cap, file descriptor limits; restricted items are skipped inside containers; `tinybox optimize --revert` undoes everything.
- **Privacy first**: sing-box logging is off by default; BitTorrent and private-address blocking; configurable server DNS (for example an unlock DNS).
- **Safe updates**: sing-box comes from the official GitHub releases with SHA256 verification and is rolled back if the config check fails after an update.
- **Full lifecycle**: add/remove protocols, change ports, rename nodes, rotate the subscription path, regenerate keys, backup/restore, clean uninstall.
- **Bilingual**: Chinese by default; English when the locale is English or with `--lang en`.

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

Architectures: any for which sing-box publishes Linux builds, including amd64, arm64, armv7, s390x (also 386 and riscv64).

Virtualization: everything works on KVM / Xen / VMware / Hyper-V / bare metal. On OpenVZ / LXC / incus / Docker, items the container does not allow (swap, some sysctls) are skipped.

## Install

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Vesper36/tinybox/main/install.sh)
```

Non-interactive:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Vesper36/tinybox/main/install.sh) \
  --protocols reality,hy2 --name UK-Tiny --dns 1.1.1.1 --yes
```

From a clone:

```bash
git clone https://github.com/Vesper36/tinybox.git && cd tinybox && sudo bash install.sh
```

Layout: code in `/etc/tinybox/script`, configuration and certificates in `/etc/tinybox`, the command at `/usr/local/bin/tinybox` (alias `tb`), log at `/var/log/tinybox.log`.

## Quick start

1. Run the installer and accept the defaults (press Enter) or pick protocols and a node name.
2. The share links and subscription URLs are printed at the end.
3. Import the **Clash Meta / mihomo** or **universal base64** URL into your client.
4. Run `tinybox` or `tb` to open the panel later; `tinybox sub --qr` shows links and QR codes.

See [docs/quick-start.md](docs/quick-start.md) (Chinese).

## Panel

Run `tinybox` without arguments:

```text
  v1.0.0  sing-box 1.14.10  |  Proxy running  |  203.0.113.10
  Protocols: reality,hy2,tuic,ss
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
   0) Exit
------------------------------------------------------------
? Choose:
```

`tinybox status`:

```text
== Status ==
  TinyBox          1.0.0
  sing-box         1.14.10
  Proxy            running
  Subscription     running (busybox)
  RSS              52.3 MB
  Memory limit     220MiB 500M
  BBR              bbr
  DNS              1.1.1.1
  Logs             off
  Link host        203.0.113.10

  UK-Tiny-Reality        VLESS-Reality-Vision     443    tcp:listen
  UK-Tiny-Hy2            Hysteria2                443    udp:listen
  UK-Tiny-TUIC           TUIC v5                  28850  udp:listen
  UK-Tiny-SS2022         Shadowsocks-2022         41861  tcp:listen udp:listen
  subscription           busybox                  45253  tcp:listen
```

## Command line

| Command | Purpose |
| --- | --- |
| `tinybox install [options]` | install or reinstall (keys and ports are kept) |
| `tinybox sub [--qr]` | share links and subscription URLs (optionally as QR codes) |
| `tinybox add <proto> [port]` / `remove <proto>` | enable / disable `reality` `hy2` `tuic` `ss` `ws` |
| `tinybox port <proto> <port>` | change a port |
| `tinybox rename <proto> <name>` / `rename --prefix <prefix>` | rename one node / all nodes |
| `tinybox domain set <domain> [--method http\|cloudflare\|caddy]` | domain and certificate |
| `tinybox dns <server>` | server DNS: `local`, `1.1.1.1`, `https://…`, `tls://…` |
| `tinybox block-bt on\|off` / `block-private on\|off` | BitTorrent / private address blocking |
| `tinybox log on\|off` / `low-mem auto\|on\|off` | logging / low-memory mode |
| `tinybox rotate-token` / `regen-keys` | new subscription path / new keys |
| `tinybox host <host>\|auto` | address used in links (e.g. a DDNS name) |
| `tinybox status` / `logs [-f]` / `speedtest` / `env` | status / logs / speed test / environment |
| `tinybox optimize [--revert\|--status]` / `ssh` | tuning / SSH hardening submenu |
| `tinybox update` / `update-core` | update TinyBox / update sing-box |
| `tinybox backup [file]` / `restore <file>` | backup / restore |
| `tinybox uninstall [--yes] [--purge]` | uninstall |

Install options:

| Option | Meaning |
| --- | --- |
| `--protocols reality,hy2,tuic,ss,ws` | protocols to enable (default `reality,hy2`) |
| `--name NAME` | node name prefix (default: hostname) giving `NAME-Reality`, `NAME-Hy2`, … |
| `--dns DNS` | server DNS |
| `--sni HOST` | Reality target (default: probe for a site with TLS 1.3 + H2) |
| `--port proto=PORT` | fixed port, repeatable, e.g. `--port tuic=8443` |
| `--nat-range 20000-20020` | external port range of a NAT VPS |
| `--host HOST` | override the address in links |
| `--low-mem auto\|on\|off` | low-memory mode (auto: on at 1 GB RAM or less) |
| `--optimize` / `--no-optimize` | apply tuning or not (asked interactively; applied with `--yes`) |
| `--block-bt 0\|1` / `--block-private 0\|1` | blocking rules (both default to 1) |
| `--log` | enable sing-box logging |
| `--regen` | regenerate all keys on reinstall |
| `--yes` | non-interactive, defaults everywhere |
| `--lang zh\|en` | interface language |

## Subscriptions and clients

| URL | For |
| --- | --- |
| `http(s)://HOST:PORT/<token>/sub` | universal base64: v2rayN, v2rayNG, Shadowrocket, NekoBox, Sub-Store |
| `http(s)://HOST:PORT/<token>/clash.yaml` | Clash Verge Rev, mihomo, FlClash, Stash |
| `http(s)://HOST:PORT/<token>/singbox.json` | official sing-box clients (SFA / SFI / SFM, 1.12 or newer) |
| `http(s)://HOST:PORT/<token>/links.txt` | plain links |

| Client | How to import |
| --- | --- |
| **v2rayN** | Subscription group → Settings → add `…/sub` → Update |
| **Shadowrocket** | `+` → type Subscribe → `…/sub`, or scan the QR code from `tinybox sub --qr` |
| **Clash Verge Rev / mihomo** | Profiles → New → Remote → `…/clash.yaml`; enable TUN mode |
| **sing-box** (SFA / SFI / SFM) | Profiles → New Profile → Remote → `…/singbox.json` |
| **Sub-Store** | new single subscription, type remote, `…/sub` |
| **NekoBox** | Groups → New group → type Subscription → `…/sub` |
| **Stash** | Configurations → Download from URL → `…/clash.yaml` |

## Domain and HTTPS

Everything works without a domain. With one:

- the subscription is served over HTTPS (Caddy; certificates renewed by acme.sh or Caddy);
- Hysteria2 / TUIC use the real certificate, no `insecure`;
- VLESS-WS-TLS can be enabled behind Cloudflare or another CDN (default port 2053, a Cloudflare HTTPS port).

```bash
tinybox domain set example.com                                   # A/AAAA points here, port 80 free
tinybox domain set example.com --method cloudflare --cf-token T  # CDN-proxied domain or NAT box
tinybox add ws
tinybox domain redirect on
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
- **Unguessable subscription** path (128-bit random) on a random port; `tinybox rotate-token` invalidates a leaked URL.
- **Certificate pinning** without a domain: `pinSHA256` in Hysteria2 links, `fingerprint` for mihomo, the certificate embedded in the sing-box profile.
- **Leak prevention**: use the client in TUN mode with fake-ip and IPv6 disabled; the generated mihomo and sing-box profiles do this.
- **Abuse prevention**: BitTorrent and connections to private addresses are rejected by default.
- **Least privilege**: under systemd the service keeps only network capabilities; config and key files are mode 600.
- **Verified downloads**: sing-box and Caddy archives are checked against the published SHA256.

## FAQ

**Can it run next to x-ui / 3x-ui / another sing-box?** Yes. It uses its own service names (`tinybox`, `tinybox-sub`) and directory, avoids ports in use, and never touches other services.

**Port 443 is taken.** A random port is chosen; set one with `tinybox port reality 8443`.

**Hysteria2 does not connect.** Open the UDP port in the provider's security group; some networks throttle UDP, use Reality there.

## Uninstall

```bash
tinybox uninstall
```

Stops and removes the services TinyBox created, closes the firewall ports it opened, reverts tuning, removes certificates and the acme.sh schedule, and deletes `/etc/tinybox`. Generic packages installed through the package manager (curl, jq, …) are kept.

## Disclaimer

For learning and for protecting your own privacy and security. Use it in compliance with the laws of your country or region.

## License

[MIT](LICENSE) © TinyBox contributors
