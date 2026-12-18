# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [1.0.0] - 2026-12-19

### Added
- One-line bootstrap installer (`install.sh`) and the `tinybox` / `tb` command.
- Environment detection: OS, package manager, systemd / OpenRC, architecture, virtualization,
  RAM, disk, public IPv4 / IPv6, NAT, BBR support, ports and proxies already running.
- sing-box installation from official releases with SHA256 verification, update with automatic rollback.
- Protocols: VLESS + Reality + Vision, Hysteria2 (Salamander, pinned self-signed certificate),
  TUIC v5, Shadowsocks-2022, VLESS-WS-TLS for CDN use.
- Subscriptions: universal base64, Clash Meta / mihomo YAML, sing-box client profile;
  served on a random port and random token path by busybox httpd or Caddy.
- Domain mode: DNS verification, acme.sh HTTP-01 / Cloudflare DNS API / Caddy certificates,
  HTTPS subscription, real certificates for Hysteria2 / TUIC, optional HTTP to HTTPS redirect.
- NAT mode with a provider port range; low-memory mode (`GOMEMLIMIT`, `MemoryMax`).
- Revertible system optimization (BBR + fq, buffers, swap, journald, limits) and an opt-in SSH hardening submenu.
- Interactive bilingual panel (Chinese / English) and a complete non-interactive CLI.
- Firewall integration for ufw, firewalld and iptables; backup / restore; clean uninstall.
- Offline render test (`tests/render_test.sh`) and ShellCheck CI.

[1.0.0]: https://github.com/Vesper36/tinybox/releases/tag/v1.0.0
