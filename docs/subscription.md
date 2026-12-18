# 订阅

## 地址

订阅由 `tinybox-sub` 服务提供，端口为随机高位端口，路径为 32 位随机十六进制 token：

| 文件 | 内容 |
| --- | --- |
| `/<token>/sub` | 所有分享链接的 Base64（通用订阅） |
| `/<token>/clash.yaml` | Clash Meta / mihomo 完整配置 |
| `/<token>/singbox.json` | sing-box 客户端完整配置（1.12+ 格式） |
| `/<token>/links.txt` | 明文分享链接 |

根路径返回空页面，错误路径返回 404，不提供目录列表。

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
tinybox rotate-token   # 更换订阅路径，旧地址立即失效
tinybox rename hy2 HK-Fast   # 重命名节点，订阅自动更新
tinybox host my.ddns.example # 链接中改用 DDNS 地址（auto 恢复为公网 IP）
```

订阅文件在每次修改后自动重新生成；客户端点「更新订阅」即可获取。
