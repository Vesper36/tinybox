# Reality 目标、解锁检测、WARP 分流与端口跳跃

菜单入口：`tb` → `18) 工具`。

## Reality 目标站点

Reality 借用目标站点的 TLS 握手，目标站点离服务器越近、握手越快，连接越稳定。

```bash
tinybox sni                     # 从本机测试内置候选站点：必须支持 TLS 1.3 + HTTP/2，按握手耗时排序
tinybox sni test a.com b.com    # 测试指定站点
tinybox sni auto                # 选耗时最短的站点并应用
tinybox sni set www.apple.com   # 指定站点（不满足条件时会提示）
```

安装时也会自动测试并选择最快的候选站点。修改目标站点会改变链接中的 `sni`，客户端需要更新订阅；UUID、密钥和端口不变。

## 流媒体与 ChatGPT 等服务检测

```bash
tinybox unlock          # 以服务器出口检测
tinybox unlock --warp   # 通过 WARP 出口再检测一次（需先 tinybox warp on）
```

检测项目：出口 IP / 归属，ChatGPT、Claude、Gemini、Netflix（完整 / 仅自制剧）、Disney+（粗略判断）、YouTube Premium 地区、TikTok 地区。结果基于公开页面的特征，服务商规则变化时可能不准，仅供参考。`--warp` 会临时启动一个只走 WARP 的 sing-box 进程，检测结束立即退出。

## WARP 分流

把选定服务的流量经 Cloudflare WARP 出去，其余流量仍走服务器原生出口。使用 sing-box 内置的 WireGuard endpoint，不安装 wgcf、wireguard-tools，也不新增进程。

```bash
tinybox warp on                                  # 注册免费 WARP 账户，默认分流 openai,claude,gemini
tinybox warp on openai,netflix,disney            # 指定服务
tinybox warp services openai,claude,gemini,youtube
tinybox warp domains example.com,example.org     # 额外的自定义域名（按后缀匹配）
tinybox warp status
tinybox warp off
```

可选服务：`openai` `claude` `gemini` `netflix` `disney` `youtube` `tiktok` `spotify`（域名列表见 `templates/rules/services.json`）。分流按域名匹配，客户端需要以域名方式发起连接（fake-ip / 远程 DNS 模式默认如此）。

WARP 账户信息保存在 `/etc/tinybox/tinybox.conf`；`tinybox warp reset` 重新注册。也可以继续使用 `tinybox dns <解锁DNS>` 的方式解锁，两者可同时使用。

## Hysteria2 端口跳跃

客户端在一段 UDP 端口范围内轮换端口，可缓解运营商对单一 UDP 端口的限速或阻断。

```bash
tinybox hop 20000-20999    # 把 UDP 20000-20999 转发到 Hysteria2 端口
tinybox hop off
tinybox install --hop 20000-20999 ...   # 安装时直接开启
```

- 规则写在 TinyBox 独立的 nftables 表 `inet tinybox` 中（`redirect`），不修改系统已有的 iptables / nftables 规则；卸载或 `hop off` 时删除。
- 范围内已被其他程序占用的 UDP 端口会被自动排除；TinyBox 之后分配 UDP 端口时也会避开该范围。
- 重启后由 `tinybox` 服务启动前自动恢复规则。
- 订阅同步更新：链接带 `mport=20000-20999`，mihomo 配置带 `ports` 与 `hop-interval`，sing-box 配置带 `server_ports` 与 `hop_interval`。不支持端口跳跃的客户端继续使用主端口。
- 云厂商安全组需要放行整个 UDP 范围。

## 订阅访问白名单

```bash
tinybox sub-allow 203.0.113.0/24,198.51.100.7   # 只允许这些 IPv4 网段获取订阅
tinybox sub-allow off
```

busybox 订阅服务（无域名）与 Caddy（配置域名后）都会生效，按连接的源地址判断（不信任 `X-Forwarded-For` 等转发头）。适合固定 IP 的家庭网络或中转机拉取订阅。
