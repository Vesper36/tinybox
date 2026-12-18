# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [1.1.0] - 2026-12-19

### Added
- Multiple users (`tinybox user`): per-user UUID / password and subscription token, traffic quota,
  expiry date, monthly reset day; automatic disable on quota or expiry and automatic re-enable when the
  block no longer applies. The owner keeps the credentials created at install.
- Traffic accounting without a daemon: per-user routing marks counted by a private nftables table
  (`inet tinybox`), plus per-node port counters; `tinybox traffic` and a richer `tinybox status`
  (uptime, memory, per-node and per-user usage).
- Periodic job (`tinybox-tick` systemd timer, cron under OpenRC, every 5 minutes): usage collection,
  quota / expiry enforcement, health check with automatic restart, certificate expiry warning,
  merged-subscription refresh.
- Telegram notifications (`tinybox notify`) for service down, certificate expiry, quota, expiry and a daily report.
- Auto-format subscription URL `…/<token>/`: picks Clash / sing-box / base64 from the User-Agent
  (busybox CGI or Caddy matchers), with `Subscription-Userinfo` for users with a quota or expiry.
- Subscription allow-list (`tinybox sub-allow`) for the busybox server.
- Aggregated subscription (`tinybox merge`): add the nodes of other TinyBox servers to this server's owner subscription.
- Reality target picker (`tinybox sni`): measures TLS 1.3 + HTTP/2 candidates from the server and picks the fastest;
  installation now picks the fastest candidate as well.
- Service availability check (`tinybox unlock [--warp]`): ChatGPT, Claude, Gemini, Netflix, Disney+, YouTube, TikTok.
- Optional Cloudflare WARP routing for selected services (`tinybox warp`) through sing-box's WireGuard endpoint.
- Hysteria2 port hopping (`tinybox hop`, `install --hop`) with nftables redirect, persisted across reboots,
  exported to links (`mport`), mihomo (`ports`) and sing-box (`server_ports`).
- AnyTLS protocol (`tinybox add anytls`).
- Configuration snapshots (`tinybox snapshot`); `tinybox update` snapshots first and rolls back when the new
  version fails to rebuild the configuration or the service does not start.
- Panel entries 16 (users), 17 (traffic / health / notifications), 18 (tools).
- docs: users, monitoring, routing, comparison.

### Changed
- `tinybox update-core` also rolls back when the new sing-box fails to start.
- Backups include users, usage and merged servers.

### Fixed
- Regenerating the subscription (rename, rotate, user changes) no longer leaves the busybox server serving a
  deleted directory (404 until the next restart).

### Upgrade notes
- `tinybox update` from 1.0.x keeps UUIDs, passwords, keys, ports and subscription URLs unchanged.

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

[1.1.0]: https://github.com/Vesper36/tinybox/releases/tag/v1.1.0
[1.0.0]: https://github.com/Vesper36/tinybox/releases/tag/v1.0.0
