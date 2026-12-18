# 卸载

```bash
tinybox uninstall          # 交互确认
tinybox uninstall --yes    # 直接卸载
tinybox uninstall --purge  # 同时删除 /var/log/tinybox.log
```

## 卸载会做什么

1. 停止并删除 `tinybox`、`tinybox-sub` 服务与 `tinybox-tick` 定时任务（systemd unit / timer 或 OpenRC 脚本与 cron 条目）。
2. 删除 TinyBox 自己的 nftables 表 `inet tinybox`（流量统计与端口跳跃规则）。
3. 关闭 TinyBox 在 ufw / firewalld / iptables 中开放的端口（只删除自己添加的规则）。
4. 还原系统优化：删除 sysctl / journald / limits / 模块配置，恢复 sysctl 原值，关闭并删除 swap 文件、恢复 fstab。
5. 如曾使用 SSH 加固，询问是否一并还原 `sshd_config`（默认还原）。
6. 卸载 acme.sh 并移除其续期任务，删除 TinyBox 的 crontab 条目。
7. 删除 `/etc/tinybox`（sing-box、Caddy、证书、配置、用户、流量统计、快照、备份）和 `/usr/local/bin/tinybox`、`tb`。

## 不会做什么

- 不会卸载通过包管理器安装的通用工具（curl、jq、openssl、qrencode、busybox 等）。
- 不会触碰其他代理或服务。

卸载前如需保留配置，先执行 `tinybox backup`（备份文件默认保存在 `/root`，包含配置、证书、用户与流量统计）。重装后 `tinybox restore <文件>` 即可恢复原有的链接与订阅地址。
