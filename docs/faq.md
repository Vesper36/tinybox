# 常见问题

**和已有的代理面板（x-ui、3x-ui、其他 sing-box / Xray）冲突吗？**
不冲突。TinyBox 使用独立的服务名 `tinybox` / `tinybox-sub`、独立目录 `/etc/tinybox`，自动避开已占用端口，不会停止或修改其他服务。

**为什么默认两个协议都用 443？**
Reality 用 TCP 443，Hysteria2 用 UDP 443，两者互不冲突，443 也最不容易被防火墙拦截。端口被占用时自动改用随机端口。

**Hysteria2 链接里为什么有 `insecure=1`？安全吗？**
没有域名时使用自签证书。链接同时带有 `pinSHA256`，支持证书固定的客户端会校验证书指纹。mihomo 配置使用 `fingerprint`，sing-box 配置内嵌证书，均可防中间人。配置域名后会自动换成正式证书。

**客户端提示不支持 salamander / obfs？**
客户端版本过旧，请升级 v2rayN、Shadowrocket、Clash Verge Rev 等到最新版。

**订阅地址是 HTTP，会泄露吗？**
订阅路径是 128 位随机数，但 HTTP 明文在传输中可被看到。建议配置域名使用 HTTPS，或在可信网络中更新订阅；怀疑泄露时执行 `tinybox rotate-token`。

**怎么换 Reality 的目标站点？**
`tinybox install --sni www.apple.com`（保留其他设置），然后在客户端更新订阅。

**怎么使用解锁 DNS？**
`tinybox dns 你的解锁DNS IP`，或面板 8 → 1。支持 `local`、普通 IP、`https://`、`tls://`。

**内存只有 128 MB 能用吗？**
可以，低内存模式会自动生效。建议只启用 Reality 一个协议，订阅服务使用 busybox。

**支持 IPv6-only 机器吗？**
支持。没有公网 IPv4 时链接使用 `[IPv6]` 地址。

**更新 sing-box 会不会把配置搞坏？**
`tinybox update-core` 下载新版本后先用新版本校验当前配置，失败会自动回滚到旧版本。

**如何迁移到新服务器？**
旧机执行 `tinybox backup`，把备份文件复制到新机，新机安装后执行 `tinybox restore 文件`，再用 `tinybox host auto` 更新地址并让客户端更新订阅。
