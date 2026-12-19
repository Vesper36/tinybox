#!/usr/bin/env bash
# TinyBox - one-click sing-box installer and management panel.
# https://github.com/Vesper36/tinybox
# SPDX-License-Identifier: MIT

set -euo pipefail

TB_VERSION=1.2.1
TB_SCHEMA_VERSION=3
REPO_OWNER="Vesper36"
REPO_NAME=tinybox

TB_DIR=${TB_DIR:-/etc/tinybox}
TB_CONF=$TB_DIR/tinybox.conf
TB_BIN=$TB_DIR/bin
TB_SB=$TB_BIN/sing-box
TB_SB_CONF=$TB_DIR/config.json
TB_CERT_DIR=$TB_DIR/cert
TB_SUB_DIR=$TB_DIR/sub
TB_BACKUP_DIR=$TB_DIR/backup
TB_LOG=${TB_LOG:-/var/log/tinybox.log}
TB_CMD=/usr/local/bin/tinybox
TB_YES=${TB_YES:-0}

TB_HOME=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
export PATH="$TB_BIN:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
# files TinyBox creates are private unless made public on purpose (subscription files, service files)
umask 077

for _f in utils i18n env firewall optimize singbox protocols subscription argo users traffic watch unlock merge domain settings tui wizard maintain panel; do
    # shellcheck disable=SC1090
    . "$TB_HOME/lib/$_f.sh"
done
unset _f


usage() {
    cat <<EOF
TinyBox $TB_VERSION - sing-box installer & panel

Usage: tinybox [command] [options]      (no command opens the interactive panel; alias: tb)

Install
  install                     quick mode: detects everything and installs (asks quick / custom in a terminal)
  install --custom            custom mode: wizard (protocols, nodes, modules, subscription, domain)
  install [OPTIONS]           scripted install; every wizard choice is an option (see "Options" below)
  config [protocols|nodes|modules|sub|domain|all]
                              change any setting with the wizard screens (snapshot + rollback)
  set OPTIONS                 change settings from the command line (snapshot + rollback)
Nodes & subscription
  sub | nodes [--qr]          show share links and subscription URLs (…/<token>/ picks the format by client)
  add PROTO [PORT]            enable a protocol (reality hy2 tuic ss anytls ws vmess argo)
  remove PROTO                disable a protocol
  port PROTO PORT|random      change the port of a protocol
  rename PROTO NAME           rename one node;  rename --prefix NAME  renames all
  rotate-token                new random subscription path
  regen-keys                  regenerate UUID, keys and passwords (old links stop working)
  host HOST|auto              override the address used in links (e.g. a DDNS name)
  sub-allow CIDR,..|off       only these client networks may fetch the subscription (busybox)
  merge add URL [--prefix P] | remove N | list | refresh
                              add other servers' nodes to this server's subscription
Users
  user list | add NAME [--quota GB] [--expire YYYY-MM-DD|30d] [--reset-day N]
  user show NAME [--qr] | set NAME [...] | enable|disable|reset|rotate|del NAME
Traffic & monitoring
  traffic [show|reset|on|off] per-user / per-node usage (nftables counters)
  health                      check services and ports now (restarts what is down)
  notify tg TOKEN CHAT_ID | test | off | events LIST | report-hour H|off | report
Routing & tools
  sni [test|auto|set DOMAIN]  measure Reality targets from this server and pick the fastest
  unlock [--warp]             check ChatGPT / Claude / Gemini / Netflix / Disney+ / YouTube / TikTok
  warp on [SERVICES] | off | services LIST | domains LIST | status
  hop START-END | off         Hysteria2 port hopping
  snapshot list | create [LABEL] | restore N
Domain / HTTPS
  domain set DOMAIN [--method http|cloudflare|caddy] [--cf-token T] [--email E] [--redirect]
  domain show | domain remove | domain redirect on|off | domain cdn-addr ADDR
Settings
  dns SERVER                  server-side DNS: local, 1.1.1.1, https://dns.google/dns-query, tls://8.8.8.8
  block-bt on|off | block-private on|off | log on|off | low-mem auto|on|off
System
  status | logs [-f] | speedtest | env
  start | stop | restart
  optimize [--revert|--status] | ssh
  update [--force]            update to the latest release (files verified against the release commit,
                              snapshot first, automatic rollback); TB_REF=BRANCH|TAG picks another ref
  update-core                 update sing-box (rolls back if the config check fails)
  backup [FILE] | restore FILE
  uninstall [--yes] [--purge]
  version | help

Options (install and set)
  Protocols   --protocols reality,hy2,tuic,anytls,ss,ws,vmess,argo
              --port PROTO=PORT|random|auto   --node-name PROTO=NAME   --name PREFIX
              --sni DOMAIN|auto   --hy2-obfs on|off   --hop START-END|off   --ss-method METHOD
              --ws-path /PATH   --ws-cdn ADDR|off
              --vmess-tls on|off   --vmess-path /PATH   --vmess-host HOST|off   --vmess-cdn ADDR|off
              --argo temp|fixed   --argo-token TOKEN   --argo-domain HOST   --argo-cdn ADDR|off
  Modules     --optimize [on|off] | --no-optimize   --users NAME,NAME   --traffic on|off
              --watchdog on|off   --tg-token TOKEN --tg-chat ID | --tg off   --warp SERVICES|on|off
              --unlock-dns SERVER|off --unlock-services LIST   --block-bt on|off   --block-private on|off
              --low-mem auto|on|off   --log [on|off]   --sub-allow CIDR,..|off
  Subscription --sub-mode aggregated|separate|both   --sub-name NAME   --sub-port PORT|random
              --merge [PREFIX=]URL (repeatable)
  Domain      --domain DOMAIN|off --cert-method http|cloudflare|caddy [--cf-token T] [--email E]
              [--redirect [on|off]] --reverse-proxy on|off --proxy-port PORT
  Other       --dns SERVER   --host HOST|auto   --nat-range START-END|off   --regen   --quick | --custom

Global options: --yes (non-interactive), --lang zh|en
EOF
}

# global flags that may appear anywhere
args=()
while [[ $# -gt 0 ]]; do
    case $1 in
        --yes|-y) TB_YES=1; args+=("$1") ;;
        --lang) TB_LANG=$2; shift ;;
        --lang=*) TB_LANG=${1#*=} ;;
        *) args+=("$1") ;;
    esac
    shift
done
set -- ${args[@]+"${args[@]}"}

i18n_init
mkdir -p "$(dirname "$TB_LOG")" 2>/dev/null || true
# logs written by 1.2.0 and earlier were world-readable
if [[ -f $TB_LOG && ${EUID:-$(id -u)} -eq 0 ]]; then chmod 600 "$TB_LOG" 2>/dev/null || true; fi
cfg_load
detect_all

needs_install() { [[ -f $TB_CONF && -n ${PROTOCOLS:-} ]] || die "$(t not_installed)"; }
onoff() { case ${1:-} in on|1|yes) echo 1 ;; off|0|no) echo 0 ;; *) die "expected on|off" ;; esac; }

main() {
    local cmd=${1:-panel}
    [[ $# -gt 0 ]] && shift
    case $cmd in
        version|-v|--version) echo "$TB_VERSION"; return ;;
        help|-h|--help) usage; return ;;
    esac
    require_root
    # one change at a time: everything except the panel and read-only commands takes the lock
    case $cmd in
        panel|menu|status|sub|nodes|links|logs|env|speedtest|speed|unlock|_acme-pre|_acme-post) ;;
        _tick) tb_lock nowait || return 0 ;;
        *) tb_lock ;;
    esac
    case $cmd in
        panel|menu) panel ;;
        install) cmd_install "$@" ;;
        set) needs_install; cmd_set "$@" ;;
        config|wizard) cmd_config "${1:-menu}" ;;
        sub|nodes|links) needs_install; show_nodes "${1:-}" ;;
        add) needs_install; [[ $# -ge 1 ]] || die "usage: tinybox add PROTO [PORT]"
             if [[ $(proto_alias "$1") == ws && ${CERT_READY:-0} != 1 ]]; then die "$(t ws_needs_domain)"; fi
             proto_add "$1" "${2:-}"; rp_port_check; apply_all; show_nodes ;;
        remove|del) needs_install; [[ $# -ge 1 ]] || die "usage: tinybox remove PROTO"; proto_remove "$1"; apply_all ;;
        port) needs_install; [[ $# -ge 2 ]] || die "usage: tinybox port PROTO PORT"; proto_set_port "$1" "$2"; apply_all; show_nodes ;;
        rename)
            needs_install
            if [[ ${1:-} == --prefix ]]; then
                [[ -n ${2:-} ]] || die "usage: tinybox rename --prefix NAME"
                cfg_set NODE_PREFIX "$(sanitize_name "$2")"
                for p in $ALL_PROTOCOLS; do cfg_unset "$(proto_var "$p")_NAME"; done
            else
                [[ $# -ge 2 ]] || die "usage: tinybox rename PROTO NAME"
                proto_rename "$1" "$2"
            fi
            sub_generate; show_nodes ;;
        rotate-token) needs_install; rotate_token; show_nodes ;;
        regen-keys) needs_install; confirm "$(t confirm_regen)" n || return 0; regen_keys; apply_all; show_nodes ;;
        host) needs_install
              if [[ ${1:-auto} == auto ]]; then cfg_unset PUBLIC_HOST; else cfg_set PUBLIC_HOST "$(link_host_norm "$1")"; fi
              sub_generate; show_nodes ;;
        domain) needs_install; cmd_domain "$@" ;;
        dns) needs_install; [[ -n ${1:-} ]] || die "usage: tinybox dns SERVER"; cfg_set SERVER_DNS "$1"; config_build; core_restart ;;
        block-bt) needs_install; cfg_set BLOCK_BT "$(onoff "${1:-}")"; config_build; core_restart ;;
        block-private) needs_install; cfg_set BLOCK_PRIVATE "$(onoff "${1:-}")"; config_build; core_restart ;;
        log) needs_install; cmd_log_toggle "${1:-}" ;;
        low-mem) needs_install
                 case ${1:-} in auto|on|off) cfg_set LOW_MEM "$1" ;; *) die "usage: tinybox low-mem auto|on|off" ;; esac
                 sb_write_service; core_restart ;;
        status) cmd_status ;;
        logs) cmd_logs "${1:-}" ;;
        speedtest|speed) cmd_speedtest ;;
        env) detect_network; env_report ;;
        start) needs_install; cfg_unset CORE_STOPPED; svc_start "$SVC_CORE"; svc_start "$SVC_SUB" || true; ok "$(t svc_running)" ;;
        stop) [[ -f $TB_CONF ]] && cfg_set CORE_STOPPED 1; svc_stop "$SVC_CORE"; svc_stop "$SVC_SUB"; ok "$(t stopped)" ;;
        restart) needs_install; core_restart; svc_restart "$SVC_SUB" || true ;;
        optimize)
            case ${1:-} in
                --revert) opt_revert ;;
                --status) opt_status ;;
                *) opt_apply ;;
            esac ;;
        ssh) ssh_menu ;;
        update) cmd_self_update "${1:-}" ;;
        update-core|update-singbox) needs_install; sb_update ;;
        backup) needs_install; cmd_backup "${1:-}" ;;
        restore) cmd_restore "${1:-}" ;;
        uninstall) cmd_uninstall "$@" ;;
        user|users) needs_install; cmd_user "$@" ;;
        traffic) needs_install; cmd_traffic "$@" ;;
        health) needs_install; cmd_health ;;
        notify) needs_install; cmd_notify "$@" ;;
        sni) needs_install; cmd_sni "$@" ;;
        unlock) cmd_unlock "${1:-}" ;;
        warp) needs_install; cmd_warp "$@" ;;
        hop) needs_install; [[ -n ${1:-} ]] || die "usage: tinybox hop START-END|off"; hop_set "$1" ;;
        merge) needs_install; cmd_merge "$@" ;;
        sub-allow) needs_install; cmd_sub_allow "${1:-}" ;;
        snapshot|snapshots) needs_install; cmd_snapshot "$@" ;;
        # internal hooks
        _regen) needs_install; migrate; rebuild_all; tick_install ;;
        _tick) cmd_tick ;;
        _cert-reload) cert_reload ;;
        _acme-pre) if [[ ${SUB_BACKEND:-} == caddy ]] && port_in_use 80 tcp; then svc_stop "$SVC_SUB"; fi ;;
        _acme-post) svc_exists "$SVC_SUB" && { svc_start "$SVC_SUB" || true; } ;;
        *) usage; die "unknown command: $cmd" ;;
    esac
}

cmd_domain() {
    local sub=${1:-show} d='' method=http
    [[ $# -gt 0 ]] && shift
    case $sub in
        set)
            d=${1:-}; [[ -n $d ]] || die "usage: tinybox domain set DOMAIN [--method http|cloudflare|caddy]"
            shift
            while [[ $# -gt 0 ]]; do
                case $1 in
                    --method) method=$2; shift ;;
                    --cf-token) cfg_set CF_TOKEN "$2"; shift ;;
                    --cf-account) cfg_set CF_ACCOUNT_ID "$2"; shift ;;
                    --email) cfg_set ACME_EMAIL "$2"; shift ;;
                    --redirect) cfg_set DOMAIN_REDIRECT 1 ;;
                    --yes|-y) ;;
                    *) die "unknown option: $1" ;;
                esac
                shift
            done
            domain_setup "$d" "$method" && show_nodes ;;
        show) domain_show ;;
        remove) domain_remove ;;
        redirect)
            [[ -n ${DOMAIN:-} ]] || die "$(t ws_needs_domain)"
            cfg_set DOMAIN_REDIRECT "$(onoff "${1:-}")"
            if [[ $DOMAIN_REDIRECT == 1 ]]; then fw_open 80 tcp; else fw_close 80 tcp; fi
            sub_server_setup ;;
        cdn-addr) [[ -n ${1:-} ]] || die "usage: tinybox domain cdn-addr ADDR"; cfg_set WS_CDN_ADDR "$(host_bare "$1")"; sub_generate; show_nodes ;;
        menu) domain_menu ;;
        *) die "usage: tinybox domain set|show|remove|redirect|cdn-addr" ;;
    esac
}

main "$@"
