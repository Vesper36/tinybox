<div align="center">

# TinyBox

**一键安装 sing-box 代理与管理面板，适配各类 VPS**

[![ShellCheck](https://github.com/Vesper36/tinybox/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/Vesper36/tinybox/actions/workflows/shellcheck.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/Vesper36/tinybox?sort=semver)](https://github.com/Vesper36/tinybox/releases)

简体中文 | [English](README_EN.md)

</div>

TinyBox 是一个纯 Bash 编写的 [sing-box](https://github.com/SagerNet/sing-box) 部署与管理工具。一条命令完成环境检测、系统优化、内核安装、协议配置、订阅生成和防火墙放行；之后通过 `tinybox`（或 `tb`）菜单完成日常管理。它只管理自己创建的文件与服务，可以与机器上已有的其他代理并存，卸载后系统恢复原状。

**为什么选 TinyBox**：多用户配额、流量统计、健康检查、Telegram 通知、WARP 分流、端口跳跃、多服务器聚合订阅都在一个 Bash 工具里完成，而**常驻进程只有 sing-box 本身和一个约 1 MB 的 busybox 订阅服务**：没有 Web 面板、没有数据库、没有 nginx / cloudflared 常驻。流量由内核 nftables 计数，后台任务由每 5 分钟运行一次的 systemd timer 完成。实测 925 MB 内存的 VPS 上，5 个协议、3 个用户、WARP 分流同时开启时，sing-box RSS 在 55-70 MB 之间。

## 目录

- [特性](#特性)
- [与同类工具对比](#与同类工具对比)
- [支持的系统](#支持的系统)
- [一键安装](#一键安装)
- [快速上手](#快速上手)
- [管理面板](#管理面板)
- [命令行用法](#命令行用法)
- [订阅与客户端](#订阅与客户端)
- [多用户与流量](#多用户与流量)
- [监控与通知](#监控与通知)
- [解锁、WARP 与端口跳跃](#解锁warp-与端口跳跃)
- [升级、快照与回滚](#升级快照与回滚)
- [域名与 HTTPS](#域名与-https)
- [NAT VPS](#nat-vps)
- [系统优化](#系统优化)
- [安全与隐私](#安全与隐私)
- [常见问题](#常见问题)
- [卸载](#卸载)
- [免责声明](#免责声明)
- [许可证](#许可证)

## 特性

**部署**
- **默认双协议**：VLESS + Reality + Vision（TCP 443）与 Hysteria2（UDP 443，Salamander 混淆，自签证书通过 `pinSHA256` 固定）。
- **可选协议**：TUIC v5、Shadowsocks-2022（适合 NAT 机与中转）、AnyTLS、VLESS-WS-TLS（配合 CDN，需要域名）。
- **Reality 目标自动优选**：从服务器实测候选站点的 TLS 1.3 + HTTP/2 握手耗时，选最快的；`tinybox sni` 随时重测与切换。
- **环境自适应**：识别系统、包管理器、init（systemd / OpenRC）、架构、虚拟化类型（KVM / OpenVZ / LXC / incus / Docker）、内存、磁盘、IPv4 / IPv6、NAT、BBR 支持和已占用端口。
- **低内存模式**：按内存自动设置 `GOMEMLIMIT` 和 systemd `MemoryMax`，适合 128 MB 起步的小内存机器。
- **可还原的优化**：BBR + fq、按内存缩放的 TCP 缓冲区、小内存自动 swap、journald 限额、文件句柄上限；容器内自动跳过不允许的项目；`tinybox optimize --revert` 一键还原。

**订阅**
- **一个地址适配所有客户端**：`…/<token>/` 按 User-Agent 返回 Clash Meta / mihomo YAML、sing-box JSON 或 Base64；原有的固定文件地址继续可用。
- **用量显示**：设置了配额或到期日的用户，订阅返回 `Subscription-Userinfo`，客户端可直接显示已用流量与到期时间。
- **防扫描**：随机高位端口 + 128 位随机路径，未知路径一律 404；可选 IP 白名单（`tinybox sub-allow`）；配置域名后自动切换 HTTPS。
- **多服务器聚合**：`tinybox merge add <另一台的订阅>`，把多台服务器的节点合进一个订阅，每小时自动刷新，对方离线时保留上次内容。

**用户与流量**
- **多用户**：每个用户独立的 UUID / 密码与订阅地址；流量配额、到期日、每月重置日；超额或到期自动停用，条件解除后自动恢复。
- **无守护进程的流量统计**：每个用户一个路由标记，由内核 nftables 计数器统计，按用户、按节点查看（`tinybox traffic`）。

**运维**
- **状态面板**：服务运行时长、内存、每个节点的监听状态与流量、每个用户的用量（`tinybox status`）。
- **健康检查**：每 5 分钟检查服务与全部端口，异常时先复查，再校验配置并自动重启；证书到期前提醒。
- **Telegram 通知**：服务异常、证书将到期、用户超额 / 到期、每日日报，可按事件开关。
- **安全的更新**：sing-box 下载后校验官方 SHA256，配置校验或启动失败自动回滚；脚本更新前自动快照，失败自动回滚；`tinybox snapshot` 手动快照与恢复。

**路由**
- **解锁检测**：ChatGPT、Claude、Gemini、Netflix、Disney+、YouTube Premium、TikTok，可分别以服务器出口和 WARP 出口检测。
- **WARP 分流**：只把选定服务（如 OpenAI、Claude、Gemini、Netflix）经 Cloudflare WARP 出去，使用 sing-box 内置 WireGuard，无额外进程；也支持自定义解锁 DNS。
- **Hysteria2 端口跳跃**：nftables 转发一段 UDP 端口，自动避开已占用端口，重启后自动恢复，并写入链接、mihomo 与 sing-box 配置。
- **隐私优先**：sing-box 日志默认关闭；默认屏蔽 BT 与内网地址；服务端 DNS 可自定义。

**其他**
- **完整生命周期**：添加/移除协议、改端口、重命名节点、轮换订阅路径、重新生成密钥、备份/恢复、干净卸载（含定时任务与 nftables 表）。
- **中英双语**：默认中文，`LANG` 为英文环境或使用 `--lang en` 时显示英文。

## 与同类工具对比

同类工具大致分两类：Bash 一键脚本（如 fscarmen/sing-box、233boy/sing-box、mack-a/v2ray-agent），以及带数据库的 Web 面板（如 3x-ui、s-ui）。TinyBox 的取舍是：用脚本的体量，提供面板类工具常见的用户、流量与运维能力，且不增加常驻进程。

| 能力 | TinyBox 的实现 | 额外常驻开销 |
| --- | --- | --- |
| 多用户、配额、到期 | 用户写入同一组 sing-box 入站；定时任务执行停用与恢复 | 无 |
| 流量统计 | 每个用户一个路由标记，内核 nftables 计数 | 无 |
| 按客户端自动给订阅格式 | busybox httpd 的 sh CGI（Caddy 模式下用请求头匹配） | 无（沿用 1.0 的订阅服务，约 1 MB） |
| 健康检查、Telegram 通知 | systemd timer / cron，每 5 分钟运行约 1-2 秒 | 无 |
| WARP 分流 | sing-box 内置 WireGuard endpoint | 无新进程 |
| 端口跳跃 | 独立 nftables 表，重启后由服务启动前恢复 | 无 |
| 多服务器聚合订阅 | 每小时拉取并缓存对方订阅 | 无 |
| 升级回滚 | 升级前快照，失败自动恢复 | 无 |

刻意不做：Web 面板与数据库、十余种协议全量部署、常驻 nginx / cloudflared、按 IP 数限制设备。需要这些能力时，上述其他项目更合适。各项目的功能与常见问题整理见 [docs/comparison.md](docs/comparison.md)。

## 支持的系统

| 系统 | 版本 | init | 备注 |
| --- | --- | --- | --- |
| Debian | 10 / 11 / 12 / 13 | systemd | 推荐 |
| Ubuntu | 20.04 / 22.04 / 24.04 | systemd | 推荐 |
| CentOS / RHEL | 7 / 8 / 9 | systemd | CentOS 7 的 jq 由脚本自动下载静态版本 |
| Rocky / AlmaLinux | 8 / 9 | systemd | |
| Fedora | 38+ | systemd | |
| Alpine | 3.16+ | OpenRC | 需先 `apk add bash curl` |
| Arch Linux | 滚动 | systemd | |

| 架构 | 说明 |
| --- | --- |
| amd64 / arm64 / armv7 / s390x | sing-box 官方提供构建的架构均可使用（另支持 386、riscv64） |

| 虚拟化 | 说明 |
| --- | --- |
| KVM / Xen / VMware / Hyper-V / 物理机 | 全部功能 |
| OpenVZ / LXC / incus / Docker | 自动跳过不允许的优化项（如 swap、部分 sysctl） |

## 一键安装

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Vesper36/tinybox/main/install.sh)
```

非交互安装（适合批量部署）：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Vesper36/tinybox/main/install.sh) \
  --protocols reality,hy2 --name UK-Tiny --dns 1.1.1.1 --yes
```

也可以克隆仓库后本地运行：

```bash
git clone https://github.com/Vesper36/tinybox.git && cd tinybox && sudo bash install.sh
```

安装位置：程序在 `/etc/tinybox/script`，配置与证书在 `/etc/tinybox`，命令为 `/usr/local/bin/tinybox`（别名 `tb`），日志在 `/var/log/tinybox.log`。

## 快速上手

1. 运行上面的一键安装命令，按提示选择协议与节点名称（直接回车使用默认值）。
2. 安装结束后会显示每个节点的分享链接和订阅地址。
3. 把 **Clash Meta / mihomo** 或 **通用 Base64** 订阅地址导入客户端即可使用。
4. 之后输入 `tinybox` 或 `tb` 打开管理面板；`tinybox sub --qr` 随时查看链接与二维码。

更多细节见 [docs/quick-start.md](docs/quick-start.md)。

## 管理面板

不带参数运行 `tinybox` 打开面板：

```text
  _______ _             ____
 |__   __(_)           |  _ \
    | |   _ _ __  _   _| |_) | _____  __
    | |  | | '_ \| | | |  _ < / _ \ \/ /
    | |  | | | | | |_| | |_) | (_) >  <
    |_|  |_|_| |_|\__, |____/ \___/_/\_\
                   __/ |
                  |___/
  v1.1.0  sing-box 1.14.10  |  代理服务 运行中  |  203.0.113.10
  协议: reality,hy2,tuic,ss,anytls  |  用户: 3
------------------------------------------------------------
   1) 安装 / 重装
   2) 查看节点与订阅
   3) 添加协议
   4) 移除协议
   5) 修改端口
   6) 重命名节点
   7) 域名与 HTTPS
   8) DNS 与路由设置
   9) 系统优化 / SSH 加固
  10) 状态 / 日志 / 测速
  11) 更换订阅 Token / 重新生成密钥
  12) 更新脚本
  13) 更新 sing-box
  14) 备份 / 恢复
  15) 卸载
  16) 用户管理（配额 / 到期）
  17) 流量 / 健康检查 / 通知
  18) 工具：Reality 目标 / 解锁 / WARP / 端口跳跃 / 聚合订阅 / 快照
   0) 退出
------------------------------------------------------------
? 请选择:
```

`tinybox status` 输出示例：

```text
== 运行状态 ==
  TinyBox          1.1.0
  sing-box         1.14.10
  代理服务         运行中  up 2d 4h
  订阅服务         运行中 (busybox)
  定时任务         运行中
  RSS              56.3 MB   (系统 552 / 925 MB)
  内存限制         220MiB 500M
  BBR              bbr
  DNS              1.1.1.1
  日志             off
  节点地址         203.0.113.10
  端口跳跃         20000-20999 -> 443
  WARP             openai,claude,gemini
  流量统计         on

  节点                   协议                     端口   状态                   流量统计
  UK-Tiny-Reality        VLESS-Reality-Vision     443    tcp:listen             15.92 GB
  UK-Tiny-Hy2            Hysteria2                443    udp:listen             16.49 GB
  UK-Tiny-TUIC           TUIC v5                  28850  udp:listen             1.02 GB
  UK-Tiny-SS2022         Shadowsocks-2022         41861  tcp:listen udp:listen  3.90 GB
  UK-Tiny-AnyTLS         AnyTLS                   37254  tcp:listen             1.96 GB
  subscription           busybox                  45253  tcp:listen

  用户名                 状态         已用流量 (统计起始 2026-12-01)
  default                管理员       17.42 GB
  alice                  正常         11.62 GB / 100 GB
  bob                    已到期       2.10 GB
```

## 命令行用法

| 命令 | 作用 |
| --- | --- |
| `tinybox install [选项]` | 安装或重装（保留已有密钥和端口） |
| `tinybox sub [--qr]` | 显示分享链接、订阅地址（可显示二维码） |
| `tinybox add <协议> [端口]` / `remove <协议>` | 启用 / 停用协议：`reality` `hy2` `tuic` `ss` `anytls` `ws` |
| `tinybox port <协议> <端口>` | 修改端口 |
| `tinybox rename <协议> <名称>` / `rename --prefix <前缀>` | 重命名单个节点 / 全部节点 |
| `tinybox domain set <域名> [--method http\|cloudflare\|caddy]` | 配置域名与证书 |
| `tinybox dns <服务器>` | 服务端 DNS：`local`、`1.1.1.1`、`https://…`、`tls://…` |
| `tinybox block-bt on\|off` / `block-private on\|off` | 屏蔽 BT / 内网地址 |
| `tinybox log on\|off` / `low-mem auto\|on\|off` | 日志开关 / 低内存模式 |
| `tinybox rotate-token` / `regen-keys` | 更换订阅路径 / 重新生成全部密钥 |
| `tinybox host <地址>\|auto` | 链接中使用的地址（如 DDNS 域名） |
| `tinybox user list\|add\|show\|set\|enable\|disable\|reset\|rotate\|del` | 多用户、配额、到期，见 [docs/users.md](docs/users.md) |
| `tinybox traffic [show\|reset\|on\|off]` | 按用户 / 节点的流量统计 |
| `tinybox health` | 立即健康检查（异常自动重启） |
| `tinybox notify tg <Token> <ChatID>` / `test` / `events` / `report-hour` / `off` | Telegram 通知，见 [docs/monitoring.md](docs/monitoring.md) |
| `tinybox sni [test\|auto\|set 域名]` | 测试并选择 Reality 目标站点 |
| `tinybox unlock [--warp]` | 流媒体与 ChatGPT / Claude / Gemini 等服务的可用性检测 |
| `tinybox warp on [服务]\|off\|services\|domains\|status` | WARP 分流，见 [docs/routing.md](docs/routing.md) |
| `tinybox hop <起-止>\|off` | Hysteria2 端口跳跃 |
| `tinybox merge add <订阅> [--prefix P]` / `list` / `remove N` / `refresh` | 聚合其他服务器的节点 |
| `tinybox sub-allow <网段,…>\|off` | 订阅访问白名单 |
| `tinybox snapshot list\|create\|restore N` | 配置快照与回滚 |
| `tinybox status` / `logs [-f]` / `speedtest` / `env` | 状态 / 日志 / 测速 / 环境信息 |
| `tinybox optimize [--revert\|--status]` / `ssh` | 系统优化 / SSH 加固子菜单 |
| `tinybox update` / `update-core` | 更新脚本（先快照，失败自动回滚）/ 更新 sing-box（校验或启动失败自动回滚） |
| `tinybox backup [文件]` / `restore <文件>` | 备份 / 恢复 |
| `tinybox uninstall [--yes] [--purge]` | 卸载 |

安装选项：

| 选项 | 说明 |
| --- | --- |
| `--protocols reality,hy2,tuic,ss,anytls,ws` | 启用的协议（默认 `reality,hy2`） |
| `--name NAME` | 节点名称前缀（默认主机名），生成 `NAME-Reality`、`NAME-Hy2` 等 |
| `--dns DNS` | 服务端 DNS |
| `--sni HOST` | Reality 目标站点（默认自动探测支持 TLS 1.3 + H2 的站点） |
| `--port proto=PORT` | 指定端口，可重复，如 `--port tuic=8443` |
| `--nat-range 20000-20020` | NAT 机的外部端口范围 |
| `--host HOST` | 覆盖链接中的地址 |
| `--low-mem auto\|on\|off` | 低内存模式（默认 auto：内存 ≤ 1 GB 时启用） |
| `--optimize` / `--no-optimize` | 是否应用系统优化（不指定时交互询问，`--yes` 时默认应用） |
| `--block-bt 0\|1` / `--block-private 0\|1` | 屏蔽 BT / 内网地址（默认均为 1） |
| `--hop 20000-20999` | 开启 Hysteria2 端口跳跃 |
| `--no-traffic` | 不启用流量统计 |
| `--log` | 开启 sing-box 日志 |
| `--regen` | 重装时重新生成所有密钥 |
| `--yes` | 非交互，全部使用默认值 |
| `--lang zh\|en` | 界面语言 |

## 订阅与客户端

安装后会得到以下地址（`<token>` 为 32 位随机串）。**推荐直接使用第一个**，它会按客户端自动返回合适的格式：

| 地址 | 适用 |
| --- | --- |
| `http(s)://HOST:PORT/<token>/` | 自动识别：Clash 系得到 YAML，sing-box 得到 JSON，其他得到 Base64 |
| `http(s)://HOST:PORT/<token>/sub` | 通用 Base64：v2rayN、v2rayNG、Shadowrocket、NekoBox、Sub-Store |
| `http(s)://HOST:PORT/<token>/clash.yaml` | Clash Verge Rev、mihomo、FlClash、Stash |
| `http(s)://HOST:PORT/<token>/singbox.json` | sing-box 官方客户端（SFA / SFI / SFM，需 1.12 及以上） |
| `http(s)://HOST:PORT/<token>/links.txt` | 明文链接，便于手动复制 |

| 客户端 | 导入方法 |
| --- | --- |
| **v2rayN**（Windows） | 订阅分组 → 订阅设置 → 添加 `…/sub` → 更新订阅 |
| **Shadowrocket**（iOS） | 右上角 `+` → 类型选 Subscribe → 填 `…/sub`；或扫描 `tinybox sub --qr` 显示的二维码 |
| **Clash Verge Rev / mihomo** | 订阅 → 新建 → 远程 → 填 `…/clash.yaml`；建议开启 TUN 模式 |
| **sing-box**（SFA / SFI / SFM） | Profiles → New Profile → Remote → 填 `…/singbox.json` |
| **Sub-Store** | 新建单条订阅，类型「远程订阅」，填 `…/sub`，再按需输出到各客户端 |
| **NekoBox**（Android） | 分组 → 新建分组 → 类型订阅 → 填 `…/sub` |
| **Stash**（iOS） | 配置 → 从 URL 下载 → 填 `…/clash.yaml` |

客户端版本建议：Reality 需要 Xray-core 1.8+ / mihomo / sing-box；Hysteria2 的 Salamander 混淆需要较新的 v2rayN、Shadowrocket、mihomo 或 sing-box；AnyTLS 需要 sing-box 1.12+ 或 mihomo。详见 [docs/subscription.md](docs/subscription.md) 与 [docs/protocols.md](docs/protocols.md)。

多台服务器合成一个订阅：

```bash
tinybox merge add http://203.0.113.20:41234/<token>/ --prefix JP
```

## 多用户与流量

```bash
tinybox user add alice --quota 100 --expire 2027-06-30   # 100 GB，到期日
tinybox user add bob --expire 30d --reset-day 1          # 30 天，每月 1 日清零
tinybox user show alice --qr                             # 链接、专属订阅地址、二维码
tinybox user list
tinybox traffic                                          # 按用户 / 节点的用量
```

- 每个用户有独立的凭据与订阅地址，共用同一组端口；Shadowsocks-2022 仅管理员可用。
- 超出配额或到期自动停用；调高配额、延长到期或每月重置后自动恢复。
- 流量由内核 nftables 计数器统计（TinyBox 独立的 `inet tinybox` 表，不改动系统已有规则），没有常驻进程和数据库。部分容器不允许 nftables，此时多用户可用但没有用量统计。

详见 [docs/users.md](docs/users.md)。

## 监控与通知

- `tinybox status`：运行时长、内存、节点监听状态与流量、用户用量。
- `tinybox-tick` 定时任务每 5 分钟：汇总流量、执行配额与到期、健康检查（异常时复查后自动重启）、证书到期提醒、刷新聚合订阅。
- Telegram：`tinybox notify tg <Bot Token> <Chat ID>`，事件包括服务异常、证书将到期、用户超额 / 到期、每日日报。

详见 [docs/monitoring.md](docs/monitoring.md)。

## 解锁、WARP 与端口跳跃

```bash
tinybox sni                    # 实测 Reality 候选站点，tinybox sni auto 应用最快的
tinybox unlock                 # ChatGPT / Claude / Gemini / Netflix / Disney+ / YouTube / TikTok
tinybox warp on openai,claude,gemini,netflix   # 只有这些服务经 WARP 出去
tinybox unlock --warp          # 通过 WARP 出口再检测
tinybox hop 20000-20999        # Hysteria2 端口跳跃
```

详见 [docs/routing.md](docs/routing.md)。

## 升级、快照与回滚

```bash
tinybox update                 # 先自动快照，新版本重建配置或启动失败时自动回滚
tinybox snapshot list
tinybox snapshot restore 1
```

从 1.0 升级时 UUID、密码、密钥、端口和订阅地址全部保持不变，客户端无需任何操作。

## 域名与 HTTPS

没有域名也能完整使用。配置域名后：

- 订阅改走 HTTPS（Caddy 提供服务，证书由 acme.sh 或 Caddy 自动续期）；
- Hysteria2 / TUIC 改用正式证书，客户端不再需要 `insecure`；
- 可启用 VLESS-WS-TLS，套 Cloudflare 等 CDN 使用（默认端口 2053，属于 Cloudflare 支持的 HTTPS 端口）。

```bash
# 域名 A/AAAA 记录指向本机，且 80 端口空闲
tinybox domain set example.com
# 域名已开启 CDN 代理或机器为 NAT（无 80 端口）
tinybox domain set example.com --method cloudflare --cf-token <API Token>
# 启用 CDN 节点与 HTTP->HTTPS 跳转
tinybox add ws
tinybox domain redirect on
```

详见 [docs/domain-https.md](docs/domain-https.md)。

## NAT VPS

TinyBox 会对比公网 IP 与本机网卡地址来判断是否处于 NAT 之后。检测到 NAT 时会请你输入商家分配的端口范围，所有协议与订阅端口都会从中选取：

```bash
tinybox install --nat-range 20000-20020 --protocols reality,ss --yes
```

NAT 机建议使用 Reality + Shadowsocks-2022，并在需要域名时使用 Cloudflare DNS API 申请证书。详见 [docs/nat-vps.md](docs/nat-vps.md)。

## 系统优化

| 项目 | 内容 | 条件 |
| --- | --- | --- |
| 拥塞控制 | BBR + fq | 内核支持 BBR |
| TCP / UDP 缓冲区 | 上限按内存缩放：≤512M 4 MB，≤1G 8 MB，≤2G 16 MB，≤4G 32 MB，更大 64 MB | 允许修改 sysctl |
| 其他网络参数 | fastopen、mtu_probing、notsent_lowat、backlog、端口范围等 | 同上 |
| swap | 内存 < 1G 且无 swap 时创建 256 MB–1 GB swap 文件 | 非容器 |
| journald | 日志上限 50 MB（内存 < 1G）或 100 MB | systemd |
| 文件句柄 | nofile 1048576 | |

所有修改写入独立文件（`/etc/sysctl.d/99-tinybox.conf` 等），原值备份在 `/etc/tinybox/backup`。`tinybox optimize --revert` 或卸载时自动还原。

SSH 加固（改端口、仅密钥登录）是**可选**的子菜单，默认不启用；每一步都需要确认，修改前备份 `sshd_config`，`sshd -t` 校验失败会自动恢复。详见 [docs/optimization.md](docs/optimization.md)。

## 安全与隐私

- **不记录日志**：sing-box 日志默认关闭（`log.disabled`），需要排错时 `tinybox log on`，用完 `tinybox log off`。
- **订阅防扫描**：随机高位端口 + 128 位随机路径，根路径与错误路径不返回内容；泄露后 `tinybox rotate-token`（用户为 `tinybox user rotate`）即可失效旧地址；可用 `tinybox sub-allow` 限制来源网段。
- **证书固定**：无域名时，Hysteria2 / TUIC 链接携带 `pinSHA256`，mihomo 使用 `fingerprint`，sing-box 客户端直接内嵌证书，不是简单跳过验证。
- **防泄露建议**：客户端使用 TUN 模式 + fake-ip，并关闭 IPv6（生成的 mihomo 与 sing-box 配置已默认如此），可避免 DNS 与 WebRTC 泄露。
- **服务端防滥用**：默认屏蔽 BT 与访问服务器内网地址。
- **最小权限**：systemd 下服务仅保留网络相关 capability；配置与密钥文件权限为 600。
- **可校验**：sing-box 与 Caddy 的下载均校验官方发布的 SHA256。

## 常见问题

**能和机器上已有的 x-ui / 3x-ui / 其他 sing-box 共存吗？**
可以。TinyBox 使用独立的服务名（`tinybox`、`tinybox-sub`）和目录，自动避开已占用端口，从不修改其他服务。

**443 端口被占用怎么办？**
安装时会自动改用随机端口；也可以 `tinybox port reality 8443` 指定。

**Hysteria2 连不上？**
确认云厂商安全组放行了 UDP 端口；部分网络会限制 UDP，可改用 Reality。

**订阅更新失败？**
检查订阅端口是否在安全组中放行；HTTP 订阅在部分客户端需要允许明文请求，配置域名后可改用 HTTPS。

更多问题见 [docs/faq.md](docs/faq.md) 与 [docs/troubleshooting.md](docs/troubleshooting.md)。

## 卸载

```bash
tinybox uninstall
```

卸载会停止并删除 TinyBox 创建的服务与定时任务、删除它的 nftables 表、关闭它开放的防火墙端口、还原系统优化、移除证书与 acme.sh 定时任务，并删除 `/etc/tinybox`。通过包管理器安装的通用依赖（curl、jq 等）会保留。详见 [docs/uninstall.md](docs/uninstall.md)。

## 免责声明

本项目仅供学习与技术交流，用于保护个人网络隐私与安全。请在遵守所在国家和地区法律法规的前提下使用，任何违法用途与本项目及贡献者无关。

## 许可证

[MIT](LICENSE) © TinyBox contributors
