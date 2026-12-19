# shellcheck shell=bash
# TinyBox - custom installation wizard and the settings screens of the panel.
#
# Every screen edits the option array OPT (see settings.sh). The installer turns OPT into the
# installation; the panel compares it with the values it started from and hands only the changes
# to "tinybox set", which snapshots, rebuilds, checks and rolls back on failure.

WZ_CONTEXT=install   # install | panel
declare -A OPT OPT0=()

wz_default() { [[ -n ${OPT[$1]+x} ]] || OPT[$1]=$2; }
yn() { if [[ ${1:-0} == 1 || ${1:-} == on ]]; then echo on; else echo off; fi; }

# fill OPT with the current configuration (or install defaults) without overriding given options
wz_load() {
    local p v
    wz_default protocols "${PROTOCOLS:-reality,hy2}"
    wz_default name "$(node_prefix)"
    for p in $PROTO_ORDER; do
        v="$(proto_var "$p")_NAME"; [[ -n ${!v:-} ]] && wz_default "name:$p" "${!v}"
    done
    wz_default sni "${REALITY_SNI:-auto}"
    wz_default hy2-obfs "$(yn "${HY2_OBFS_ON:-1}")"
    wz_default hop "${HY2_HOP:-off}"
    wz_default ss-method "${SS_METHOD:-$SS_METHOD_DEFAULT}"
    [[ -n ${WS_PATH:-} ]] && wz_default ws-path "$WS_PATH"
    wz_default ws-cdn "${WS_CDN_ADDR:-off}"
    wz_default vmess-tls "$(yn "${VMESS_TLS:-0}")"
    [[ -n ${VMESS_PATH:-} ]] && wz_default vmess-path "$VMESS_PATH"
    wz_default vmess-host "${VMESS_HOST:-off}"
    wz_default vmess-cdn "${VMESS_CDN_ADDR:-off}"
    wz_default argo "${ARGO_MODE:-temp}"
    [[ -n ${ARGO_TOKEN:-} ]] && wz_default argo-token "$ARGO_TOKEN"
    [[ -n ${ARGO_DOMAIN:-} ]] && wz_default argo-domain "$ARGO_DOMAIN"
    wz_default argo-cdn "${ARGO_CDN_ADDR:-off}"
    if [[ $WZ_CONTEXT == install && -z ${OPTIMIZED:-} ]]; then wz_default optimize on; else wz_default optimize "$(yn "${OPTIMIZED:-0}")"; fi
    wz_default traffic "${TRAFFIC_ACCT:-on}"
    wz_default watchdog "${WATCHDOG:-on}"
    if [[ -n ${TG_TOKEN:-} ]]; then wz_default tg-token "$TG_TOKEN"; wz_default tg-chat "${TG_CHAT:-}"; else wz_default tg off; fi
    if [[ ${WARP_ENABLED:-0} == 1 ]]; then wz_default warp "${WARP_SERVICES:-openai,claude,gemini}"; else wz_default warp off; fi
    wz_default unlock-dns "${UNLOCK_DNS:-off}"
    wz_default unlock-services "${UNLOCK_SERVICES:-netflix,disney}"
    wz_default block-bt "$(yn "${BLOCK_BT:-1}")"
    wz_default block-private "$(yn "${BLOCK_PRIVATE:-1}")"
    wz_default low-mem "${LOW_MEM:-auto}"
    wz_default log "$(yn "${LOG_ENABLED:-0}")"
    wz_default sub-allow "${SUB_ALLOW:-off}"
    wz_default sub-mode "$(sub_mode)"
    wz_default sub-name "$(sub_title)"
    wz_default sub-port "${SUB_PORT:-random}"
    wz_default domain "${DOMAIN:-off}"
    wz_default cert-method "${CERT_METHOD:-http}"
    wz_default redirect "$(yn "${DOMAIN_REDIRECT:-0}")"
    wz_default reverse-proxy "$(yn "${REVERSE_PROXY:-0}")"
    wz_default proxy-port "${PROXY_PORT:-$(wz_proxy_port_default)}"
    return 0
}

# port a node of the planned setup will listen on ("" when unknown); Reality and Hysteria2 prefer 443
wz_planned_port() {
    local p=$1 v=${OPT[port:$1]:-}
    [[ $v == auto || $v == random ]] && v=''
    [[ -n $v ]] || v=$(proto_port "$p")
    [[ -z $v && $p == reality ]] && v=443
    printf '%s' "$v"
}

# a TCP node with a public port of its own already uses PORT (sets WZ_TAKEN_BY)
wz_tcp_port_taken() {
    local port=$1 p
    for p in ${OPT[protocols]//,/ }; do
        case $p in argo|hy2|tuic|ws) continue ;; vmess) [[ ${OPT[vmess-tls]} == on ]] && continue ;; esac
        if [[ $(wz_planned_port "$p") == "$port" ]]; then WZ_TAKEN_BY=$(proto_label "$p"); return 0; fi
    done
    return 1
}

# 443 unless a TCP node already takes it (Reality usually does), then 8443 (also a Cloudflare HTTPS port)
wz_proxy_port_default() {
    if wz_tcp_port_taken 443; then echo 8443; else echo 443; fi
}

wz_enabled() { [[ ",${OPT[protocols]}," == *",$1,"* ]]; }
wz_node_name() { local p=$1; printf '%s' "${OPT[name:$p]:-$(sanitize_name "${OPT[name]}")-$(proto_suffix "$p")}"; }
wz_node_port() {
    local p=$1 cur
    if [[ -n ${OPT[port:$p]:-} ]]; then printf '%s' "${OPT[port:$p]}"; return; fi
    cur=$(proto_enabled "$p" && proto_port "$p")
    printf '%s' "${cur:-auto}"
}

wz_proto_note() {
    case $1 in
        reality) t wzp_reality ;; hy2) t wzp_hy2 ;; tuic) t wzp_tuic ;; anytls) t wzp_anytls ;;
        ss) t wzp_ss ;; ws) t wzp_ws ;; vmess) t wzp_vmess ;; argo) t wzp_argo ;;
    esac
}

# ---------- step a: protocols ----------
wz_step_protocols() {
    local p items=() sel
    while true; do
        items=()
        for p in $PROTO_ORDER; do
            items+=("$p" "$(pad "$(proto_label "$p")" 22) $(wz_proto_note "$p")" "$(wz_enabled "$p" && echo on || echo off)")
        done
        sel=$(ui_checklist "$(t wz_step "1" "$(t wz_protocols)")" "$(t wz_protocols_text)" "${items[@]}") || return 1
        sel=$(printf '%s' "$sel" | tr -d '"' | xargs | tr ' ' ',')
        if [[ -z $sel ]]; then ui_msg "$(t wz_protocols)" "$(t no_proto)"; continue; fi
        OPT[protocols]=$sel
        return 0
    done
}

# ---------- step b: per-protocol settings ----------
wz_proto_summary() {
    local p=$1 s
    s="$(wz_node_name "$p") | $(t port) $(wz_node_port "$p")"
    case $p in
        reality) s+=" | SNI ${OPT[sni]}" ;;
        hy2) s+=" | obfs ${OPT[hy2-obfs]} | hop ${OPT[hop]}" ;;
        ss) s+=" | ${OPT[ss-method]#2022-blake3-}" ;;
        ws) s+=" | ${OPT[ws-path]:-/random} | CDN ${OPT[ws-cdn]}" ;;
        vmess) s+=" | TLS ${OPT[vmess-tls]} | ${OPT[vmess-path]:-/random}" ;;
        argo) s+=" | ${OPT[argo]}${OPT[argo-domain]:+ ${OPT[argo-domain]}}" ;;
    esac
    printf '%s' "$s"
}

wz_step_nodes() {
    local p sel items=()
    while true; do
        items=(next "$(t wz_next_step)" name "$(pad "$(t prefix)" 14) ${OPT[name]}")
        for p in ${OPT[protocols]//,/ }; do items+=("$p" "$(pad "$(proto_label "$p")" 22) $(wz_proto_summary "$p")"); done
        sel=$(ui_menu "$(t wz_step "2" "$(t wz_nodes)")" "$(t wz_nodes_text)" next "${items[@]}") || return 1
        case $sel in
            next|'') return 0 ;;
            name) sel=$(ui_input "$(t prefix)" "$(t wz_prefix_text)" "${OPT[name]}") && [[ -n $(sanitize_name "$sel") ]] && OPT[name]=$(sanitize_name "$sel") ;;
            *) wz_edit_proto "$sel" || true ;;
        esac
    done
}

wz_ask_port() { # PROTO
    local p=$1 v
    while true; do
        v=$(ui_input "$(proto_label "$p") - $(t port)" "$(t wz_port_text)" "$(wz_node_port "$p")") || return 1
        v=${v// /}
        if [[ $v == auto || $v == random ]] || is_port "$v"; then
            if is_port "$v" && [[ $(wz_node_port "$p") != "$v" ]] && ! port_usable "$v" "$p"; then
                ui_msg "$(t port)" "$(t port_busy "$v")"; continue
            fi
            OPT[port:$p]=$v; return 0
        fi
        ui_msg "$(t port)" "invalid port: $v"
    done
}

wz_pick_sni() {
    local items=(auto "$(t wz_sni_auto)") d sel line
    if [[ ${OPT[sni]} != auto ]]; then items+=("${OPT[sni]}" "$(t current)"); fi
    for d in $REALITY_SNI_CANDIDATES; do [[ $d == "${OPT[sni]}" ]] || items+=("$d" ""); done
    items+=(test "$(t wz_sni_test)" custom "$(t wz_custom)")
    while true; do
        sel=$(ui_menu "Reality SNI" "$(t wz_sni_text)" "${OPT[sni]}" "${items[@]}") || return 1
        case $sel in
            test)
                ui_clear; info "$(t sni_testing)" >&2
                items=(auto "$(t wz_sni_auto)")
                while IFS= read -r line; do [[ -n $line ]] && items+=("${line#* }" "${line%% *} ms"); done < <(sni_rank)
                items+=(custom "$(t wz_custom)") ;;
            custom) sel=$(ui_input "Reality SNI" "$(t wz_sni_custom)" "") || continue
                    [[ $sel =~ ^[A-Za-z0-9.-]+$ ]] && { OPT[sni]=$sel; return 0; } ;;
            *) OPT[sni]=$sel; return 0 ;;
        esac
    done
}

wz_edit_proto() { # PROTO
    local p=$1 sel items v
    while true; do
        items=("done" "$(t wz_done)" name "$(pad "$(t wz_node_name)" 16) $(wz_node_name "$p")" port "$(pad "$(t port)" 16) $(wz_node_port "$p")")
        case $p in
            reality) items+=(sni "$(pad SNI 16) ${OPT[sni]}") ;;
            hy2) items+=(obfs "$(pad "$(t wz_obfs)" 16) ${OPT[hy2-obfs]}" hop "$(pad "$(t hop)" 16) ${OPT[hop]}") ;;
            ss) items+=(method "$(pad "$(t wz_method)" 16) ${OPT[ss-method]}") ;;
            ws) items+=(path "$(pad "$(t wz_path)" 16) ${OPT[ws-path]:-/random}" cdn "$(pad "$(t wz_cdn)" 16) ${OPT[ws-cdn]}") ;;
            vmess) items+=(tls "$(pad TLS 16) ${OPT[vmess-tls]}" path "$(pad "$(t wz_path)" 16) ${OPT[vmess-path]:-/random}"
                           host "$(pad "$(t wz_host)" 16) ${OPT[vmess-host]}" cdn "$(pad "$(t wz_cdn)" 16) ${OPT[vmess-cdn]}") ;;
            argo) items+=(mode "$(pad "$(t wz_argo_mode)" 16) ${OPT[argo]}")
                  [[ ${OPT[argo]} == fixed ]] && items+=(token "$(pad Token 16) $([[ -n ${OPT[argo-token]:-} ]] && echo '******' || echo -)"
                                                        domain "$(pad "$(t domain)" 16) ${OPT[argo-domain]:--}")
                  items+=(cdn "$(pad "$(t wz_cdn)" 16) ${OPT[argo-cdn]}") ;;
        esac
        sel=$(ui_menu "$(proto_label "$p")" "$(wz_proto_help "$p")" "done" "${items[@]}") || return 0
        case $sel in
            "done"|'') return 0 ;;
            name) v=$(ui_input "$(t wz_node_name)" "$(t wz_name_text)" "$(wz_node_name "$p")") && [[ -n $(sanitize_name "$v") ]] && OPT[name:$p]=$(sanitize_name "$v") ;;
            port) wz_ask_port "$p" || true ;;
            sni) wz_pick_sni || true ;;
            obfs) if [[ ${OPT[hy2-obfs]} == on ]]; then OPT[hy2-obfs]=off; else OPT[hy2-obfs]=on; fi ;;
            hop) v=$(ui_input "$(t hop)" "$(t wz_hop_text)" "${OPT[hop]}") || continue
                 if [[ $v == off || $v =~ ^[0-9]+-[0-9]+$ ]]; then OPT[hop]=$v; else ui_msg "$(t hop)" "$(t hop_bad_range)"; fi ;;
            method) v=$(ui_menu "$(t wz_method)" "" "${OPT[ss-method]}" 2022-blake3-aes-128-gcm "$(t wz_recommended)" \
                        2022-blake3-aes-256-gcm "" 2022-blake3-chacha20-poly1305 "") && OPT[ss-method]=$v ;;
            path) v=$(ui_input "$(t wz_path)" "$(t wz_path_text)" "$( [[ $p == ws ]] && echo "${OPT[ws-path]:-}" || echo "${OPT[vmess-path]:-}")") || continue
                  if [[ -z $v ]]; then unset "OPT[$p-path]"
                  elif [[ $v =~ ^/?[A-Za-z0-9._~-]+(/[A-Za-z0-9._~-]+)*$ ]]; then [[ $v == /* ]] || v="/$v"; OPT[$p-path]=$v
                  else ui_msg "$(t wz_path)" "$(t opt_bad_value path "$v" "/path")"; fi ;;
            cdn) v=$(ui_input "$(t wz_cdn)" "$(t wz_cdn_text)" "${OPT[$p-cdn]}") && OPT[$p-cdn]=${v:-off} ;;
            host) v=$(ui_input "$(t wz_host)" "$(t wz_vmess_host_text)" "${OPT[vmess-host]}") && OPT[vmess-host]=${v:-off} ;;
            tls) if [[ ${OPT[vmess-tls]} == on ]]; then OPT[vmess-tls]=off; else OPT[vmess-tls]=on; fi
                 [[ ${OPT[port:vmess]:-auto} == auto ]] || ui_msg TLS "$(t wz_vmess_tls_port)" ;;
            mode) v=$(ui_menu "$(t wz_argo_mode)" "$(t wz_argo_text)" "${OPT[argo]}" temp "$(t wz_argo_temp)" fixed "$(t wz_argo_fixed)") && OPT[argo]=$v ;;
            token) v=$(ui_input Token "$(t wz_argo_token_text)" "${OPT[argo-token]:-}") && OPT[argo-token]=$v ;;
            domain) v=$(ui_input "$(t domain)" "$(t wz_argo_domain_text "$(wz_node_port argo)")" "${OPT[argo-domain]:-}") && OPT[argo-domain]=${v,,} ;;
        esac
    done
}

wz_proto_help() {
    case $1 in
        reality) t wzh_reality ;; hy2) t wzh_hy2 ;; tuic) t wzh_tuic ;; anytls) t wzh_anytls ;; ss) t wzh_ss ;;
        ws) t wzh_ws ;; vmess) t wzh_vmess ;; argo) t wzh_argo ;;
    esac
}

# ---------- step c: modules ----------
WZ_MODULES="optimize users traffic watchdog tg warp unlockdns blockbt blockprivate lowmem log suballow"

wz_module_on() {
    case $1 in
        optimize|traffic|watchdog|block-bt|block-private|log) [[ ${OPT[$1]} == on ]] ;;
        blockbt) [[ ${OPT[block-bt]} == on ]] ;;
        blockprivate) [[ ${OPT[block-private]} == on ]] ;;
        users) [[ -n ${OPT[users]:-} ]] || (( $(users_count 2>/dev/null || echo 0) > 0 )) ;;
        tg) [[ -n ${OPT[tg-token]:-} ]] ;;
        warp) [[ ${OPT[warp]} != off ]] ;;
        unlockdns) [[ ${OPT[unlock-dns]} != off ]] ;;
        lowmem) [[ ${OPT[low-mem]} != off ]] ;;
        suballow) [[ ${OPT[sub-allow]} != off ]] ;;
    esac
}

wz_step_modules() {
    local m items=() sel
    while true; do
        items=()
        for m in $WZ_MODULES; do items+=("$m" "$(t "wzm_$m")" "$(wz_module_on "$m" && echo on || echo off)"); done
        sel=$(ui_checklist "$(t wz_step "3" "$(t wz_modules)")" "$(t wz_modules_text)" "${items[@]}" | tr -d '"' | xargs) || return 1
        wz_modules_apply " $sel " && return 0
    done
}

# selected modules -> options, asking for the values a module needs; 1 = go back to the checklist
wz_modules_apply() {
    local sel=$1 v s m items known
    for m in optimize traffic watchdog log; do
        if [[ $sel == *" $m "* ]]; then OPT[$m]=on; else OPT[$m]=off; fi
    done
    if [[ $sel == *" blockbt "* ]]; then OPT[block-bt]=on; else OPT[block-bt]=off; fi
    if [[ $sel == *" blockprivate "* ]]; then OPT[block-private]=on; else OPT[block-private]=off; fi
    if [[ $sel == *" users "* ]]; then
        v=$(ui_input "$(t wzm_users)" "$(t wz_users_text "$(users_names all 2>/dev/null | xargs | tr ' ' ',')")" "${OPT[users]:-}") || return 1
        v=$(printf '%s' "$v" | tr ' ' ',' | tr -s ',')
        v=${v#,}; v=${v%,}
        for s in ${v//,/ }; do user_valid_name "$s" || { ui_msg "$(t wzm_users)" "$(t bad_user_name "$s")"; return 1; }; done
        if [[ -n $v ]]; then OPT[users]=$v; else unset 'OPT[users]'; fi
    else unset 'OPT[users]'; fi
    if [[ $sel == *" tg "* ]]; then
        v=$(ui_input Telegram "$(t wz_tg_token)" "${OPT[tg-token]:-}") || return 1
        [[ $v =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]] || { ui_msg Telegram "$(t tg_bad_token)"; return 1; }
        OPT[tg-token]=$v
        v=$(ui_input Telegram "$(t wz_tg_chat)" "${OPT[tg-chat]:-}") || return 1
        [[ -n $v ]] || return 1
        OPT[tg-chat]=$v; unset 'OPT[tg]'
    else OPT[tg]=off; unset 'OPT[tg-token]' 'OPT[tg-chat]'; fi
    known=$(jq -r 'keys_unsorted | join(" ")' "$TB_HOME/templates/rules/services.json")
    if [[ $sel == *" warp "* ]]; then
        items=(); s=${OPT[warp]}; [[ $s == off || $s == on ]] && s=${WARP_SERVICES:-openai,claude,gemini}
        for v in $known; do items+=("$v" "$v" "$([[ ",$s," == *",$v,"* ]] && echo on || echo off)"); done
        v=$(ui_checklist "WARP" "$(t wz_warp_text)" "${items[@]}" | tr -d '"' | xargs | tr ' ' ',') || return 1
        [[ -n $v ]] || return 1
        OPT[warp]=$v
    else OPT[warp]=off; fi
    if [[ $sel == *" unlockdns "* ]]; then
        v=$(ui_input "$(t wzm_unlockdns)" "$(t wz_unlock_text)" "$([[ ${OPT[unlock-dns]} == off ]] || echo "${OPT[unlock-dns]}")") || return 1
        [[ -n $v ]] || return 1
        OPT[unlock-dns]=$v
        items=(); s=${OPT[unlock-services]}
        for v in $known; do items+=("$v" "$v" "$([[ ",$s," == *",$v,"* ]] && echo on || echo off)"); done
        v=$(ui_checklist "$(t wzm_unlockdns)" "$(t wz_unlock_services)" "${items[@]}" | tr -d '"' | xargs | tr ' ' ',') || return 1
        [[ -n $v ]] || return 1
        OPT[unlock-services]=$v
    else OPT[unlock-dns]=off; fi
    if [[ $sel == *" lowmem "* ]]; then
        v=$(ui_menu "$(t wzm_lowmem)" "$(t wz_lowmem_text "$MEM_MB")" "$([[ ${OPT[low-mem]} == off ]] && echo auto || echo "${OPT[low-mem]}")" \
            auto "$(t wz_lowmem_auto)" on "$(t wz_lowmem_on)") || return 1
        OPT[low-mem]=$v
    else OPT[low-mem]=off; fi
    if [[ $sel == *" suballow "* ]]; then
        v=$(ui_input "$(t wzm_suballow)" "$(t ask_sub_allow)" "$([[ ${OPT[sub-allow]} == off ]] || echo "${OPT[sub-allow]}")") || return 1
        for s in ${v//,/ }; do [[ $s =~ ^[0-9.]+(/[0-9]+)?$ ]] || { ui_msg "$(t wzm_suballow)" "$(t bad_cidr "$s")"; return 1; }; done
        OPT[sub-allow]=${v:-off}
    else OPT[sub-allow]=off; fi
    return 0
}

# ---------- step d: subscription ----------
wz_step_sub() {
    local sel v m
    while true; do
        m=${OPT[sub-mode]}
        sel=$(ui_checklist "$(t wz_step "4" "$(t wz_sub)")" "$(t wz_sub_text)" \
            aggregated "$(t wz_sub_aggregated)" "$([[ $m != separate ]] && echo on || echo off)" \
            separate "$(t wz_sub_separate)" "$([[ $m != aggregated ]] && echo on || echo off)") || return 1
        sel=$(printf '%s' "$sel" | tr -d '"' | xargs)
        case $sel in
            aggregated) OPT[sub-mode]=aggregated ;;
            separate) OPT[sub-mode]=separate ;;
            "aggregated separate"|"separate aggregated") OPT[sub-mode]=both ;;
            *) ui_msg "$(t wz_sub)" "$(t wz_sub_none)"; continue ;;
        esac
        if [[ ${OPT[sub-mode]} != separate ]]; then
            v=$(ui_input "$(t wz_sub_name)" "$(t wz_sub_name_text)" "${OPT[sub-name]}") || continue
            [[ -n $(sanitize_name "$v") ]] && OPT[sub-name]=$(sanitize_name "$v")
        fi
        while true; do
            v=$(ui_input "$(t wz_sub_port)" "$(t wz_sub_port_text)" "${OPT[sub-port]}") || continue 2
            v=${v// /}
            if [[ $v == random ]]; then OPT[sub-port]=random; break; fi
            if is_port "$v"; then
                if [[ $v != "${SUB_PORT:-}" ]] && port_in_use "$v" tcp; then ui_msg "$(t wz_sub_port)" "$(t port_busy "$v")"; continue; fi
                OPT[sub-port]=$v; break
            fi
            ui_msg "$(t wz_sub_port)" "$(t opt_bad_value --sub-port "$v" "PORT|random")"
        done
        if [[ ${OPT[sub-mode]} != separate ]]; then
            v=$(ui_input "$(t wz_merge)" "$(t wz_merge_text)" "$(printf '%s' "${OPT[merge]:-}" | xargs)") || continue
            OPT[merge]=''
            for m in $v; do [[ $m =~ ^([A-Za-z0-9_-]+=)?https?:// ]] && OPT[merge]+="$m"$'\n'; done
            [[ -n ${OPT[merge]} ]] || unset 'OPT[merge]'
        fi
        return 0
    done
}

# ---------- step e: domain and reverse proxy ----------
wz_step_domain() {
    local v
    while true; do
        if ! ui_yesno "$(t wz_step "5" "$(t wz_domain)")" "$(t wz_domain_text)" "$(t wz_domain_yes)" "$(t wz_domain_no)"; then
            OPT[domain]=off; OPT[reverse-proxy]=off
            if wz_enabled ws; then ui_msg "$(t wz_domain)" "$(t ws_needs_domain)"; fi
            return 0
        fi
        v=$(ui_input "$(t domain)" "$(t wz_domain_name "${PUBLIC_V4:-$(link_host)}")" "$([[ ${OPT[domain]} == off ]] || echo "${OPT[domain]}")") || continue
        v=${v,,}
        [[ $v =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]] || { ui_msg "$(t domain)" "$(t bad_domain "$v")"; continue; }
        OPT[domain]=$v
        v=$(ui_menu "$(t cert_method)" "" "${OPT[cert-method]}" http "$(t cm_http)" cloudflare "$(t cm_cf)" caddy "$(t cm_caddy)") || continue
        OPT[cert-method]=$v
        if [[ $v == cloudflare ]]; then
            v=$(ui_input "Cloudflare API Token" "Zone.DNS:Edit" "${OPT[cf-token]:-${CF_TOKEN:-}}") || continue
            [[ -n $v ]] && OPT[cf-token]=$v
        fi
        v=$(ui_input "$(t ask_email)" "" "${OPT[email]:-${ACME_EMAIL:-}}") || continue
        [[ -n $v ]] && OPT[email]=$v
        if ui_yesno "$(t wz_rp)" "$(t wz_rp_text "$(wz_proxy_port_default)")" "$(t ui_yes)" "$(t ui_no)"; then
            OPT[reverse-proxy]=on
            while true; do
                v=$(ui_input "$(t wz_rp_port)" "$(t wz_rp_port_text)" "${OPT[proxy-port]:-$(wz_proxy_port_default)}") || continue 2
                if ! is_port "$v"; then ui_msg "$(t wz_rp_port)" "invalid port: $v"; continue; fi
                if wz_tcp_port_taken "$v"; then ui_msg "$(t wz_rp_port)" "$(t rp_port_conflict "$v" "$WZ_TAKEN_BY")"; continue; fi
                OPT[proxy-port]=$v; break
            done
        else
            OPT[reverse-proxy]=off
        fi
        return 0
    done
}

# ---------- step f: summary ----------
wz_summary_text() {
    local p s m
    s="$(t wz_protocols):"$'\n'
    for p in ${OPT[protocols]//,/ }; do
        s+="  - $(pad "$(proto_label "$p")" 22) $(wz_proto_summary "$p")"$'\n'
        if [[ $p == ws && ${OPT[domain]} == off ]]; then s+="    ! $(t ws_needs_domain)"$'\n'; fi
        if [[ $p == vmess && ${OPT[vmess-tls]} == on && ${OPT[domain]} == off ]]; then s+="    ! $(t vmess_tls_needs_domain)"$'\n'; fi
    done
    s+=$'\n'"$(t wz_modules):"$'\n'
    for m in $WZ_MODULES; do
        wz_module_on "$m" && s+="  [x] $(t "wzm_$m")$(wz_module_detail "$m")"$'\n'
    done
    s+=$'\n'"$(t wz_sub): ${OPT[sub-mode]}"
    [[ ${OPT[sub-mode]} != separate ]] && s+=" | $(t wz_sub_name): ${OPT[sub-name]}"
    s+=" | $(t port): ${OPT[sub-port]}"$'\n'
    [[ -n ${OPT[merge]:-} ]] && s+="  $(t wz_merge): $(printf '%s' "${OPT[merge]}" | xargs)"$'\n'
    if [[ ${OPT[domain]} != off ]]; then
        s+=$'\n'"$(t domain): ${OPT[domain]} (${OPT[cert-method]})"
        [[ ${OPT[reverse-proxy]} == on ]] && s+=" | $(t wz_rp): ${OPT[proxy-port]}"
        s+=$'\n'
    else
        s+=$'\n'"$(t domain): -"$'\n'
    fi
    printf '%s' "$s"
}

wz_module_detail() {
    case $1 in
        users) [[ -n ${OPT[users]:-} ]] && printf ': +%s' "${OPT[users]}" ;;
        warp) printf ': %s' "${OPT[warp]}" ;;
        unlockdns) printf ': %s -> %s' "${OPT[unlock-services]}" "${OPT[unlock-dns]}" ;;
        lowmem) printf ': %s' "${OPT[low-mem]}" ;;
        suballow) printf ': %s' "${OPT[sub-allow]}" ;;
        tg) printf ': chat %s' "${OPT[tg-chat]:-}" ;;
    esac
    return 0
}

wz_step_summary() {
    local cmd text k
    local -A keep=()
    text=$(wz_summary_text)
    # the equivalent command line leaves out what a first installation does anyway
    for k in "${!OPT[@]}"; do keep[$k]=${OPT[$k]}; done
    [[ $WZ_CONTEXT == install ]] && wz_prune_defaults
    cmd=$(settings_cmdline "bash <(curl -fsSL https://raw.githubusercontent.com/${REPO_OWNER}/${REPO_NAME}/main/install.sh)")
    OPT=(); for k in "${!keep[@]}"; do OPT[$k]=${keep[$k]}; done
    text+=$'\n'"$(t wz_cmd_hint)"$'\n'"$cmd"
    ui_yesno "$(t wz_step "6" "$(t wz_summary)")" "$text" "$(t wz_install)" "$(t ui_back)"
}

# full wizard for a custom installation; 1 = cancelled
wizard_install() {
    local steps=(wz_step_protocols wz_step_nodes wz_step_modules wz_step_sub wz_step_domain wz_step_summary) i=0
    WZ_CONTEXT=install
    ui_prepare
    wz_load
    while (( i < ${#steps[@]} )); do
        if "${steps[$i]}"; then i=$((i + 1))
        elif (( i == 0 )); then
            if ui_yesno "$(t wz_title)" "$(t wz_quit)" "$(t ui_yes)" "$(t ui_no)"; then ui_clear; return 1; fi
        else i=$((i - 1)); fi
    done
    ui_clear
    return 0
}

# drop options that only restate the defaults of a first installation (shorter command line)
wz_prune_defaults() {
    [[ -z ${PROTOCOLS:-} ]] || return 0
    local k v
    for k in tg:off warp:off unlock-dns:off sub-allow:off hop:off ws-cdn:off vmess-host:off vmess-cdn:off argo-cdn:off \
             hy2-obfs:on traffic:on watchdog:on block-bt:on block-private:on log:off low-mem:auto sub-mode:aggregated \
             redirect:off reverse-proxy:off domain:off sni:auto ss-method:$SS_METHOD_DEFAULT vmess-tls:off argo:temp; do
        v=${k#*:}; k=${k%%:*}
        [[ ${OPT[$k]:-} == "$v" ]] && unset "OPT[$k]"
    done
    [[ ${OPT[unlock-dns]:-off} == off ]] && unset 'OPT[unlock-services]'
    [[ ${OPT[reverse-proxy]:-off} == off ]] && unset 'OPT[proxy-port]'
    [[ ${OPT[domain]:-off} == off ]] && unset 'OPT[cert-method]'
    [[ ${OPT[sub-name]:-} == "${OPT[name]:-}" ]] && unset 'OPT[sub-name]'
    return 0
}

# ---------- panel: the same screens, applied through "tinybox set" ----------
# keep only the options whose value differs from where the screen started
wz_diff() {
    local k
    for k in "${!OPT[@]}"; do
        [[ $k == merge || $k == users ]] && continue
        if [[ -n ${OPT0[$k]+x} && ${OPT0[$k]} == "${OPT[$k]}" ]]; then unset "OPT[$k]"; fi
    done
    # options that only travel with another one
    if [[ -n ${OPT[tg-chat]+x} && -z ${OPT[tg-token]+x} && -n ${OPT0[tg-token]:-} ]]; then OPT[tg-token]=${OPT0[tg-token]}; fi
    if [[ -n ${OPT[tg-token]+x} && -z ${OPT[tg-chat]+x} ]]; then OPT[tg-chat]=${OPT0[tg-chat]:-}; fi
    if [[ -n ${OPT[unlock-services]+x} && ${OPT[unlock-dns]:-${OPT0[unlock-dns]:-off}} == off ]]; then unset 'OPT[unlock-services]'; fi
    if [[ -n ${OPT[domain]+x} && ${OPT[domain]} != off ]]; then OPT[cert-method]=${OPT[cert-method]:-${OPT0[cert-method]}}; fi
    return 0
}

panel_settings_run() { # STEP_FUNCTION...
    local f k
    OPT=(); OPT0=()
    WZ_CONTEXT=panel
    wz_load
    for k in "${!OPT[@]}"; do OPT0[$k]=${OPT[$k]}; done
    for f in "$@"; do "$f" || { ui_clear; return 0; }; done
    wz_diff
    ui_clear
    if [[ ${#OPT[@]} -eq 0 ]]; then info "$(t wz_no_changes)"; return 0; fi
    settings_to_args
    info "$(settings_cmdline)"
    confirm "$(t wz_apply_changes)" y || return 0
    ( cmd_set "${OPT_ARGS[@]}" ) || true
    cfg_load
}

cmd_config() { # [protocols|nodes|modules|sub|domain|all]
    needs_install
    [[ -t 0 ]] || die "$(t panel_needs_tty)"
    ui_prepare
    case ${1:-menu} in
        protocols) panel_settings_run wz_step_protocols wz_step_nodes ;;
        nodes) panel_settings_run wz_step_nodes ;;
        modules) panel_settings_run wz_step_modules ;;
        sub|subscription) panel_settings_run wz_step_sub ;;
        domain) panel_settings_run wz_step_domain ;;
        all) panel_settings_run wz_step_protocols wz_step_nodes wz_step_modules wz_step_sub wz_step_domain ;;
        menu) menu_config ;;
        *) die "usage: tinybox config [protocols|nodes|modules|sub|domain|all]" ;;
    esac
}

menu_config() {
    local sel
    while true; do
        sel=$(ui_menu "$(t m_config)" "$(t wz_panel_text)" protocols \
            protocols "$(t wz_protocols)" nodes "$(t wz_nodes)" modules "$(t wz_modules)" \
            sub "$(t wz_sub)" domain "$(t wz_domain)" all "$(t wz_all)" summary "$(t wz_summary)") || { ui_clear; return 0; }
        case $sel in
            summary) OPT=(); WZ_CONTEXT=panel; wz_load; ui_msg "$(t wz_summary)" "$(wz_summary_text)"$'\n'"$(settings_cmdline "tinybox set")" ;;
            *) cmd_config "$sel"; pause ;;
        esac
    done
}
