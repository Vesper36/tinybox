# Contributing

Thanks for helping improve TinyBox. Issues and pull requests are welcome in Chinese or English.

## Ground rules

- Pure Bash (4.2+) and common POSIX tools only. No new runtime dependency unless it is optional.
- TinyBox must never modify services, files or firewall rules it did not create.
  Everything it changes on the system must be revertible by `tinybox optimize --revert` or `tinybox uninstall`.
- Never log secrets (UUIDs, passwords, keys, tokens) to `/var/log/tinybox.log`.
- Every user-facing string goes through `t <key>` with both Chinese and English text in `lib/i18n.sh`.

## Layout

```
install.sh              bootstrap: fetches the code and runs "tinybox install"
tinybox.sh              entry point and command dispatcher
lib/utils.sh            output, config store, downloads, packages, templates
lib/i18n.sh             messages (zh / en)
lib/env.sh              environment and network detection
lib/firewall.sh         ufw / firewalld / iptables
lib/optimize.sh         sysctl, swap, journald, limits, SSH hardening
lib/singbox.sh          sing-box install/update, service files, memory limits
lib/protocols.sh        protocol registry, secrets, ports, server config
lib/subscription.sh     links, mihomo / sing-box profiles, subscription server
lib/domain.sh           domain, certificates, HTTPS
lib/maintain.sh         install flow, status, logs, backup, update, uninstall
lib/panel.sh            interactive menu
templates/              jq templates for sing-box, service files, Caddyfile, mihomo base
tests/render_test.sh    offline rendering and validation test
```

State lives in `/etc/tinybox/tinybox.conf` as `KEY='value'` lines; every derived file
(sing-box config, services, subscriptions) is regenerated from it by `apply_all`.

## Before opening a pull request

```bash
for f in install.sh tinybox.sh lib/*.sh tests/*.sh; do bash -n "$f"; done
shellcheck install.sh tinybox.sh lib/*.sh tests/*.sh
bash tests/render_test.sh /path/to/sing-box
```

Please also describe which distributions, init systems and architectures you tested on.
Real-machine testing matters more than anything else for a project like this.

## Commit messages

Short imperative subject line (`Fix NAT port selection for UDP`), optional body explaining why.
