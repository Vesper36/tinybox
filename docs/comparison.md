# 同类项目对比笔记

本文整理了几个常用的一键代理脚本 / 面板的公开功能说明（以各项目 README 为准，2026 年 12 月查阅），用于确定 TinyBox 的取舍。各项目定位不同，没有绝对的好坏；这里只记录差异，方便按需选择。

## 对比对象

| 项目 | 形态 | 内核 | 定位 |
| --- | --- | --- | --- |
| [fscarmen/sing-box](https://github.com/fscarmen/sing-box) | Bash 脚本 + nginx | sing-box（可选 cloudflared） | 协议覆盖最全（十余种），Argo 隧道、动态订阅、按客户端输出 |
| [233boy/sing-box](https://github.com/233boy/sing-box) | Bash 脚本 + Caddy | sing-box | 多配置并存，命令行参数极简，增改查删快 |
| [mack-a/v2ray-agent](https://github.com/mack-a/v2ray-agent) | Bash 脚本 | Xray-core / sing-box | 八合一，WARP / IPv6 / SOCKS5 分流、端口跳跃、Docker Reality |
| [MHSanaei/3x-ui](https://github.com/MHSanaei/3x-ui) | Go Web 面板 + SQLite / PostgreSQL | Xray-core | 完整 Web 面板：多用户、配额、到期、IP 限制、多节点、Telegram 机器人、API |
| yonggekkk/sing-box-yg、alireza0/s-ui | 脚本 / Web 面板 | sing-box | 与上述两类相近（脚本型多协议 + Argo，或 sing-box Web 面板） |

## 用户普遍看重的能力

- **一条命令装好**，默认值可用，NAT 机、IPv6-only、小内存机也能跑。
- **一个订阅地址走天下**：按客户端（Clash / sing-box / v2rayN / Shadowrocket）自动给出合适格式。
- **多用户与流量管理**：配额、到期自动停用、客户端里能看到已用流量与到期时间。
- **流媒体与 ChatGPT 等服务解锁**：先检测出口能否访问，再把特定服务分流到 WARP 或解锁 DNS。
- **运维省心**：异常自动拉起、证书到期提醒、Telegram 通知、出错能回滚。
- **多台服务器**：把几台机器的节点合进同一个订阅。

## 常见痛点（来自各项目的 issue 与说明中反复出现的主题）

| 痛点 | 说明 |
| --- | --- |
| 资源占用 | Web 面板需要常驻 Web 服务与数据库；部分脚本额外常驻 nginx、cloudflared 等进程，128-256 MB 的小机器压力大 |
| 小机 / NAT 兼容性 | 容器（OpenVZ / LXC）里 sysctl、swap、iptables 受限导致安装失败；NAT 机只有少量端口 |
| 订阅暴露 | 订阅走固定端口或可猜测路径，被扫描后泄露全部节点；HTTP 明文 |
| 客户端兼容 | 同一份配置在不同客户端字段不一致（自签证书、混淆、端口跳跃写法不同） |
| 缺少健康检查 | 内核崩溃或端口被占后无人发现，直到用户反馈 |
| 多服务器管理 | 每台机器各一份订阅，客户端里维护繁琐 |
| 升级风险 | 升级后配置格式变化导致服务起不来，缺少一键回滚 |

## TinyBox 的取舍

TinyBox 的核心是 **低内存、不常驻多余进程、可还原**。新功能都按这个原则实现：

| 能力 | 实现方式 | 常驻开销 |
| --- | --- | --- |
| 多用户、配额、到期 | 用户写在 sing-box 入站里；用量由内核 nftables 计数器统计（每个用户一个路由标记），每 5 分钟一次性任务汇总 | 无新增常驻进程 |
| 状态面板、流量统计 | `tinybox status` / `tinybox traffic` 读取计数器 | 无 |
| 健康检查、Telegram 通知 | systemd timer（OpenRC 用 cron）每 5 分钟运行一次 | 无（运行约 1-2 秒） |
| 自动识别客户端的订阅 | busybox httpd 的 CGI（一个几十行的 sh 脚本），Caddy 模式下用请求头匹配 | 约 1 MB（与 1.0 相同） |
| WARP 分流 | sing-box 自带的 WireGuard endpoint，只分流选定的服务 | 无新增进程 |
| 端口跳跃 | 独立的 nftables 表 `inet tinybox`，不改动系统已有规则 | 无 |
| 聚合多台服务器 | 定时拉取对方订阅并缓存，失败时保留上次结果 | 无 |
| 升级回滚 | 升级前自动快照，配置校验或服务启动失败即恢复 | 无 |

刻意不做的部分：

- **Web 面板与数据库**：会显著增加内存占用和攻击面；TinyBox 用 SSH + 菜单 / 命令行管理。
- **十余种协议全量部署**：只保留实测可靠、客户端支持广泛的组合（Reality、Hysteria2、TUIC、SS-2022、AnyTLS、WS-CDN）。
- **常驻 cloudflared / nginx**：NAT 机推荐使用商家端口范围或 WS + CDN；需要 Argo 隧道的场景，上面的脚本类项目更合适。
- **按 IP 数限制设备**：需要常驻日志分析或 fail2ban，与低内存目标冲突。
