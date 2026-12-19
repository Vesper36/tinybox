# 快速上手

## 准备

- 一台 Linux VPS，root 权限（`sudo -i`）。
- 云厂商安全组放行：TCP 443、UDP 443，以及安装后显示的订阅端口。TinyBox 会自动在 ufw / firewalld / iptables 中放行，但无法修改云厂商控制台里的安全组。
- Alpine 需先执行 `apk add bash curl`。

## 安装

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Vesper36/tinybox/main/install.sh)
```

运行后先选择安装模式（15 秒内不输入即为快速模式）：`1` 快速模式全自动；`2` 自定义模式打开 6 步向导（协议、节点、功能模块、订阅、域名、确认），说明与界面示意见 README 的「安装模式」。也可以直接加 `--quick` / `--custom`，或用参数完成脚本安装。

快速模式的安装过程：

1. 安装依赖（curl、jq、openssl、qrencode、busybox、nftables 等，缺失的会跳过）。
2. 检测环境：系统、架构、虚拟化、内存、公网 IPv4/IPv6、是否 NAT、BBR。检测到 NAT 时询问商家分配的端口范围，这是快速模式唯一可能的提问。
3. 节点名称前缀使用主机名，应用可还原的系统优化。
4. 下载 sing-box 并校验 SHA256。
5. 生成密钥与证书，选择端口，写入配置并启动 `tinybox` 服务。
6. 启动订阅服务 `tinybox-sub` 与每 5 分钟运行的 `tinybox-tick` 定时任务，输出分享链接与订阅地址。

## 第一次连接

```bash
tinybox sub          # 查看链接与订阅地址
tinybox sub --qr     # 同时显示二维码（手机扫码导入）
```

推荐导入「自动识别客户端」地址（`…/<token>/`，结尾带 `/`）：Clash 系客户端会得到 mihomo 配置（已包含国内直连、广告拦截和自动测速分组），sing-box 客户端得到 JSON，其他客户端得到 Base64。

## 日常命令

```bash
tb                   # 打开面板
tinybox status       # 运行状态与端口监听情况
tinybox restart      # 重启服务
tinybox update-core  # 更新 sing-box
tinybox update       # 更新 TinyBox（自动快照，失败回滚）
tinybox user add alice --quota 100   # 添加用户，见 users.md
```

## 修改设置

```bash
tb config                      # 设置向导：协议 / 节点 / 模块 / 订阅 / 域名（与安装时相同的界面）
tinybox set --sub-mode both --sub-name HK-Home   # 用参数修改；先快照，失败自动回滚
```

## 重装

再次运行安装命令或 `tinybox install` 会保留已有的 UUID、密钥和端口，客户端无需重新导入；如需全部更换，使用 `tinybox install --regen` 或 `tinybox regen-keys`。
