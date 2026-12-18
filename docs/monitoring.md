# 状态、健康检查与通知

## 状态面板

```bash
tinybox status
```

显示内容：版本、服务状态与运行时长、定时任务、sing-box 内存（RSS）与系统内存、内存限制、BBR、DNS、端口跳跃、WARP、流量统计开关；每个节点的端口监听情况与累计流量；每个用户的状态和已用流量。

```bash
tinybox traffic          # 用户与节点的上传 / 下载明细
tinybox health           # 立即做一次健康检查
```

## 定时任务

安装或升级后会创建 `tinybox-tick.timer`（systemd，每 5 分钟；OpenRC 下为 cron 条目），每次运行约 1-2 秒，完成后退出：

| 步骤 | 内容 |
| --- | --- |
| 流量 | 汇总 nftables 计数器到 `/etc/tinybox/stats.json` |
| 用户 | 到期 / 超额停用、每月重置、条件解除后恢复 |
| 聚合订阅 | 每小时刷新一次其他服务器的节点 |
| 健康检查 | 代理服务未运行或任一节点端口未监听时，先复查一次，仍异常则校验配置并重启；订阅服务异常时重启 |
| 证书 | 域名证书剩余不足 14 天时每天提醒一次 |
| 日报 | 到达设定的整点后发送一次（需要 Telegram） |

`tinybox stop` 会暂停自动重启，直到 `tinybox start`。查看定时任务：`systemctl list-timers tinybox-tick`。

## Telegram 通知

1. 在 Telegram 找 @BotFather 创建机器人，得到 Bot Token（形如 `123456:ABC...`）。
2. 给机器人发一条消息，然后用 @userinfobot 等方式拿到自己的 Chat ID。
3. 在服务器上执行：

```bash
tinybox notify tg 123456:ABC-DEF 987654321   # 保存并发送一条确认消息
tinybox notify test                         # 再发一条测试消息
tinybox notify events down,quota,expire     # 只接收部分事件
tinybox notify report-hour 9                # 每天 9 点后发送日报（服务器本地时间），off 关闭
tinybox notify report                       # 立即生成并发送日报
tinybox notify off
```

| 事件 | 触发条件 |
| --- | --- |
| `down` | 服务或端口异常（附带是否已自动重启） |
| `cert` | 域名证书剩余不足 14 天 |
| `quota` | 用户超出配额被停用、每月重置后恢复 |
| `expire` | 用户到期被停用 |
| `report` | 每日日报：服务状态、内存、各用户用量、停用用户、证书剩余天数 |

所有事件同时写入 `/var/log/tinybox.log`。Bot Token 保存在 `/etc/tinybox/tinybox.conf`（权限 600）。

菜单入口：`tb` → `17) 流量 / 健康检查 / 通知`。
