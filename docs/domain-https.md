# 域名与 HTTPS

## 作用

- 订阅改为 `https://域名:端口/<token>/…`，由 Caddy 提供；
- Hysteria2 / TUIC 改用正式证书（`insecure=0`）；
- 可启用 VLESS-WS-TLS 套 CDN；
- 可选 80 端口 HTTP → HTTPS 跳转。

Reality 与 Shadowsocks 不受影响，链接仍使用服务器 IP。

## 申请方式

| 方式 | 命令 | 要求 |
| --- | --- | --- |
| acme.sh HTTP-01（默认） | `tinybox domain set example.com` | 域名解析到本机；80 端口空闲且可从外网访问 |
| acme.sh Cloudflare DNS API | `tinybox domain set example.com --method cloudflare --cf-token <Token>` | 域名托管在 Cloudflare；Token 需 Zone.DNS 编辑权限 |
| Caddy 自动 HTTPS | `tinybox domain set example.com --method caddy` | 同 HTTP-01 |

可加 `--email you@example.com` 注册证书账户邮箱（可省略）；`--redirect` 同时开启 HTTP 跳转。

流程：

1. 通过 1.1.1.1 DoH 查询 A/AAAA 记录，与本机公网 IP 比较；不一致时提示（Cloudflare 方式跳过此检查）。
2. 申请 Let's Encrypt 证书（ECDSA P-384）。acme.sh 安装在 `/etc/tinybox/acme.sh`，自动续期任务写入 root 的 crontab。
3. 证书安装到 `/etc/tinybox/cert/<域名>.crt|key`；续期后自动重启 sing-box 与订阅服务。
4. 安装 Caddy 并切换订阅为 HTTPS，重新生成配置与订阅。

HTTP-01 续期时，acme.sh 会临时停止占用 80 端口的订阅服务（仅当开启了跳转时），完成后自动恢复。

## Cloudflare 设置

- 只用于证书与订阅：DNS 记录可以是「仅 DNS」（灰色云朵）。
- 使用 VLESS-WS-TLS 套 CDN：记录设为「已代理」（橙色云朵），SSL/TLS 模式选择 **Full (strict)**，并使用 Cloudflare DNS API 方式申请证书（HTTP-01 在开启「始终使用 HTTPS」时会失败）。
- 创建 API Token：My Profile → API Tokens → Create Token → 模板 Edit zone DNS → 选择对应域名。

## 反向代理（共用端口）

开启后 Caddy 在一个 HTTPS 端口上同时提供：

- 订阅（原订阅端口继续可用，显示的地址改为反向代理端口；端口为 443 时地址不带端口号）；
- VLESS-WS 与带 TLS 的 VMess-WS：两者改为只监听 `127.0.0.1`，Caddy 按 WebSocket 路径转发，不再各占一个公网端口，防火墙中原端口会自动关闭。

```bash
tinybox set --reverse-proxy on --proxy-port 8443
tinybox set --reverse-proxy off
```

端口选择：Reality 默认占用 TCP 443，两个程序不能监听同一个 TCP 端口，所以 Reality 在 443 时建议反向代理使用 8443（也是 Cloudflare 支持的 HTTPS 端口，可直接套 CDN）。如果希望反向代理用 443，先把 Reality 改到其他端口：`tinybox port reality 8443`，再 `tinybox set --proxy-port 443`。端口与其他 TCP 节点冲突时会拒绝修改并回滚。

## 常用命令

```bash
tinybox domain show
tinybox domain redirect on|off
tinybox domain cdn-addr 104.16.1.1   # CDN 优选地址
tinybox add ws
tinybox domain remove                # 移除域名，回到自签证书与 HTTP 订阅（VMess 改回无 TLS，反向代理关闭）
tinybox set --domain example.com --cert-method http --reverse-proxy on   # 用参数一次完成
tb config domain                     # 向导界面
```

面板中「域名与 HTTPS」还提供 DNS 检查与立即续期。

## 注意

- 订阅端口是随机高位端口，需要在安全组放行（TCP）。
- 证书失败的详细原因见 `/var/log/tinybox.log` 与 `/etc/tinybox/acme.sh/data/acme.sh.log`。
- Let's Encrypt 对同一域名有频率限制（每周 5 张重复证书），调试时不要反复强制申请。
