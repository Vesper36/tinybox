# 订阅

## 地址

订阅由 `tinybox-sub` 服务提供，端口为随机高位端口，路径为 32 位随机十六进制 token：

| 文件 | 内容 |
| --- | --- |
| `/<token>/` | 自动识别客户端：按 User-Agent 返回对应格式（1.1 新增，推荐） |
| `/<token>/sub` | 所有分享链接的 Base64（通用订阅） |
| `/<token>/clash.yaml` | Clash Meta / mihomo 完整配置 |
| `/<token>/singbox.json` | sing-box 客户端完整配置（1.12+ 格式） |
| `/<token>/links.txt` | 明文分享链接 |

根路径返回空页面，错误路径返回 404，不提供目录列表。原有的四个固定文件地址保持不变。

## 聚合与分协议订阅

| 方式 | 参数 | 地址 |
| --- | --- | --- |
| 聚合（默认） | `--sub-mode aggregated` | `…/<token>/` 与 `sub`、`clash.yaml`、`singbox.json`、`links.txt`，包含全部节点（以及合并的其他服务器） |
| 分协议 | `--sub-mode separate` | `…/<token>/<协议>/`，如 `…/hy2/`、`…/vmess/`，每个只含一个节点，同样有四种文件 |
| 两者都要 | `--sub-mode both` | 以上全部 |

- 显示名称：聚合订阅默认显示节点前缀，`--sub-name 名称` 可修改。自动识别地址返回 `Content-Disposition: attachment; filename*=UTF-8''名称` 与 `Profile-Title: base64:...`，Clash Verge Rev、mihomo 系、Hiddify 等客户端会用它作为配置名；Caddy 模式下固定文件地址也带这两个头。分协议订阅以节点名称命名，用户订阅名称后加 `-用户名`。
- 订阅端口：`--sub-port 端口` 指定，`--sub-port random` 随机选择 50000 以上的空闲端口（新安装默认也是如此）。修改端口后旧端口立即失效，请同步更新客户端。
- 用户订阅同样遵循这些设置；只选分协议订阅时，聚合地址返回 404。
- 修改：`tinybox set --sub-mode both --sub-name HK-Home --sub-port random`，或面板第 19 项。

## 自动识别客户端

`http(s)://HOST:PORT/<token>/`（注意结尾的 `/`）按请求的 User-Agent 返回：

| User-Agent 包含 | 返回 |
| --- | --- |
| `clash`、`mihomo`、`stash`、`flclash`、`nyanpasu`（含 Clash Verge Rev） | `clash.yaml` |
| `sing-box`、`singbox`，或以 `SFA/` `SFI/` `SFM/` `SFT/` 开头 | `singbox.json` |
| 其他（v2rayN、v2rayNG、Shadowrocket、NekoBox 等） | Base64 通用订阅 |

可用 `?format=clash|singbox|base64|links` 强制指定格式。响应带 `Content-Disposition`（客户端里的订阅名为节点前缀）、`Profile-Update-Interval: 12`，以及用户设置了配额或到期日时的 `Subscription-Userinfo`。

busybox 模式由一个几十行的 sh CGI 脚本实现（每次请求运行一次，不常驻）；Caddy 模式（配置域名后）用请求头匹配实现，不输出 `Subscription-Userinfo`。

## 多用户

每个用户有自己的 token 和同样的一组地址，内容只包含该用户的凭据（不含 Shadowsocks-2022）。见 [users.md](users.md)。

## 聚合多台服务器

把其他服务器的节点合并进本机的管理员订阅，客户端只需导入一个地址：

```bash
tinybox merge add http://203.0.113.20:41234/<token>/clash.yaml --prefix JP   # 任意一种订阅地址都可以
tinybox merge list
tinybox merge refresh
tinybox merge remove 1
```

- 对方需要提供与 TinyBox 相同的文件组（`links.txt` 或 `sub`，以及 `clash.yaml`、`singbox.json`），TinyBox 1.0 及以上均可。
- 链接、mihomo 节点与分组、sing-box 出站与分组全部合并；`--prefix` 给对方节点名加前缀，名称冲突时会拒绝添加并提示使用前缀。
- 定时任务每小时刷新一次；对方暂时不可达时保留上次获取的内容。
- 仅合并到管理员订阅，不进入其他用户的订阅。

## 服务端程序

- 无域名：优先使用 busybox httpd（Debian/Ubuntu 的 `busybox`、Alpine 的 `busybox-extras`、Fedora/Arch 的 `busybox`），内存占用约 1 MB。
- busybox 不可用（如 RHEL 系）或配置了域名：使用 Caddy（官方 GitHub 发布版，校验 SHA256），域名模式下提供 HTTPS。

## mihomo 配置要点

- `ipv6: false`，DNS `enhanced-mode: fake-ip`，国内域名用阿里/腾讯 DoH，境外域名通过代理用 1.1.1.1 / 8.8.8.8 DoH 解析。
- 规则：内网直连 → 广告拦截 → 国内域名/IP 直连 → 其余走 `Proxy`。
- 分组：`Proxy`（手动选择）与 `Auto`（url-test 自动测速）。
- TUN 默认关闭，由客户端界面开启（Clash Verge Rev：设置 → TUN 模式）。

## sing-box 配置要点

- TUN 入站（仅 IPv4 地址，`strict_route`）+ 本地 mixed 端口 `127.0.0.1:2080`。
- DNS：国内域名走 223.5.5.5 DoH，其余走 fake-ip / 经代理的 1.1.1.1 DoH，AAAA 查询直接返回空，避免 IPv6 泄露。
- 规则集从 SagerNet 官方 rule-set 分支在线下载（经代理）。
- 需要 sing-box 1.12 或更新版本的客户端。

## 客户端导入

| 客户端 | 使用的地址 | 步骤 |
| --- | --- | --- |
| v2rayN | `…/sub` | 订阅分组 → 订阅分组设置 → 添加 → 更新当前订阅 |
| v2rayNG | `…/sub` | 订阅分组设置 → `+` → 更新订阅 |
| Shadowrocket | `…/sub` | `+` → 类型 Subscribe；或扫码 |
| Clash Verge Rev | `…/clash.yaml` | 订阅 → 新建 → 远程 |
| mihomo（命令行） | `…/clash.yaml` | 下载为 `config.yaml`，或写入 `proxy-providers` |
| FlClash | `…/clash.yaml` | 配置 → 添加 → URL |
| Stash | `…/clash.yaml` | 配置 → 从 URL 下载 |
| sing-box（SFA/SFI/SFM） | `…/singbox.json` | Profiles → New Profile → Remote |
| NekoBox | `…/sub` | 分组 → 新建分组 → 订阅 |
| Sub-Store | `…/sub` | 单条订阅 → 远程订阅，再输出到其他客户端格式 |

## 维护

```bash
tinybox rotate-token   # 更换管理员订阅路径，旧地址立即失效（用户：tinybox user rotate NAME）
tinybox sub-allow 203.0.113.0/24   # 只允许指定网段获取订阅（busybox 模式）
tinybox rename hy2 HK-Fast   # 重命名节点，订阅自动更新
tinybox host my.ddns.example # 链接中改用 DDNS 地址（auto 恢复为公网 IP）
```

订阅文件在每次修改后自动重新生成；客户端点「更新订阅」即可获取。
