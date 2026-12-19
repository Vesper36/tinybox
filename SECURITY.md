# Security Policy

## Supported versions

Only the latest release receives security fixes.

## Reporting a vulnerability

Please do not open a public issue. Use GitHub's private vulnerability reporting
("Security" tab → "Report a vulnerability") with:

- the affected version (`tinybox version`) and distribution;
- steps to reproduce and the impact you observed;
- any suggested fix.

You will get an acknowledgement within a few days. Fixes are released as soon as practical
and credited in the changelog unless you prefer otherwise.

## Scope

In scope: the installer and scripts in this repository, generated configurations,
file permissions, the subscription server setup, and anything that could expose
keys, tokens or the host.

Out of scope: vulnerabilities in sing-box, Caddy, acme.sh or the clients themselves
(please report those upstream), and issues that require root access on the server.

The most recent review and its fixes are listed in [docs/security-audit.md](docs/security-audit.md).

## What TinyBox does by default

- Downloads (sing-box, Caddy, acme.sh, jq) are verified against published or pinned SHA256 checksums and
  refused when no checksum is available, unless `TB_ALLOW_UNVERIFIED=1` is set.
- `tinybox update` installs the latest release only after every file matches the release commit.
- Files are created owner-only; configuration, keys, backups and the log are mode 600.
- Clients cannot reach loopback, private, link-local or the server's own addresses through the nodes,
  including through domain names that resolve to them (`tinybox set --block-private off` disables this).
- The subscription server runs in a systemd sandbox (where systemd is used).
- Values from remote subscriptions merged with `tinybox merge` are filtered before use.

## Hardening notes for users

- Keep TinyBox and sing-box updated: `tinybox update` and `tinybox update-core`.
- Prefer a domain so the subscription is served over HTTPS.
- Restrict who may fetch the subscription with `tinybox sub-allow` when clients have fixed addresses.
- Merge only remote subscriptions you control, preferably over HTTPS.
- Rotate the subscription token if a URL may have leaked: `tinybox rotate-token`.
- Keep sing-box logging off unless you are debugging.
