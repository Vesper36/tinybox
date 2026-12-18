# shellcheck shell=bash
# TinyBox - messages. Chinese by default; English when TB_LANG=en or the locale is not Chinese.

declare -A MSG_ZH=() MSG_EN=()
TB_LANG=${TB_LANG:-}

_m() { MSG_ZH[$1]=$2; MSG_EN[$1]=$3; }

i18n_init() {
    if [[ -z $TB_LANG ]]; then
        local loc=${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}
        case $loc in
            zh*|'') TB_LANG=zh ;;
            C|C.*|POSIX) TB_LANG=zh ;;
            *) TB_LANG=en ;;
        esac
    fi
    [[ $TB_LANG == zh || $TB_LANG == en ]] || TB_LANG=en
}

# t KEY [ARGS...] -> printf-formatted message
t() {
    local k=$1 f; shift
    if [[ $TB_LANG == zh ]]; then f=${MSG_ZH[$k]:-${MSG_EN[$k]:-$k}}; else f=${MSG_EN[$k]:-$k}; fi
    # shellcheck disable=SC2059
    printf "$f" "$@"
}

# ---- general ----
_m need_root          "请使用 root 用户运行（sudo -i）"                    "Please run as root (sudo -i)"
_m press_enter        "按回车键继续..."                                     "Press Enter to continue..."
_m choose             "请选择"                                              "Choose"
_m back               "返回"                                                "Back"
_m invalid_choice     "无效选项"                                            "Invalid choice"
_m nothing_to_do      "没有需要处理的内容"                                  "Nothing to do"
_m continue_anyway    "仍然继续"                                            "Continue anyway"
_m not_installed      "尚未安装，请先执行 tinybox install"                  "Not installed yet. Run: tinybox install"
_m running            "运行中"                                              "running"
_m stopped            "已停止"                                              "stopped"
_m installed          "已安装"                                              "installed"
_m up_to_date         "已是最新版本"                                        "is up to date"
_m downloading        "正在下载"                                            "Downloading"
_m download_fail      "下载失败："                                          "Download failed:"
_m checksum_ok        "校验通过"                                            "Checksum verified"
_m checksum_bad       "SHA256 校验失败，已中止"                             "SHA256 checksum mismatch, aborted"
_m checksum_skip      "无法获取官方 SHA256，跳过校验（仅 HTTPS 保护）"      "Official SHA256 unavailable; checksum skipped (HTTPS only)"
_m file_not_found     "文件不存在：%s"                                      "File not found: %s"
_m host               "节点地址"                                            "Link host"
_m protocols          "协议"                                                "Protocols"
_m logs               "日志"                                                "Logs"
_m domain             "域名"                                                "Domain"
_m mem_limit          "内存限制"                                            "Memory limit"
_m no_init            "未检测到 systemd 或 OpenRC，无法创建服务"            "Neither systemd nor OpenRC found; cannot create services"
_m no_pkg_mgr         "未识别的包管理器，请手动安装 curl jq openssl tar"    "Unknown package manager; install curl jq openssl tar manually"
_m arch_unsupported   "不支持的 CPU 架构：%s"                               "Unsupported CPU architecture: %s"
_m deps_installing    "安装依赖..."                                         "Installing dependencies..."
_m detecting_net      "检测公网 IP 与 NAT..."                               "Detecting public IP and NAT..."
_m env_title          "系统环境"                                            "Environment"

# ---- install ----
_m install_title      "安装"                                                "Install"
_m ask_name           "节点名称前缀"                                        "Node name prefix"
_m ask_protocols      "启用协议（逗号分隔）"                                "Protocols to enable (comma separated)"
_m needs_domain       "需要域名"                                            "needs a domain"
_m ask_optimize       "应用系统网络优化（BBR、缓冲区、swap 等，可随时还原）" "Apply network optimization (BBR, buffers, swap; revertible)"
_m nat_detected       "检测到 NAT 环境：公网 IP 不在本机网卡上"             "NAT detected: the public IP is not on a local interface"
_m ask_nat_range      "输入商家分配的外部端口范围（如 20000-20020，留空跳过）" "Mapped external port range from your provider (e.g. 20000-20020, empty to skip)"
_m nat_no_range       "未设置端口范围，将使用随机端口，可能无法从外部访问"  "No port range set; random ports may be unreachable from outside"
_m no_proto           "未选择任何可用协议"                                  "No usable protocol selected"
_m install_done       "安装完成"                                            "Installation complete"
_m panel_hint         "管理面板：输入 tinybox 或 tb"                        "Management panel: run tinybox or tb"
_m sni_probe          "探测可用的 Reality 目标站点..."                      "Probing a suitable Reality target..."
_m sb_ver_fail        "无法获取 sing-box 最新版本（GitHub 不可达？）"       "Cannot resolve the latest sing-box version (GitHub unreachable?)"
_m sb_rollback        "新版本配置校验失败，已回滚到旧版本"                  "Config check failed on the new version; rolled back"
_m config_invalid     "sing-box 配置校验失败，未应用更改"                   "sing-box config check failed; change not applied"
_m svc_running        "服务运行正常"                                        "Service is running"
_m svc_failed         "服务启动失败，查看：tinybox logs"                    "Service failed to start; see: tinybox logs"

# ---- protocols ----
_m unknown_proto      "未知协议：%s（可选 reality hy2 tuic ss ws）"         "Unknown protocol: %s (reality hy2 tuic ss ws)"
_m proto_not_enabled  "协议未启用：%s"                                      "Protocol not enabled: %s"
_m last_proto         "至少需要保留一个协议"                                "At least one protocol must remain"
_m port_busy          "端口 %s 已被占用"                                    "Port %s is already in use"
_m no_free_port       "找不到可用端口"                                      "No free port found"
_m ws_needs_domain    "VLESS-WS-TLS 需要先在「域名与 HTTPS」中配置域名和证书" "VLESS-WS-TLS needs a domain with a certificate (Domain & HTTPS) first"
_m keys_regenerated   "已重新生成全部密钥，旧链接将失效"                    "All keys regenerated; old links no longer work"
_m all_enabled        "所有协议都已启用"                                    "All protocols are enabled"
_m ask_port_auto      "端口（留空自动选择）"                                "Port (empty = automatic)"
_m ask_new_port       "新端口"                                              "New port"
_m confirm_remove_proto "确认移除 %s"                                       "Remove %s"
_m confirm_regen      "重新生成所有密钥？现有客户端需重新导入订阅"          "Regenerate all keys? Clients must re-import the subscription"
_m rn_one             "重命名单个节点"                                      "Rename one node"
_m rn_prefix          "修改全部节点前缀"                                    "Change prefix for all nodes"
_m ask_prefix         "新前缀"                                              "New prefix"
_m renamed            "已重命名，订阅已更新"                                "Renamed; subscription updated"

# ---- subscription ----
_m nodes_title        "节点"                                                "Nodes"
_m sub_title          "订阅链接"                                            "Subscription"
_m sub_universal      "通用 Base64"                                         "Universal base64"
_m sub_plain          "明文链接"                                            "Plain links"
_m sub_http_note      "订阅目前走 HTTP 明文；配置域名后自动切换为 HTTPS"   "Subscription is served over plain HTTP; set a domain to switch to HTTPS"
_m sub_server_fail    "订阅服务启动失败"                                    "Subscription server failed to start"
_m token_rotated      "订阅路径已更换，旧订阅地址失效"                      "Subscription path rotated; the old URL no longer works"
_m no_qrencode        "未安装 qrencode，无法显示二维码"                     "qrencode not installed; QR codes unavailable"
_m ask_qr             "显示二维码"                                          "Show QR codes"
_m rotate_token       "更换订阅 Token"                                      "Rotate subscription token"
_m regen_keys         "重新生成密钥"                                        "Regenerate keys"

# ---- domain ----
_m domain_title       "域名与 HTTPS"                                        "Domain & HTTPS"
_m cert_method        "证书方式"                                            "Cert method"
_m cert_status        "证书状态"                                            "Certificate"
_m cert_expiry        "到期时间"                                            "Expires"
_m dm_set             "设置域名并申请证书"                                  "Set domain and obtain certificate"
_m dm_check           "检查 DNS 解析"                                       "Check DNS"
_m dm_redirect        "开关 HTTP->HTTPS 跳转"                               "Toggle HTTP->HTTPS redirect"
_m dm_ws              "启用 VLESS-WS-TLS（CDN）"                            "Enable VLESS-WS-TLS (CDN)"
_m dm_cdn_addr        "设置 CDN 优选地址"                                   "Set CDN preferred address"
_m dm_renew           "立即续期证书"                                        "Renew certificate now"
_m dm_remove          "移除域名"                                            "Remove domain"
_m cm_http            "acme.sh HTTP-01（需 80 端口，推荐）"                 "acme.sh HTTP-01 (needs port 80, recommended)"
_m cm_cf              "acme.sh Cloudflare DNS API（无需 80 端口，适合 NAT）" "acme.sh Cloudflare DNS API (no port 80, NAT friendly)"
_m cm_caddy           "Caddy 自动 HTTPS"                                    "Caddy automatic HTTPS"
_m ask_domain         "域名"                                                "Domain"
_m ask_email          "证书邮箱（可留空）"                                  "Email for the CA (optional)"
_m ask_cdn_addr       "CDN 优选 IP 或域名"                                  "CDN preferred IP or hostname"
_m bad_domain         "域名格式无效：%s"                                    "Invalid domain: %s"
_m dns_ok             "DNS 已指向本机"                                      "DNS points to this server"
_m dns_mismatch       "%s 未解析到本机 IP %s（若开启了 CDN 代理，请改用 Cloudflare DNS API 方式）" "%s does not resolve to %s (behind a CDN proxy? use the Cloudflare DNS API method)"
_m cf_token_needed    "需要 Cloudflare API Token（--cf-token）"             "A Cloudflare API token is required (--cf-token)"
_m port80_busy        "80 端口被其他程序占用，请改用 Cloudflare DNS API 方式" "Port 80 is used by another program; use the Cloudflare DNS API method"
_m cert_issuing       "正在为 %s 申请证书..."                               "Requesting a certificate for %s..."
_m cert_fail          "证书申请失败"                                        "Certificate request failed"
_m domain_done        "域名 %s 已启用，订阅已切换为 HTTPS"                  "Domain %s enabled; subscription now served over HTTPS"
_m real_cert_note     "Hysteria2 / TUIC 已改用正式证书（不再需要 insecure）" "Hysteria2 / TUIC now use the real certificate (no insecure)"
_m domain_removed     "域名已移除，已恢复自签证书"                          "Domain removed; back to the self-signed certificate"
_m confirm_remove_domain "确认移除域名与证书"                               "Remove the domain and certificate"

# ---- dns & routing ----
_m dns_title          "DNS 与路由设置"                                      "DNS & routing"
_m server_dns         "服务端 DNS"                                          "Server DNS"
_m ip_strategy        "IP 优先级"                                           "IP strategy"
_m block_bt           "屏蔽 BT"                                             "Block BitTorrent"
_m block_private      "屏蔽内网 IP"                                         "Block private IPs"
_m low_mem            "低内存模式"                                          "Low-memory mode"
_m set_dns            "设置服务端 DNS（可填解锁 DNS）"                      "Set server DNS (e.g. an unlock DNS)"
_m set_strategy       "设置 IP 优先级"                                      "Set IP strategy"
_m toggle_bt          "开关 BT 屏蔽"                                        "Toggle BitTorrent blocking"
_m toggle_private     "开关内网 IP 屏蔽"                                    "Toggle private IP blocking"
_m toggle_logs        "开关日志"                                            "Toggle logging"
_m set_low_mem        "低内存模式"                                          "Low-memory mode"
_m dns_examples       "示例：local | 1.1.1.1 | 8.8.8.8 | https://1.1.1.1/dns-query | tls://8.8.8.8" "Examples: local | 1.1.1.1 | 8.8.8.8 | https://1.1.1.1/dns-query | tls://8.8.8.8"

# ---- optimize ----
_m opt_title          "系统优化"                                            "System optimization"
_m opt_apply          "应用优化"                                            "Apply optimization"
_m opt_revert         "还原优化"                                            "Revert optimization"
_m opt_revert_title   "还原系统优化"                                        "Reverting optimization"
_m opt_container      "检测到容器环境，将跳过不允许的项目"                  "Container detected; restricted items will be skipped"
_m opt_no_bbr         "内核不支持 BBR，跳过拥塞控制设置"                    "Kernel lacks BBR; congestion control left unchanged"
_m opt_bbr_on         "BBR + fq 已启用"                                     "BBR + fq enabled"
_m opt_sysctl_done    "sysctl 已应用 %s 项（%s 项不被允许）"                "sysctl: %s applied (%s not permitted)"
_m opt_sysctl_skip    "当前环境不允许修改 sysctl，已跳过"                   "sysctl changes are not permitted here; skipped"
_m opt_swap_container "容器内无法创建 swap，跳过"                           "Cannot create swap inside a container; skipped"
_m opt_swap_exists    "已存在 swap，跳过"                                   "Swap already present; skipped"
_m opt_swap_create    "内存小于 1G，创建 %sM swap 文件"                     "RAM below 1G; creating a %sM swap file"

# ---- ssh ----
_m ssh_title          "SSH 加固（可选）"                                    "SSH hardening (optional)"
_m ssh_menu_warn      "修改 SSH 前请保持当前会话不断开，并新开窗口测试登录"  "Keep this session open and test a new login before closing it"
_m ssh_m_port         "修改 SSH 端口"                                       "Change SSH port"
_m ssh_m_keyonly      "仅允许密钥登录"                                      "Key-only authentication"
_m ssh_m_revert       "还原 SSH 配置"                                       "Restore SSH configuration"
_m ssh_new_port       "新的 SSH 端口"                                       "New SSH port"
_m ssh_port_warn      "SSH 将改为端口 %s，云厂商安全组也需放行"             "SSH will move to port %s; open it in your provider's security group too"
_m ssh_confirm_port   "确认将 SSH 端口改为 %s"                              "Change the SSH port to %s"
_m ssh_port_done      "SSH 端口已改为 %s，请新开窗口测试"                   "SSH now listens on %s; test it in a new window"
_m ssh_no_keys        "未找到 authorized_keys，拒绝关闭密码登录"            "No authorized_keys found; refusing to disable passwords"
_m ssh_keyonly_warn   "将禁用密码登录，仅允许密钥"                          "Password login will be disabled; keys only"
_m ssh_confirm_keyonly "确认仅允许密钥登录"                                 "Enable key-only authentication"
_m ssh_keyonly_done   "已启用仅密钥登录"                                    "Key-only authentication enabled"
_m ssh_invalid        "sshd 配置校验失败，已恢复备份"                       "sshd config test failed; backup restored"
_m ssh_reverted       "SSH 配置已还原"                                      "SSH configuration restored"
_m ask_ssh_revert     "同时还原 SSH 配置"                                   "Also restore the SSH configuration"

# ---- status / maintenance ----
_m status_title       "运行状态"                                            "Status"
_m svc_core           "代理服务"                                            "Proxy"
_m svc_sub            "订阅服务"                                            "Subscription"
_m view_logs          "查看日志"                                            "View logs"
_m restart_svc        "重启服务"                                            "Restart services"
_m logs_off           "为保护隐私，sing-box 日志默认关闭（tinybox log on 开启）" "sing-box logging is off for privacy (enable: tinybox log on)"
_m speed_title        "网络测速"                                            "Speed test"
_m speed_down         "下载测试（约 20 秒）..."                             "Download test (about 20s)..."
_m speed_up           "上传测试..."                                         "Upload test..."
_m backup             "备份"                                                "Backup"
_m restore            "恢复"                                                "Restore"
_m backup_done        "备份已保存：%s"                                      "Backup saved: %s"
_m bad_backup         "不是有效的 TinyBox 备份"                             "Not a valid TinyBox backup"
_m confirm_restore    "恢复将覆盖当前配置"                                  "Restoring overwrites the current configuration"
_m restore_done       "恢复完成"                                            "Restore complete"
_m ask_backup_file    "备份文件路径"                                        "Backup file path"
_m repo_unset         "此副本未配置发布仓库，无法在线更新"                  "This copy has no release repository configured"
_m script_updated     "脚本已更新到 %s"                                     "Scripts updated to %s"
_m uninstall_warn     "将删除 TinyBox、sing-box、证书和配置，并还原系统优化" "This removes TinyBox, sing-box, certificates and config, and reverts optimizations"
_m confirm_uninstall  "确认卸载"                                            "Uninstall"
_m uninstall_done     "已卸载，系统已还原"                                  "Uninstalled and system restored"

# ---- panel ----
_m m_install          "安装 / 重装"                                         "Install / reinstall"
_m m_nodes            "查看节点与订阅"                                      "Show nodes & subscription"
_m m_add              "添加协议"                                            "Add protocol"
_m m_remove           "移除协议"                                            "Remove protocol"
_m m_port             "修改端口"                                            "Change port"
_m m_rename           "重命名节点"                                          "Rename nodes"
_m m_domain           "域名与 HTTPS"                                        "Domain & HTTPS"
_m m_dns              "DNS 与路由设置"                                      "DNS & routing"
_m m_optimize         "系统优化 / SSH 加固"                                 "Optimization / SSH hardening"
_m m_status           "状态 / 日志 / 测速"                                  "Status / logs / speed test"
_m m_rotate           "更换订阅 Token / 重新生成密钥"                       "Rotate token / regenerate keys"
_m m_update_script    "更新脚本"                                            "Update TinyBox"
_m m_update_core      "更新 sing-box"                                       "Update sing-box"
_m m_backup           "备份 / 恢复"                                         "Backup / restore"
_m m_uninstall        "卸载"                                                "Uninstall"
_m panel_needs_tty    "交互面板需要终端；脚本中请使用上面的子命令"          "The panel needs a terminal; use the subcommands above in scripts"
_m m_exit             "退出"                                                "Exit"
