# 协议说明

| 协议 | 传输 | 默认端口 | 特点 | 适用场景 |
| --- | --- | --- | --- | --- |
| VLESS + Reality + Vision | TCP | 443 | 借用真实网站的 TLS 握手，无需域名和证书，抗探测 | 默认首选 |
| Hysteria2 | UDP | 443 | 基于 QUIC，弱网与高丢包下速度快；Salamander 混淆隐藏 QUIC 特征 | 线路丢包高、需要速度 |
| TUIC v5 | UDP | 随机 | QUIC，BBR 拥塞控制，0-RTT | Hysteria2 的备选 |
| Shadowsocks-2022 | TCP + UDP | 随机 | 结构简单、开销小，`2022-blake3-aes-128-gcm` | NAT 机、中转、落地 |
| AnyTLS | TCP | 随机 | TLS 外壳 + 填充，弱化 TLS-in-TLS 流量特征；sing-box 1.12+ / mihomo 支持 | Reality 之外的 TCP 备选 |
| VLESS + WS + TLS | TCP | 2053 | 可套 Cloudflare 等 CDN，IP 被墙时可救急 | 已有域名、需要 CDN |

## Reality

- 目标站点（SNI）安装时自动探测：从本机测试十余个候选站点（`www.microsoft.com`、`www.apple.com`、`www.cloudflare.com` 等）是否支持 TLS 1.3 与 HTTP/2，选握手最快的一个。也可以 `--sni` 指定，或安装后用 `tinybox sni` 重新测试与切换（见 [routing.md](routing.md)）。
- 每次安装生成独立的 x25519 密钥对和 8 字节 short id。
- 客户端指纹默认 `chrome`。

## Hysteria2

- 无域名时使用自签 ECDSA 证书（CN 默认 `bing.com`，有效期 10 年），链接中带 `insecure=1&pinSHA256=<证书 SHA256>`。支持证书固定的客户端会校验指纹，因此即使 `insecure=1` 也能防中间人。
- mihomo 配置使用 `fingerprint` 字段，sing-box 客户端配置直接内嵌证书并正常校验。
- 配置域名后自动换用正式证书，链接变为 `sni=<域名>&insecure=0`。
- 默认启用 Salamander 混淆，客户端需要支持 `obfs=salamander`。

- 可选端口跳跃：`tinybox hop 20000-20999`（见 [routing.md](routing.md)）。

## TUIC v5

- 与 Hysteria2 共用证书。UUID 与 Reality 共用，密码独立。
- `udp_relay_mode=native`，`congestion_control=bbr`。

## Shadowsocks-2022

- 方法 `2022-blake3-aes-128-gcm`，16 字节随机密钥（Base64）。
- 同时监听 TCP 与 UDP；链接按 SIP002 写为 `ss://方法:密码@主机:端口`（密码做 URL 编码）。
- 没有 TLS 外壳，不建议在审查严格的网络中直连使用，适合作为中转落地或 NAT 机内部使用。

## AnyTLS

- `tinybox add anytls`。与 Hysteria2 / TUIC 共用证书：无域名时为自签证书，mihomo 配置使用 `fingerprint` 固定、sing-box 配置内嵌证书；有域名时使用正式证书。
- 链接格式 `anytls://密码@主机:端口?sni=...&insecure=0|1`。
- 客户端：sing-box 1.12+、mihomo（Clash Verge Rev、FlClash 等）、较新的 NekoBox / v2rayN。

## VLESS-WS-TLS（CDN）

- 需要先完成「域名与 HTTPS」。
- 默认端口 2053，被占用时依次尝试 2083、2087、2096、8443（均为 Cloudflare 支持的 HTTPS 端口）。
- 在 Cloudflare 中把域名设置为「已代理」（橙色云朵），SSL/TLS 模式选 Full 或 Full (strict)。
- `tinybox domain cdn-addr <优选IP或域名>` 可设置客户端连接的 CDN 地址，Host 与 SNI 保持为你的域名。
- 路径为随机生成，链接带 `?ed=2048` 启用 early data。

## 增删协议

```bash
tinybox add tuic            # 自动选端口
tinybox add anytls
tinybox add ss 30001        # 指定端口
tinybox remove tuic
tinybox port hy2 8443
```

至少需要保留一个协议。所有修改都会先用 `sing-box check` 校验，失败时保持原配置不变。
