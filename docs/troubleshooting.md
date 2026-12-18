# 故障排查

## 1. 看状态

```bash
tinybox status
```

确认「代理服务」为运行中，每个协议端口显示 `listen`。

## 2. 看日志

sing-box 日志默认关闭：

```bash
tinybox log on
tinybox logs -f          # 复现问题
tinybox log off
```

TinyBox 自身的操作日志：`/var/log/tinybox.log`。systemd 下也可用 `journalctl -u tinybox -n 100`。

## 3. 常见情况

| 现象 | 排查 |
| --- | --- |
| 服务启动失败 | `/etc/tinybox/bin/sing-box check -c /etc/tinybox/config.json` 查看具体错误 |
| 端口显示 down | 端口被其他程序占用：`ss -tulnp | grep 端口`，用 `tinybox port` 更换 |
| 客户端超时 | 云厂商安全组未放行端口（TCP 与 UDP 需分别放行） |
| 仅 Hysteria2 / TUIC 不通 | 本地网络限制 UDP；或安全组未放行 UDP |
| Reality 不通 | 服务器无法访问目标站点：`tinybox sni` 测试候选站点，`tinybox sni auto` 自动更换 |
| 用户连不上 | `tinybox user list` 查看是否已到期或超出流量；`tinybox user show NAME` 核对链接 |
| 流量统计显示不可用 | 系统无 nftables 或容器不允许（`nft list tables` 报错）；安装 `nftables` 后执行 `tinybox traffic on` |
| 端口跳跃不生效 | `nft list table inet tinybox` 查看 `hy2_hop` 链；安全组需放行整段 UDP 端口 |
| 升级后异常 | `tinybox snapshot list` 查看快照，`tinybox snapshot restore 1` 回到升级前 |
| 订阅更新失败 | 订阅端口未放行；`curl -I http://IP:端口/<token>/sub` 应返回 200 |
| 证书申请失败 | 80 端口被占用或未放行；域名未解析到本机；查看 acme.sh 日志 |
| 速度慢 | `tinybox speedtest` 测服务器带宽；`tinybox optimize --status` 确认 BBR |
| 可以连接但网页打不开 | 检查服务端 DNS：`tinybox dns 1.1.1.1` |

健康检查：`tinybox health`（异常时会自动重启并记录到日志）。

## 4. 重新生成

```bash
tinybox install --yes      # 按当前配置重装，保留密钥和端口
tinybox regen-keys         # 全部密钥重新生成（需要重新导入订阅）
```

## 5. 提交 issue

附上 `tinybox env` 与 `tinybox status` 输出，并删除 IP、UUID、密码与订阅 token。
