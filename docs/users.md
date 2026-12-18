# 多用户、流量配额与到期

TinyBox 1.1 起支持多个用户。每个用户有独立的 UUID / 密码和独立的订阅地址，可以设置流量配额、到期日和每月重置日，超额或到期后自动停用。

安装时创建的凭据属于管理员（`default`），升级不会改变它们，原有链接与订阅地址继续可用。

## 命令

```bash
tinybox user add alice --quota 100 --expire 2027-06-30   # 100 GB，到 2027-06-30 为止
tinybox user add bob --expire 30d --reset-day 1          # 30 天后到期，每月 1 日清零流量
tinybox user list                                        # 列表：状态、已用 / 配额、到期日
tinybox user show alice --qr                             # 该用户的链接、订阅地址与二维码
tinybox user set alice --quota 200 --expire never        # 修改配额或到期日（never = 永不到期）
tinybox user disable alice | enable alice                # 手动停用 / 启用
tinybox user reset alice                                 # 清零已用流量（超额停用的会自动恢复）
tinybox user rotate alice                                # 重新生成凭据和订阅地址，旧链接失效
tinybox user del alice
```

菜单入口：`tb` → `16) 用户管理`。

| 参数 | 说明 |
| --- | --- |
| `--quota GB` | 流量配额（上传 + 下载），可用小数，`0` 表示不限 |
| `--expire` | `YYYY-MM-DD`（当天仍可用）、`30d`（从今天起 30 天）或 `never` |
| `--reset-day N` | 每月第 N 日（1-28）清零流量；因超额停用的用户会同时恢复。`0` 表示不重置 |

用户名为 1-32 位字母、数字、`_` 或 `-`，`default` 为保留名。

## 用户能用哪些节点

用户包含 Reality、Hysteria2、TUIC、AnyTLS、VLESS-WS 节点，与管理员共用端口。Shadowsocks-2022 只有一把密钥，不区分用户，因此只出现在管理员的订阅中。

## 停用规则

定时任务每 5 分钟执行一次：

1. 读取并汇总流量计数器；
2. 已过到期日的用户停用（原因：已到期）；
3. 已用流量达到配额的用户停用（原因：超出流量）；
4. 每月重置日清零流量，因超额停用的用户自动恢复；
5. 配额被调高、到期日被延长后，自动停用的用户会自动恢复；手动停用的不会。

停用即从 sing-box 入站中移除该用户并重启服务（连接会中断几秒）。超额或到期停用的用户，订阅地址仍然可以访问，客户端会继续显示已用流量和到期时间；手动停用或删除的用户订阅地址立即失效。

## 客户端显示用量

设置了配额或到期日的用户，其自动订阅地址（`http(s)://HOST:PORT/<token>/`）会返回 `Subscription-Userinfo` 头，支持该头的客户端（如 Clash Verge Rev、Shadowrocket、Stash）会在订阅信息中显示已用流量、总量和到期时间。此功能需要 busybox 订阅服务（无域名时的默认方式）。

## 流量统计的原理

- 每个用户从服务器出去时走自己的 `direct` 出站，出站带一个路由标记（`0x7b5a0000 + 用户编号`）。
- TinyBox 在独立的 nftables 表 `inet tinybox` 中把标记写入连接，并按用户统计双向字节数，同时按节点端口统计入站 / 出站字节数。
- 定时任务读取并清零内核计数器，累加到 `/etc/tinybox/stats.json`。没有常驻进程，也不使用数据库。
- 统计的是服务器与目标网站之间的流量，与客户端看到的流量基本一致（不含协议开销）。
- 经 WARP 分流的流量计入节点统计，不计入用户统计。

需要内核与环境允许使用 nftables。部分容器（例如 OpenVZ、受限 LXC）不允许，此时多用户仍可使用，只是没有流量统计与配额，`tinybox status` 会提示「不可用」。

```bash
tinybox traffic          # 按用户 / 节点查看用量
tinybox traffic reset    # 全部清零
tinybox traffic off      # 关闭统计（同时去掉路由标记）
tinybox traffic on
```
