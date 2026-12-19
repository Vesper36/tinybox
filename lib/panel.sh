# shellcheck shell=bash
# TinyBox - interactive panel.

panel_header() {
    clear 2>/dev/null || true
    printf '%s%s' "$C_BOLD" "$C_CYAN"
    cat <<'EOF'
  _______ _             ____
 |__   __(_)           |  _ \
    | |   _ _ __  _   _| |_) | _____  __
    | |  | | '_ \| | | |  _ < / _ \ \/ /
    | |  | | | | | |_| | |_) | (_) >  <
    |_|  |_|_| |_|\__, |____/ \___/_/\_\
                   __/ |
                  |___/
EOF
    printf '%s' "$C_RESET"
    printf '  %sv%s%s  sing-box %s  |  %s %b  |  %s\n' "$C_DIM" "$TB_VERSION" "$C_RESET" \
        "$(sb_installed_version 2>/dev/null || echo '-')" "$(t svc_core)" "$(svc_state_str "$SVC_CORE")" "$(link_host)"
    if [[ -n ${PROTOCOLS:-} ]]; then
        printf '  %s%s: %s  |  %s: %s%s\n' "$C_DIM" "$(t protocols)" "$PROTOCOLS" "$(t users_title)" "$(( $(users_count) + 1 ))" "$C_RESET"
    fi
    hr
}

panel_item() { printf '  %s%2s)%s %s\n' "$C_GREEN" "$1" "$C_RESET" "$2"; }

need_installed() {
    if [[ ! -f $TB_CONF || -z ${PROTOCOLS:-} ]]; then warn "$(t not_installed)"; pause; return 1; fi
}

pick_enabled_proto() {
    local p i=1 arr=() sel
    for p in $(proto_list_enabled); do
        printf '  %d) %s  [%s %s]\n' "$i" "$(proto_name "$p")" "$(proto_label "$p")" "$(proto_port "$p")" >&2
        arr+=("$p"); i=$((i + 1))
    done
    sel=$(ask "$(t choose)" 1)
    [[ $sel =~ ^[0-9]+$ ]] && (( sel >= 1 && sel <= ${#arr[@]} )) || return 1
    printf '%s' "${arr[$((sel - 1))]}"
}

menu_add_proto() {
    local p avail=() i=1 sel port
    for p in $ALL_PROTOCOLS; do proto_enabled "$p" || avail+=("$p"); done
    [[ ${#avail[@]} -gt 0 ]] || { info "$(t all_enabled)"; return 0; }
    for p in "${avail[@]}"; do printf '  %d) %s\n' "$i" "$(proto_label "$p")"; i=$((i + 1)); done
    sel=$(ask "$(t choose)" 1)
    [[ $sel =~ ^[0-9]+$ ]] && (( sel >= 1 && sel <= ${#avail[@]} )) || return 0
    p=${avail[$((sel - 1))]}
    if [[ $p == ws && ( -z ${DOMAIN:-} || ${CERT_READY:-0} != 1 ) ]]; then warn "$(t ws_needs_domain)"; return 0; fi
    port=$(ask "$(t ask_port_auto)" "")
    proto_add "$p" "$port"
    apply_all
    show_nodes
}

menu_remove_proto() {
    local p
    p=$(pick_enabled_proto) || return 0
    confirm "$(t confirm_remove_proto "$(proto_label "$p")")" n || return 0
    proto_remove "$p"
    apply_all
}

menu_change_port() {
    local p port
    p=$(pick_enabled_proto) || return 0
    [[ -n ${NAT_RANGE:-} ]] && info "NAT: $NAT_RANGE"
    port=$(ask "$(t ask_new_port)" "$(proto_port "$p")")
    proto_set_port "$p" "$port"
    apply_all
    show_nodes
}

menu_rename() {
    local p name sel
    printf '  1) %s\n  2) %s\n' "$(t rn_one)" "$(t rn_prefix)"
    sel=$(ask "$(t choose)" 1)
    if [[ $sel == 2 ]]; then
        name=$(ask "$(t ask_prefix)" "$(node_prefix)")
        cfg_set NODE_PREFIX "$(sanitize_name "$name")"
        for p in $ALL_PROTOCOLS; do cfg_unset "$(proto_var "$p")_NAME"; done
    else
        p=$(pick_enabled_proto) || return 0
        name=$(ask "$(t ask_name)" "$(proto_name "$p")")
        proto_rename "$p" "$name"
    fi
    sub_generate
    ok "$(t renamed)"
}

menu_dns() {
    local sel v
    while true; do
        title "$(t dns_title)"
        printf '  %s %s\n' "$(pad "$(t server_dns)" 18)" "${SERVER_DNS:-local}"
        printf '  %s %s\n' "$(pad "$(t ip_strategy)" 18)" "${DNS_STRATEGY:-prefer_ipv4}"
        printf '  %s %s\n' "$(pad "$(t block_bt)" 18)" "$([[ ${BLOCK_BT:-1} == 1 ]] && echo on || echo off)"
        printf '  %s %s\n' "$(pad "$(t block_private)" 18)" "$([[ ${BLOCK_PRIVATE:-1} == 1 ]] && echo on || echo off)"
        printf '  %s %s\n' "$(pad "$(t logs)" 18)" "$([[ ${LOG_ENABLED:-0} == 1 ]] && echo on || echo off)"
        printf '  %s %s\n' "$(pad "$(t low_mem)" 18)" "${LOW_MEM:-auto}"
        printf '\n  1) %s\n  2) %s\n  3) %s\n  4) %s\n  5) %s\n  6) %s\n  0) %s\n' \
            "$(t set_dns)" "$(t set_strategy)" "$(t toggle_bt)" "$(t toggle_private)" "$(t toggle_logs)" "$(t set_low_mem)" "$(t back)"
        sel=$(ask "$(t choose)" 0)
        case $sel in
            1) printf '  %s\n' "$(t dns_examples)"
               v=$(ask "DNS" "${SERVER_DNS:-local}"); cfg_try SERVER_DNS "$v" || continue ;;
            2) v=$(ask "prefer_ipv4 / prefer_ipv6 / ipv4_only / ipv6_only" "${DNS_STRATEGY:-prefer_ipv4}")
               case $v in prefer_ipv4|prefer_ipv6|ipv4_only|ipv6_only) cfg_set DNS_STRATEGY "$v" ;; *) warn "invalid"; continue ;; esac ;;
            3) cfg_set BLOCK_BT "$([[ ${BLOCK_BT:-1} == 1 ]] && echo 0 || echo 1)" ;;
            4) cfg_set BLOCK_PRIVATE "$([[ ${BLOCK_PRIVATE:-1} == 1 ]] && echo 0 || echo 1)" ;;
            5) cfg_set LOG_ENABLED "$([[ ${LOG_ENABLED:-0} == 1 ]] && echo 0 || echo 1)" ;;
            6) v=$(ask "auto / on / off" "${LOW_MEM:-auto}")
               case $v in auto|on|off) cfg_set LOW_MEM "$v" ;; *) warn "invalid"; continue ;; esac ;;
            *) return 0 ;;
        esac
        config_build; sb_write_service; core_restart || true
    done
}

menu_optimize() {
    title "$(t opt_title)"
    opt_status
    printf '\n  1) %s\n  2) %s\n  3) %s\n  0) %s\n' "$(t opt_apply)" "$(t opt_revert)" "$(t ssh_title)" "$(t back)"
    case $(ask "$(t choose)" 0) in
        1) opt_apply ;;
        2) confirm "$(t opt_revert)?" n && opt_revert ;;
        3) ssh_menu ;;
    esac
}

menu_status() {
    printf '  1) %s\n  2) %s\n  3) %s\n  4) %s\n  5) %s\n  0) %s\n' "$(t status_title)" "$(t view_logs)" "$(t speed_title)" "$(t env_title)" "$(t restart_svc)" "$(t back)"
    case $(ask "$(t choose)" 1) in
        1) cmd_status ;;
        2) cmd_logs ;;
        3) cmd_speedtest ;;
        4) detect_network; env_report ;;
        5) core_restart; svc_restart "$SVC_SUB" || true ;;
    esac
}

menu_rotate() {
    printf '  1) %s\n  2) %s\n  0) %s\n' "$(t rotate_token)" "$(t regen_keys)" "$(t back)"
    case $(ask "$(t choose)" 0) in
        1) rotate_token; show_nodes ;;
        2) confirm "$(t confirm_regen)" n && { regen_keys; apply_all; show_nodes; } ;;
    esac
}

menu_backup() {
    local f
    printf '  1) %s\n  2) %s\n  0) %s\n' "$(t backup)" "$(t restore)" "$(t back)"
    case $(ask "$(t choose)" 0) in
        1) cmd_backup ;;
        2) f=$(ask "$(t ask_backup_file)" ""); [[ -n $f ]] && cmd_restore "$f" ;;
    esac
}

panel() {
    local sel
    if [[ ! -t 0 ]]; then
        usage
        die "$(t panel_needs_tty)"
    fi
    while true; do
        panel_header
        panel_item 1  "$(t m_install)"
        panel_item 2  "$(t m_nodes)"
        panel_item 3  "$(t m_add)"
        panel_item 4  "$(t m_remove)"
        panel_item 5  "$(t m_port)"
        panel_item 6  "$(t m_rename)"
        panel_item 7  "$(t m_domain)"
        panel_item 8  "$(t m_dns)"
        panel_item 9  "$(t m_optimize)"
        panel_item 10 "$(t m_status)"
        panel_item 11 "$(t m_rotate)"
        panel_item 12 "$(t m_update_script)"
        panel_item 13 "$(t m_update_core)"
        panel_item 14 "$(t m_backup)"
        panel_item 15 "$(t m_uninstall)"
        panel_item 16 "$(t m_users)"
        panel_item 17 "$(t m_monitor)"
        panel_item 18 "$(t m_tools)"
        panel_item 19 "$(t m_config)"
        panel_item 0  "$(t m_exit)"
        hr
        sel=$(ask "$(t choose)" "")
        case $sel in
            1) ( cmd_install ) || true; cfg_load; pause ;;
            2) need_installed && { show_nodes "$(confirm "$(t ask_qr)" n && echo --qr)"; pause; } ;;
            3) need_installed && { ( menu_add_proto ) || true; cfg_load; pause; } ;;
            4) need_installed && { ( menu_remove_proto ) || true; cfg_load; pause; } ;;
            5) need_installed && { ( menu_change_port ) || true; cfg_load; pause; } ;;
            6) need_installed && { ( menu_rename ) || true; cfg_load; pause; } ;;
            7) need_installed && { ( domain_menu ) || true; cfg_load; } ;;
            8) need_installed && { ( menu_dns ) || true; cfg_load; } ;;
            9) ( menu_optimize ) || true; cfg_load; pause ;;
            10) ( menu_status ) || true; pause ;;
            11) need_installed && { ( menu_rotate ) || true; cfg_load; pause; } ;;
            12) ( cmd_self_update ) || true; pause; exec "$TB_CMD" ;;
            13) need_installed && { ( sb_update ) || true; pause; } ;;
            14) need_installed && { ( menu_backup ) || true; cfg_load; pause; } ;;
            15) ( cmd_uninstall ) || true; [[ -d $TB_DIR ]] || exit 0; pause ;;
            16) need_installed && { ( menu_users ) || true; cfg_load; } ;;
            17) need_installed && { ( menu_monitor ) || true; cfg_load; } ;;
            18) need_installed && { ( menu_tools ) || true; cfg_load; } ;;
            19) need_installed && { ( cmd_config menu ) || true; cfg_load; } ;;
            0|q|Q) exit 0 ;;
            '') ;;
            *) warn "$(t invalid_choice)"; sleep 1 ;;
        esac
    done
}
