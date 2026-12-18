# NAT VPS

NAT 机（常见于 LXC / incus / OpenVZ 小鸡）只有内网 IP，商家把一段外部端口映射进来，通常一一对应（外部 20001 → 内部 20001）。

## 自动识别

安装时比较公网 IP（通过 ipify 等服务获取）与本机网卡地址；公网 IP 不在任何网卡上即视为 NAT。

检测到 NAT 时会提示输入端口范围，例如 `20000-20020`。之后所有协议端口和订阅端口都从该范围选择。

```bash
tinybox install --nat-range 20000-20020 --protocols reality,ss --yes
```

## 建议

- **协议**：Reality（TCP）+ Shadowsocks-2022（TCP/UDP）。如果商家同时映射 UDP，可加 Hysteria2。
- **地址**：映射到另一个公网 IP 或使用 DDNS 时，用 `tinybox host <地址>` 设置链接中的地址。
- **端口**：Reality 不必使用 443，任意映射端口都可以。手动指定：`tinybox port reality 20001`。
- **证书**：80 端口通常不可用，使用 Cloudflare DNS API：`tinybox domain set example.com --method cloudflare --cf-token <Token>`。
- **内存**：低内存模式（auto）会在内存 ≤ 1 GB 时限制 sing-box 内存；128 MB 的机器建议只开 1–2 个协议。
- **优化**：容器内无法修改内核参数和 swap，TinyBox 会自动跳过这些项目。

## 端口映射不是一一对应时

如果外部端口与内部端口不同（例如外部 31001 → 内部 443），目前需要：

1. 用 `tinybox port <协议> <内部端口>` 设置服务实际监听的端口；
2. 在客户端中手动把端口改为外部端口。

可在 issue 中反馈你的商家映射方式，以便后续支持。
