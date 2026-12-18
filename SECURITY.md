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

## Hardening notes for users

- Keep TinyBox and sing-box updated: `tinybox update` and `tinybox update-core`.
- Prefer a domain so the subscription is served over HTTPS.
- Rotate the subscription token if a URL may have leaked: `tinybox rotate-token`.
- Keep sing-box logging off unless you are debugging.
