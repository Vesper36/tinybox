# shellcheck shell=bash
# TinyBox - install flow, status, logs, speed test, backup/restore, self-update, uninstall.

deps_install() {
    info "$(t deps_installing)"
    case $PKG_MGR in
        apt)    pkg_try curl ca-certificates jq openssl tar iproute2 procps qrencode busybox ;;
        dnf|yum)
            pkg_try curl ca-certificates jq openssl tar iproute procps-ng
            pkg_try qrencode busybox ;;
        apk)    pkg_try bash curl ca-certificates jq openssl tar iproute2 procps coreutils libqrencode-tools busybox-extras ;;
        pacman) pkg_try curl ca-certificates jq openssl tar iproute2 procps-ng qrencode busybox ;;
        zypper) pkg_try curl ca-certificates jq openssl tar iproute2 procps qrencode busybox ;;
        *) warn "$(t no_pkg_mgr)" ;;
    esac
    have curl || die "curl is required"
    have openssl || die "openssl is required"
    have jq || jq_static_install
}

jq_static_install() {
    local a
    case $ARCH in amd64) a=amd64 ;; arm64) a=arm64 ;; armv7|armv6) a=armhf ;; s390x) a=s390x ;; 386) a=i386 ;; *) die "jq is required" ;; esac
    mkdir -p "$TB_BIN"
    fetch "https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-${a}" "$TB_BIN/jq" || die "jq download failed"
    chmod 755 "$TB_BIN/jq"
    "$TB_BIN/jq" --version >/dev/null || die "jq is required"
}

# copy the running code into $TB_DIR/script and expose the commands
self_install() {
    local dst=$TB_DIR/script
    mkdir -p "$TB_DIR" "$TB_BIN" "$TB_BACKUP_DIR"
    chmod 700 "$TB_DIR"
    if [[ $(readlink -f "$TB_HOME") != $(readlink -f "$dst" 2>/dev/null || echo /nonexistent) ]]; then
        rm -rf "$dst.new"; mkdir -p "$dst.new"
        cp -a "$TB_HOME/tinybox.sh" "$TB_HOME/lib" "$TB_HOME/templates" "$dst.new/"
        [[ -f $TB_HOME/LICENSE ]] && cp -a "$TB_HOME/LICENSE" "$dst.new/"
        rm -rf "$dst"; mv "$dst.new" "$dst"
        chmod 755 "$dst/tinybox.sh"
    fi
    ln -sf "$dst/tinybox.sh" /usr/local/bin/tinybox
    if [[ ! -e /usr/local/bin/tb || $(readlink -f /usr/local/bin/tb) == "$dst/tinybox.sh" ]]; then
        ln -sf "$dst/tinybox.sh" /usr/local/bin/tb
    else
        warn "/usr/local/bin/tb exists and is not TinyBox; alias skipped"
    fi
    TB_HOME=$dst
}

# interactive protocol picker -> echoes comma list
choose_protocols() {
    local def=${PROTOCOLS:-reality,hy2} ans
    printf '  reality = %s\n  hy2     = %s\n  tuic    = %s\n  ss      = %s\n  ws      = %s\n' \
        "$(proto_label reality) (TCP)" "$(proto_label hy2) (UDP)" "$(proto_label tuic) (UDP)" \
        "$(proto_label ss) (TCP/UDP)" "$(proto_label ws) - $(t needs_domain)" >&2
    ans=$(ask "$(t ask_protocols)" "$def")
    printf '%s' "${ans// /}"
}

cmd_install() {
    local protos='' name='' dns='' sni='' nat='' lowmem='' optimize=ask p list=() ports=() kv regen_pending=0
    while [[ $# -gt 0 ]]; do
        case $1 in
            --protocols|-p) protos=$2; shift ;;
            --name|-n) name=$2; shift ;;
            --dns) dns=$2; shift ;;
            --sni) sni=$2; shift ;;
            --nat-range) nat=$2; shift ;;
            --host) cfg_set PUBLIC_HOST "$2"; shift ;;
            --port) ports+=("$2"); shift ;;   # proto=port
            --low-mem) lowmem=$2; shift ;;
            --optimize) optimize=yes ;;
            --no-optimize) optimize=no ;;
            --block-bt) cfg_set BLOCK_BT "${2:-1}"; shift ;;
            --block-private) cfg_set BLOCK_PRIVATE "${2:-1}"; shift ;;
            --log) cfg_set LOG_ENABLED 1 ;;
            --yes|-y) TB_YES=1 ;;
            --regen) regen_pending=1 ;;
            *) die "unknown option: $1" ;;
        esac
        shift
    done
    require_root
    [[ -n $ARCH ]] || die "$(t arch_unsupported "$ARCH_RAW")"
    [[ $INIT_SYS != none ]] || die "$(t no_init)"
    title "TinyBox $TB_VERSION - $(t install_title)"
    deps_install
    self_install
    info "$(t detecting_net)"
    detect_network
    cfg_set PUBLIC_V4 "$PUBLIC_V4"; cfg_set PUBLIC_V6 "$PUBLIC_V6"; cfg_set IS_NAT "$IS_NAT"
    env_report

    # NAT handling
    if [[ -n $nat ]]; then
        [[ $nat =~ ^[0-9]+-[0-9]+$ ]] || die "--nat-range expects START-END"
        cfg_set NAT_RANGE "$nat"
    elif [[ $IS_NAT == 1 && -z ${NAT_RANGE:-} ]]; then
        warn "$(t nat_detected)"
        nat=$(ask "$(t ask_nat_range)" "")
        if [[ $nat =~ ^[0-9]+-[0-9]+$ ]]; then cfg_set NAT_RANGE "$nat"; else warn "$(t nat_no_range)"; fi
    fi

    # naming & settings
    [[ -n $name ]] || name=${NODE_PREFIX:-$(ask "$(t ask_name)" "$(node_prefix)")}
    cfg_set NODE_PREFIX "$(sanitize_name "$name")"
    [[ -n $dns ]] && cfg_set SERVER_DNS "$dns"
    [[ -n ${SERVER_DNS:-} ]] || cfg_set SERVER_DNS local
    [[ -n $lowmem ]] && cfg_set LOW_MEM "$lowmem"
    [[ -n ${LOW_MEM:-} ]] || cfg_set LOW_MEM auto
    [[ -n $sni ]] && cfg_set REALITY_SNI "$sni"
    [[ -n ${BLOCK_BT:-} ]] || cfg_set BLOCK_BT 1
    [[ -n ${BLOCK_PRIVATE:-} ]] || cfg_set BLOCK_PRIVATE 1
    [[ -n ${LOG_ENABLED:-} ]] || cfg_set LOG_ENABLED 0

    # optimization
    if [[ $optimize == ask ]]; then
        confirm "$(t ask_optimize)" y && optimize=yes || optimize=no
    fi
    [[ $optimize == yes ]] && opt_apply

    title "sing-box"
    sb_install
    [[ $regen_pending == 1 ]] && regen_keys
    ensure_secrets

    [[ -n $protos ]] || protos=$(choose_protocols)
    for p in ${protos//,/ }; do
        p=$(proto_alias "$p")
        proto_valid "$p" || die "$(t unknown_proto "$p")"
        [[ $p == ws && ( -z ${DOMAIN:-} || ${CERT_READY:-0} != 1 ) ]] && { warn "$(t ws_needs_domain)"; continue; }
        [[ " ${list[*]} " == *" $p "* ]] || list+=("$p")
    done
    [[ ${#list[@]} -gt 0 ]] || die "$(t no_proto)"
    # drop protocols no longer wanted
    for p in $(proto_list_enabled); do
        [[ " ${list[*]} " == *" $p "* ]] || proto_release "$p"
    done
    for p in "${list[@]}"; do
        local want=''
        for kv in "${ports[@]}"; do [[ ${kv%%=*} == "$p" ]] && want=${kv#*=}; done
        if [[ -n $want ]]; then proto_add "$p" "$want"; else proto_add "$p"; fi
    done
    cfg_set PROTOCOLS "$(IFS=,; printf '%s' "${list[*]}")"
    cfg_set INSTALLED_AT "$(date +%F)"

    apply_all
    sub_server_setup
    cron_add "17 4 * * * $TB_CMD _cert-reload >/dev/null 2>&1" 2>/dev/null || true
    ok "$(t install_done)"
    show_nodes
    printf '\n%s\n' "$(t panel_hint)"
}

# ---------- status ----------
svc_state_str() {
    if ! svc_exists "$1"; then printf '%s-%s' "$C_DIM" "$C_RESET"
    elif svc_active "$1"; then printf '%s%s%s' "$C_GREEN" "$(t running)" "$C_RESET"
    else printf '%s%s%s' "$C_RED" "$(t stopped)" "$C_RESET"; fi
}

sb_rss_mb() {
    local pid
    pid=$(pgrep -f "^$TB_SB run" 2>/dev/null | head -n1) || true
    [[ -n $pid ]] || { echo -; return; }
    awk '/^VmRSS:/{printf "%.1f MB", $2/1024}' "/proc/$pid/status" 2>/dev/null || echo -
}

cmd_status() {
    local p port tr st
    title "$(t status_title)"
    printf '  %-16s %s\n' "TinyBox" "$TB_VERSION"
    printf '  %-16s %s\n' "sing-box" "$(sb_installed_version || echo -)"
    printf '  %s %b\n' "$(pad "$(t svc_core)" 16)" "$(svc_state_str "$SVC_CORE")"
    printf '  %s %b (%s)\n' "$(pad "$(t svc_sub)" 16)" "$(svc_state_str "$SVC_SUB")" "${SUB_BACKEND:--}"
    printf '  %-16s %s\n' "RSS" "$(sb_rss_mb)"
    printf '  %s %s\n' "$(pad "$(t mem_limit)" 16)" "$(mem_limits | xargs || true)"
    printf '  %-16s %s\n' "BBR" "$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)"
    printf '  %-16s %s\n' "DNS" "${SERVER_DNS:-local}"
    printf '  %s %s\n' "$(pad "$(t logs)" 16)" "$([[ ${LOG_ENABLED:-0} == 1 ]] && echo on || echo off)"
    printf '  %s %s\n' "$(pad "$(t host)" 16)" "$(link_host)"
    [[ -n ${NAT_RANGE:-} ]] && printf '  %-16s %s\n' "NAT" "$NAT_RANGE"
    [[ -n ${DOMAIN:-} ]] && printf '  %s %s (%s)\n' "$(pad "$(t domain)" 16)" "$DOMAIN" "$([[ ${CERT_READY:-0} == 1 ]] && echo HTTPS || echo pending)"
    echo
    for p in $(proto_list_enabled); do
        port=$(proto_port "$p"); st=''
        for tr in $(proto_transports "$p"); do
            if port_in_use "$port" "$tr"; then st+="${C_GREEN}${tr}:listen${C_RESET} "; else st+="${C_RED}${tr}:down${C_RESET} "; fi
        done
        printf '  %-22s %-24s %-6s %b\n' "$(proto_name "$p")" "$(proto_label "$p")" "$port" "$st"
    done
    if [[ -n ${SUB_PORT:-} ]]; then
        if port_in_use "$SUB_PORT" tcp; then st="${C_GREEN}tcp:listen${C_RESET}"; else st="${C_RED}tcp:down${C_RESET}"; fi
        printf '  %-22s %-24s %-6s %b\n' "subscription" "${SUB_BACKEND:-}" "$SUB_PORT" "$st"
    fi
}

cmd_logs() {
    local follow=${1:-}
    if [[ ${LOG_ENABLED:-0} != 1 ]]; then info "$(t logs_off)"; fi
    if [[ $INIT_SYS == systemd ]]; then
        if [[ $follow == -f ]]; then journalctl -u "$SVC_CORE" -f --no-pager
        else journalctl -u "$SVC_CORE" -n 80 --no-pager; fi
    elif [[ -f /var/log/$SVC_CORE.log ]]; then
        if [[ $follow == -f ]]; then tail -f "/var/log/$SVC_CORE.log"; else tail -n 80 "/var/log/$SVC_CORE.log"; fi
    fi
    echo; info "TinyBox log: $TB_LOG"
    tail -n 15 "$TB_LOG" 2>/dev/null || true
}

cmd_log_toggle() { # on|off
    case ${1:-} in
        on) cfg_set LOG_ENABLED 1 ;;
        off) cfg_set LOG_ENABLED 0 ;;
        *) die "usage: tinybox log on|off" ;;
    esac
    config_build; sb_write_service; core_restart || true
}

cmd_speedtest() {
    title "$(t speed_title)"
    local h r
    for h in 1.1.1.1 8.8.8.8 www.google.com www.baidu.com; do
        r=$(curl -so /dev/null -m 5 -w '%{time_connect}' "https://$h/" 2>/dev/null || echo fail)
        if [[ $r == fail ]]; then printf '  %-18s %s\n' "$h" "timeout"
        else printf '  %-18s %.0f ms\n' "$h" "$(awk -v x="$r" 'BEGIN{print x*1000}')"; fi
    done
    info "$(t speed_down)"
    r=$(curl -so /dev/null -m 20 -w '%{speed_download}' 'https://speed.cloudflare.com/__down?bytes=100000000' 2>/dev/null || echo 0)
    printf '  %-18s %.1f Mbps\n' "Cloudflare" "$(awk -v x="$r" 'BEGIN{print x*8/1000000}')"
    info "$(t speed_up)"
    r=$(head -c 20000000 /dev/zero | curl -so /dev/null -m 20 -w '%{speed_upload}' --data-binary @- https://speed.cloudflare.com/__up 2>/dev/null || echo 0)
    printf '  %-18s %.1f Mbps\n' "Cloudflare" "$(awk -v x="$r" 'BEGIN{print x*8/1000000}')"
}

# ---------- backup / restore ----------
cmd_backup() {
    local out=${1:-/root/tinybox-backup-$(date +%Y%m%d-%H%M%S).tar.gz}
    tar -czf "$out" -C "$TB_DIR" --exclude=./bin --exclude=./script --exclude=./acme.sh --exclude=./www \
        ./tinybox.conf ./cert ./config.json 2>/dev/null || tar -czf "$out" -C "$TB_DIR" ./tinybox.conf ./cert
    chmod 600 "$out"
    ok "$(t backup_done "$out")"
}

cmd_restore() {
    local f=${1:-}
    [[ -f $f ]] || die "$(t file_not_found "$f")"
    tar -tzf "$f" | grep -c 'tinybox.conf' >/dev/null || die "$(t bad_backup)"
    confirm "$(t confirm_restore)" n || return 0
    cp -a "$TB_CONF" "$TB_CONF.before-restore" 2>/dev/null || true
    tar -xzf "$f" -C "$TB_DIR"
    cfg_load
    [[ -x $TB_SB ]] || sb_install
    apply_all
    sub_server_setup
    ok "$(t restore_done)"
}

# ---------- self update ----------
cmd_self_update() {
    [[ $REPO_OWNER != "__""OWNER__" ]] || die "$(t repo_unset)"
    local tmp url ref=${TB_REF:-main}
    url="https://github.com/${REPO_OWNER}/${REPO_NAME}/archive/refs/heads/${ref}.tar.gz"
    tmp=$(mktemp -d)
    fetch "$url" "$tmp/src.tgz" || die "$(t download_fail) $url"
    tar -xzf "$tmp/src.tgz" -C "$tmp"
    local src; src=$(find "$tmp" -maxdepth 1 -mindepth 1 -type d | head -n1)
    [[ -f $src/tinybox.sh ]] || die "unexpected archive layout"
    bash -n "$src/tinybox.sh" || die "downloaded script has syntax errors"
    TB_HOME=$src self_install
    rm -rf "$tmp"
    ok "$(t script_updated "$("$TB_DIR/script/tinybox.sh" version 2>/dev/null)")"
    "$TB_DIR/script/tinybox.sh" _regen || true
}

# ---------- uninstall ----------
cmd_uninstall() {
    local purge_log=0
    [[ ${1:-} == --purge ]] && purge_log=1
    warn "$(t uninstall_warn)"
    confirm "$(t confirm_uninstall)" n || return 0
    svc_remove "$SVC_SUB"
    svc_remove "$SVC_CORE"
    rm -rf "/etc/systemd/system/${SVC_SUB}.service.d"
    fw_close_all
    if [[ ${OPTIMIZED:-0} == 1 || -f $SYSCTL_FILE || -f $(OPT_STATE) ]]; then opt_revert; fi
    if [[ ${SSH_HARDENED:-0} == 1 ]] && confirm "$(t ask_ssh_revert)" y; then ssh_revert; fi
    if [[ -x $(ACME_HOME)/acme.sh ]]; then
        "$(ACME_HOME)/acme.sh" --uninstall --config-home "$(ACME_HOME)/data" >/dev/null 2>&1 || true
    fi
    cron_remove_all
    rm -f /usr/local/bin/tinybox
    [[ $(readlink -f /usr/local/bin/tb 2>/dev/null) == "$TB_DIR/script/tinybox.sh" || ! -e /usr/local/bin/tb ]] && rm -f /usr/local/bin/tb
    rm -rf "$TB_DIR"
    [[ $purge_log == 1 ]] && rm -f "$TB_LOG"
    printf '%s[+]%s %s\n' "$C_GREEN" "$C_RESET" "$(t uninstall_done)"
}
