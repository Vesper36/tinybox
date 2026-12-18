# 系统优化

`tinybox optimize` 或安装时选择「应用系统优化」。所有项目都写入 TinyBox 自己的文件，并记录原值，可完整还原。

## 项目

### 拥塞控制

内核支持 BBR（≥ 4.9 且存在 `tcp_bbr` 模块）时设置 `net.core.default_qdisc=fq` 与 `net.ipv4.tcp_congestion_control=bbr`，并写入 `/etc/modules-load.d/tinybox-bbr.conf` 开机加载模块。

### sysctl（`/etc/sysctl.d/99-tinybox.conf`）

缓冲区上限按内存缩放：

| 内存 | rmem_max / wmem_max |
| --- | --- |
| ≤ 512 MB | 4 MB |
| ≤ 1 GB | 8 MB |
| ≤ 2 GB | 16 MB |
| ≤ 4 GB | 32 MB |
| > 4 GB | 64 MB |

其他：`tcp_rmem` / `tcp_wmem`、`udp_rmem_min` / `udp_wmem_min`、`netdev_max_backlog`、`somaxconn`、`tcp_max_syn_backlog`、`tcp_fastopen=3`、`tcp_mtu_probing=1`、`tcp_slow_start_after_idle=0`、`tcp_notsent_lowat=16384`、`tcp_fin_timeout=15`、`tcp_keepalive_time=600`、`ip_local_port_range`、`fs.file-max`，内存小于 2 GB 且非容器时 `vm.swappiness=10`。

每一项先读取当前值备份到 `/etc/tinybox/backup/sysctl.orig`，再尝试写入；不被允许的项目（容器中常见）会跳过，不会中断安装。

### swap

内存小于 1 GB、不在容器中、且当前没有任何 swap 时，创建 `/swapfile-tinybox`：磁盘剩余 < 3 GB 时 256 MB，< 8 GB 时 512 MB，否则 1 GB，并写入 `/etc/fstab`（原文件先备份）。

### journald

systemd 系统写入 `/etc/systemd/journald.conf.d/99-tinybox.conf`，`SystemMaxUse` 为 50 MB（内存 < 1 GB）或 100 MB，保留一周。

### 文件句柄

`/etc/security/limits.d/99-tinybox.conf` 设置 nofile 1048576；服务文件中也设置了 `LimitNOFILE`。

## 低内存模式

与系统优化独立，`tinybox low-mem auto|on|off`：

| 内存 | GOMEMLIMIT | MemoryMax |
| --- | --- | --- |
| ≤ 256 MB | 64 MiB | 160 MB |
| ≤ 512 MB | 128 MiB | 300 MB |
| ≤ 1 GB | 220 MiB | 500 MB |
| 更大（仅 on 时） | 内存的 30% | 内存的 60% |

## 还原

```bash
tinybox optimize --status
tinybox optimize --revert
```

还原会删除上述文件、把 sysctl 恢复为备份值、关闭并删除 swap 文件、恢复 fstab。卸载时自动执行。

## SSH 加固（可选）

面板 9 → 3，或 `tinybox ssh`。默认不启用，所有操作需要确认：

- **修改端口**：检查端口空闲 → 防火墙放行新端口 → SELinux 下添加 `ssh_port_t` → 修改配置 → `sshd -t` 校验 → 重启 sshd（兼容 Ubuntu 的 socket 激活）。
- **仅密钥登录**：必须已存在非空的 `authorized_keys`，否则拒绝执行；设置 `PasswordAuthentication no`、`KbdInteractiveAuthentication no`、`PermitRootLogin prohibit-password`。
- **还原**：删除 TinyBox 写入的配置并恢复原始 `sshd_config` 备份。

系统支持 `sshd_config.d` 时写入 `/etc/ssh/sshd_config.d/00-tinybox.conf`，否则修改主配置（先备份）。操作时请保持当前会话不断开，新开窗口测试登录成功后再退出。别忘了在云厂商安全组放行新端口。
