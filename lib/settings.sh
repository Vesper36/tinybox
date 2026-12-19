# shellcheck shell=bash
# TinyBox - every install / configuration choice as a CLI option.
#
# Options are parsed into the associative array OPT (key = option name without "--"; per-protocol
# values use "port:PROTO" and "name:PROTO"). The same parser serves "tinybox install", "tinybox set"
# and the wizard, so a custom installation can always be repeated with a single command line.

declare -A OPT=()

# options that take a value
OPT_VALUED=" protocols name dns sni nat-range host low-mem hop ss-method ws-path ws-cdn vmess-tls vmess-path
 vmess-host vmess-cdn argo argo-token argo-domain argo-cdn users traffic watchdog tg tg-token tg-chat warp
 unlock-dns unlock-services block-bt block-private sub-allow sub-mode sub-name sub-port domain cert-method
 cf-token cf-account email reverse-proxy proxy-port hy2-obfs "
# options that may be followed by on|off (alone they mean on)
OPT_SWITCH=" optimize log redirect "
# keys in the order they are printed back as a command line
OPT_ORDER="protocols name sni hy2-obfs hop ss-method ws-path ws-cdn vmess-tls vmess-path vmess-host vmess-cdn argo
 argo-token argo-domain argo-cdn optimize users traffic watchdog tg tg-token tg-chat warp unlock-dns unlock-services
 block-bt block-private low-mem log sub-allow sub-mode sub-name sub-port domain cert-method cf-token cf-account
 email redirect reverse-proxy proxy-port dns host nat-range"

onoff_word() { # on|off|1|0|yes|no|true|false -> on|off
    case ${1,,} in on|1|yes|true|y) echo on ;; off|0|no|false|n) echo off ;; *) return 1 ;; esac
}

settings_reset() { OPT=(); }

settings_parse() {
    local f v k
    while [[ $# -gt 0 ]]; do
        f=$1
        if [[ $f == --*=* ]]; then v=${f#*=}; f=${f%%=*}; shift; set -- "$f" "$v" "$@"; fi
        k=${f#--}
        case $f in
            --custom) OPT[mode]=custom ;;
            --quick) OPT[mode]=quick ;;
            --yes|-y) TB_YES=1 ;;
            --regen) OPT[regen]=1 ;;
            --no-optimize) OPT[optimize]=off ;;
            --no-traffic) OPT[traffic]=off ;;
            --protocols|-p) k=protocols ;&
            --*)
                [[ $f == -p ]] && k=protocols
                if [[ $k == port || $k == node-name ]]; then
                    v=${2-}; [[ $v == *=* ]] || die "$(t opt_needs_kv "$f")"
                    local p; p=$(proto_alias "${v%%=*}")
                    proto_valid "$p" || die "$(t unknown_proto "${v%%=*}")"
                    if [[ $k == port ]]; then OPT[port:$p]=${v#*=}; else OPT[name:$p]=${v#*=}; fi
                    shift
                elif [[ $k == merge ]]; then
                    [[ -n ${2-} ]] || die "$(t opt_needs_value "$f")"
                    OPT[merge]+="${2}"$'\n'; shift
                elif [[ " ${OPT_SWITCH//$'\n'/ } " == *" $k "* ]]; then
                    if [[ -n ${2-} ]] && v=$(onoff_word "$2"); then OPT[$k]=$v; shift; else OPT[$k]=on; fi
                elif [[ " ${OPT_VALUED//$'\n'/ } " == *" $k "* ]]; then
                    [[ $# -ge 2 ]] || die "$(t opt_needs_value "$f")"
                    OPT[$k]=$2; shift
                else
                    die "unknown option: $f"
                fi ;;
            *) die "unknown option: $f" ;;
        esac
        shift
    done
    settings_validate
}

# reject bad values before anything changes
settings_validate() {
    local k v p x
    if [[ -n ${OPT[protocols]:-} ]]; then
        x=''
        for p in ${OPT[protocols]//,/ }; do
            p=$(proto_alias "$p"); proto_valid "$p" || die "$(t unknown_proto "$p")"
            [[ " $x " == *" $p "* ]] || x+="$p "
        done
        [[ -n $x ]] || die "$(t no_proto)"
        OPT[protocols]=$(printf '%s' "$x" | xargs | tr ' ' ',')
    fi
    for k in "${!OPT[@]}"; do
        v=${OPT[$k]}
        case $k in
            port:*) [[ $v == auto || $v == random ]] || is_port "$v" || die "invalid port: $v" ;;
            name:*) [[ -n $(sanitize_name "$v") ]] || die "empty name" ;;
            hy2-obfs|traffic|watchdog|block-bt|block-private|vmess-tls|reverse-proxy|optimize|log|redirect)
                OPT[$k]=$(onoff_word "$v") || die "$(t opt_bad_value "--$k" "$v" "on|off")" ;;
            low-mem) [[ $v =~ ^(auto|on|off)$ ]] || die "$(t opt_bad_value --low-mem "$v" "auto|on|off")" ;;
            sub-mode) [[ $v =~ ^(aggregated|separate|both)$ ]] || die "$(t opt_bad_value --sub-mode "$v" "aggregated|separate|both")" ;;
            sub-port) [[ $v == random ]] || is_port "$v" || die "$(t opt_bad_value --sub-port "$v" "PORT|random")" ;;
            proxy-port) is_port "$v" || die "$(t opt_bad_value --proxy-port "$v" PORT)" ;;
            argo) [[ $v =~ ^(temp|fixed)$ ]] || die "$(t opt_bad_value --argo "$v" "temp|fixed")" ;;
            ss-method) [[ $v =~ ^(2022-blake3-aes-128-gcm|2022-blake3-aes-256-gcm|2022-blake3-chacha20-poly1305)$ ]] \
                           || die "$(t opt_bad_value --ss-method "$v" "2022-blake3-aes-128-gcm|2022-blake3-aes-256-gcm|2022-blake3-chacha20-poly1305")" ;;
            cert-method) [[ $v =~ ^(http|cloudflare|caddy)$ ]] || die "$(t opt_bad_value --cert-method "$v" "http|cloudflare|caddy")" ;;
            hop) [[ $v == off || $v =~ ^[0-9]+-[0-9]+$ ]] || die "$(t hop_bad_range)" ;;
            nat-range) [[ $v == off || $v =~ ^[0-9]+-[0-9]+$ ]] || die "--nat-range expects START-END" ;;
            ws-path|vmess-path) [[ $v =~ ^/?[A-Za-z0-9._~-]+(/[A-Za-z0-9._~-]+)*$ ]] || die "$(t opt_bad_value "--$k" "$v" "/path")"
                                [[ $v == /* ]] || OPT[$k]="/$v" ;;
            domain) [[ $v == off || ${v,,} =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]] || die "$(t bad_domain "$v")" ;;
            argo-domain) [[ -z $v || ${v,,} =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]] || die "$(t bad_domain "$v")" ;;
            users) for x in ${v//,/ }; do user_valid_name "$x" || die "$(t bad_user_name "$x")"; done ;;
            warp) [[ $v == off || $v == on ]] || warp_services_valid "$v" ;;
            unlock-services) warp_services_valid "$v" ;;
            sub-allow) [[ $v == off ]] || for x in ${v//,/ }; do is_cidr4 "$x" || die "$(t bad_cidr "$x")"; done ;;
            tg) [[ $v == off ]] || die "$(t opt_bad_value --tg "$v" "off")" ;;
            tg-token) [[ $v =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]] || die "$(t tg_bad_token)" ;;
            sni) [[ $v == auto || $v =~ $RE_HOST ]] || die "$(t bad_domain "$v")" ;;
            ws-cdn|vmess-host|vmess-cdn|argo-cdn) [[ $v == off ]] || is_host "$v" || die "$(t opt_bad_value "--$k" "$v" "HOST|IP|off")" ;;
            host) [[ $v == auto ]] || is_host "$v" || die "$(t opt_bad_value --host "$v" "HOST|IP|auto")" ;;
            dns) cfg_valid SERVER_DNS "$v" || die "$(t opt_bad_value --dns "$v" "local|IP|https://HOST/PATH|tls://HOST")" ;;
            unlock-dns) [[ $v == off ]] || cfg_valid UNLOCK_DNS "$v" || die "$(t opt_bad_value --unlock-dns "$v" "IP|https://HOST/PATH|off")" ;;
            email) cfg_valid ACME_EMAIL "$v" || die "$(t opt_bad_value --email "$v" "user@example.com")" ;;
            cf-token|cf-account) cfg_valid CF_TOKEN "$v" || die "$(t opt_bad_value "--$k" "***" "[A-Za-z0-9_-]")" ;;
            argo-token) [[ $v == off ]] || cfg_valid ARGO_TOKEN "$v" || die "$(t opt_bad_value --argo-token "***" "TOKEN")" ;;
            tg-chat) cfg_valid TG_CHAT "$v" || die "$(t opt_bad_value --tg-chat "$v" "CHAT_ID|@channel")" ;;
            merge) ;;
            *) [[ $v != *[[:cntrl:]]* ]] || die "$(t opt_bad_value "--${k#*:}" "?" "text")" ;;
        esac
    done
    return 0
}

# OPT -> command line (array OPT_ARGS), the same options "tinybox install" and "tinybox set" accept
settings_to_args() {
    local k p
    OPT_ARGS=()
    for k in $OPT_ORDER; do
        [[ -n ${OPT[$k]+x} ]] || continue
        OPT_ARGS+=("--$k" "${OPT[$k]}")
    done
    for p in $PROTO_ORDER; do
        [[ -n ${OPT[name:$p]+x} ]] && OPT_ARGS+=(--node-name "$p=${OPT[name:$p]}")
        [[ -n ${OPT[port:$p]+x} ]] && OPT_ARGS+=(--port "$p=${OPT[port:$p]}")
    done
    if [[ -n ${OPT[merge]:-} ]]; then
        while IFS= read -r k; do [[ -n $k ]] && OPT_ARGS+=(--merge "$k"); done <<<"${OPT[merge]}"
    fi
    return 0
}

# printable command line with secrets masked
settings_cmdline() { # [base command]
    local a out=${1:-tinybox set} mask=0
    settings_to_args
    for a in "${OPT_ARGS[@]}"; do
        if [[ $mask == 1 ]]; then out+=" ***"; mask=0; continue; fi
        [[ $a == --cf-token || $a == --tg-token || $a == --argo-token ]] && mask=1
        if [[ $a =~ ^[A-Za-z0-9_./:=,@-]+$ ]]; then out+=" $a"; else out+=" '${a//\'/\'\\\'\'}'"; fi
    done
    printf '%s\n' "$out"
}

# ---------- applying ----------
has_opt() { [[ -n ${OPT[$1]+x} ]]; }
cfg_onoff() { # KEY on|off  -> 1|0
    if [[ $2 == on ]]; then cfg_set "$1" 1; else cfg_set "$1" 0; fi
}
cfg_or_unset() { # KEY VALUE ; "off" or empty removes the key
    if [[ -z $2 || $2 == off ]]; then cfg_unset "$1"; else cfg_set "$1" "$2"; fi
}

# plain configuration values (no network, no services)
settings_apply_config() {
    local v
    has_opt name && cfg_set NODE_PREFIX "$(sanitize_name "${OPT[name]}")"
    has_opt dns && cfg_set SERVER_DNS "${OPT[dns]}"
    has_opt low-mem && cfg_set LOW_MEM "${OPT[low-mem]}"
    has_opt block-bt && cfg_onoff BLOCK_BT "${OPT[block-bt]}"
    has_opt block-private && cfg_onoff BLOCK_PRIVATE "${OPT[block-private]}"
    has_opt log && cfg_onoff LOG_ENABLED "${OPT[log]}"
    has_opt traffic && cfg_set TRAFFIC_ACCT "${OPT[traffic]}"
    has_opt watchdog && cfg_set WATCHDOG "${OPT[watchdog]}"
    has_opt sub-allow && cfg_or_unset SUB_ALLOW "${OPT[sub-allow]}"
    has_opt unlock-dns && cfg_or_unset UNLOCK_DNS "${OPT[unlock-dns]}"
    has_opt unlock-services && cfg_set UNLOCK_SERVICES "${OPT[unlock-services]}"
    has_opt sub-mode && cfg_set SUB_MODE "${OPT[sub-mode]}"
    has_opt sub-name && cfg_or_unset SUB_NAME "$(sanitize_name "${OPT[sub-name]}")"
    has_opt hy2-obfs && cfg_onoff HY2_OBFS_ON "${OPT[hy2-obfs]}"
    if has_opt ss-method && [[ ${OPT[ss-method]} != "${SS_METHOD:-}" ]]; then
        # a new method needs a key of its own length
        cfg_set SS_METHOD "${OPT[ss-method]}"; cfg_unset SS_PASS
        proto_enabled ss && proto_init ss
    fi
    has_opt ws-path && cfg_set WS_PATH "${OPT[ws-path]}"
    has_opt ws-cdn && cfg_or_unset WS_CDN_ADDR "$(host_bare "${OPT[ws-cdn]}")"
    has_opt vmess-tls && cfg_onoff VMESS_TLS "${OPT[vmess-tls]}"
    has_opt vmess-path && cfg_set VMESS_PATH "${OPT[vmess-path]}"
    has_opt vmess-host && cfg_or_unset VMESS_HOST "$(host_bare "${OPT[vmess-host]}")"
    has_opt vmess-cdn && cfg_or_unset VMESS_CDN_ADDR "$(host_bare "${OPT[vmess-cdn]}")"
    has_opt argo && cfg_set ARGO_MODE "${OPT[argo]}"
    has_opt argo-token && cfg_or_unset ARGO_TOKEN "${OPT[argo-token]}"
    has_opt argo-domain && cfg_or_unset ARGO_DOMAIN "${OPT[argo-domain],,}"
    has_opt argo-cdn && cfg_or_unset ARGO_CDN_ADDR "$(host_bare "${OPT[argo-cdn]}")"
    has_opt host && { if [[ ${OPT[host]} == auto ]]; then cfg_unset PUBLIC_HOST; else cfg_set PUBLIC_HOST "$(link_host_norm "${OPT[host]}")"; fi; }
    has_opt nat-range && cfg_or_unset NAT_RANGE "${OPT[nat-range]}"
    has_opt reverse-proxy && cfg_onoff REVERSE_PROXY "${OPT[reverse-proxy]}"
    has_opt proxy-port && cfg_set PROXY_PORT "${OPT[proxy-port]}"
    has_opt cf-token && cfg_set CF_TOKEN "${OPT[cf-token]}"
    has_opt cf-account && cfg_set CF_ACCOUNT_ID "${OPT[cf-account]}"
    has_opt email && cfg_set ACME_EMAIL "${OPT[email]}"
    has_opt redirect && cfg_onoff DOMAIN_REDIRECT "${OPT[redirect]}"
    if has_opt tg && [[ ${OPT[tg]} == off ]]; then cfg_unset TG_TOKEN; cfg_unset TG_CHAT; fi
    if has_opt tg-token; then
        v=${OPT[tg-chat]:-${TG_CHAT:-}}
        [[ -n $v ]] || die "$(t opt_needs_value --tg-chat)"
        cfg_set TG_TOKEN "${OPT[tg-token]}"; cfg_set TG_CHAT "$v"
        [[ -n ${TG_EVENTS:-} ]] || cfg_set TG_EVENTS "$TG_EVENTS_DEFAULT"
    elif has_opt tg-chat; then cfg_set TG_CHAT "${OPT[tg-chat]}"
    fi
    if has_opt warp; then
        case ${OPT[warp]} in
            off) cfg_set WARP_ENABLED 0 ;;
            on) cfg_set WARP_ENABLED 1 ;;
            *) cfg_set WARP_SERVICES "${OPT[warp]}"; cfg_set WARP_ENABLED 1 ;;
        esac
    fi
    if has_opt sni; then
        if [[ ${OPT[sni]} == auto ]]; then
            cfg_unset REALITY_SNI
            proto_enabled reality && { info "$(t sni_probe)"; cfg_set REALITY_SNI "$(reality_pick_sni)"; }
        else
            cfg_set REALITY_SNI "${OPT[sni]}"
        fi
    fi
    return 0
}

# the reverse proxy may not take a port another node uses
rp_port_check() {
    rp_on || return 0
    local p port; port=$(rp_port)
    for p in $(proto_list_enabled); do
        proto_exposed "$p" || continue
        [[ " $(proto_transports "$p") " == *" tcp "* && $(proto_port "$p") == "$port" ]] && die "$(t rp_port_conflict "$port" "$(proto_label "$p")")"
    done
    if port_in_use "$port" tcp && [[ ${SUB_BACKEND:-} != caddy ]]; then die "$(t port_busy "$port")"; fi
    return 0
}

proto_needs_cert() { [[ $1 == ws ]] || [[ $1 == vmess && ${VMESS_TLS:-0} == 1 ]]; }

# enable / disable protocols, set ports and names.
# With "defer", protocols that need a certificate not issued yet are returned in DEFERRED_PROTOS.
settings_apply_protocols() { # [defer]
    local defer=${1:-} list p want=() name
    DEFERRED_PROTOS=''
    list=${OPT[protocols]:-${PROTOCOLS:-}}
    for p in ${list//,/ }; do
        p=$(proto_alias "$p")
        if proto_needs_cert "$p" && ! cert_ready; then
            if [[ -n $defer ]]; then DEFERRED_PROTOS+="$p "; continue; fi
            if [[ $p == ws ]]; then warn "$(t ws_needs_domain)"; else warn "$(t vmess_tls_needs_domain)"; fi
            continue
        fi
        want+=("$p")
    done
    [[ ${#want[@]} -gt 0 || -n $DEFERRED_PROTOS ]] || die "$(t no_proto)"
    for p in $(proto_list_enabled); do
        [[ " ${want[*]} " == *" $p "* ]] || proto_release "$p"
    done
    for p in "${want[@]}"; do
        proto_init "$p" "${OPT[port:$p]:-}"
    done
    if [[ ${#want[@]} -gt 0 ]]; then cfg_set PROTOCOLS "$(IFS=,; printf '%s' "${want[*]}")"; fi
    for p in $PROTO_ORDER; do
        has_opt "name:$p" || continue
        name=$(sanitize_name "${OPT[name:$p]}")
        if [[ $name == "$(node_prefix)-$(proto_suffix "$p")" ]]; then cfg_unset "$(proto_var "$p")_NAME"
        else cfg_set "$(proto_var "$p")_NAME" "$name"; fi
    done
    if has_opt hop; then
        if [[ ${OPT[hop]} == off ]]; then cfg_unset HY2_HOP
        elif proto_enabled hy2; then hop_validate "${OPT[hop]}"; cfg_set HY2_HOP "${OPT[hop]}"
        fi
    fi
    rp_port_check
}

hop_validate() { # START-END
    local lo=${1%-*} hi=${1#*-}
    nft_usable || die "$(t hop_needs_nft)"
    if ! is_port "$lo" || ! is_port "$hi" || (( lo >= hi || hi - lo > 20000 )); then die "$(t hop_bad_range)"; fi
    (( HY2_PORT < lo || HY2_PORT > hi )) || die "$(t hop_overlap "$HY2_PORT")"
}

settings_apply_sub_port() {
    has_opt sub-port || return 0
    local v=${OPT[sub-port]}
    if [[ $v == random ]]; then
        v=$(random_port tcp 50000 65000) || die "$(t no_free_port)"
    elif [[ $v != "${SUB_PORT:-}" ]]; then
        port_conflict "$v" tcp _sub && [[ $v != "$(rp_port)" ]] && die "$(t port_busy "$v")"
        port_in_use "$v" tcp && die "$(t port_busy "$v")"
    fi
    cfg_set SUB_PORT "$v"
}

# domain and certificate; returns after the certificate is ready (or the domain was removed)
settings_apply_domain() {
    has_opt domain || return 0
    local d=${OPT[domain],,}
    if [[ $d == off ]]; then
        [[ -n ${DOMAIN:-} ]] && domain_remove
        return 0
    fi
    if [[ $d == "${DOMAIN:-}" ]] && cert_ready; then return 0; fi
    domain_setup "$d" "${OPT[cert-method]:-${CERT_METHOD:-http}}" || die "$(t cert_fail)"
}

# steps that talk to the network or create accounts; failures here stop "tinybox set"
settings_apply_extras() {
    local n url prefix
    if has_opt users; then
        for n in ${OPT[users]//,/ }; do user_exists "$n" || user_create "$n" >/dev/null; done
    fi
    if [[ ${WARP_ENABLED:-0} == 1 ]] && ! warp_ready; then warp_register; fi
    if has_opt tg-token; then
        if tg_send "[TinyBox $(node_prefix)] $(t tg_hello)"; then ok "$(t tg_ok)"; else warn "$(t tg_fail)"; fi
    fi
    if [[ -n ${OPT[merge]:-} ]]; then
        while IFS= read -r url; do
            [[ -n $url ]] || continue
            prefix=''
            if [[ $url =~ ^([A-Za-z0-9_-]+)=(https?://.*)$ ]]; then prefix=${BASH_REMATCH[1]}; url=${BASH_REMATCH[2]}; fi
            awk -v b="$(merge_base "$url")" '$1 == b {f = 1} END {exit !f}' "$(merge_file)" 2>/dev/null && continue
            merge_add "$url" ${prefix:+--prefix "$prefix"}
        done <<<"${OPT[merge]}"
    fi
    if has_opt optimize; then
        if [[ ${OPT[optimize]} == on && ${OPTIMIZED:-0} != 1 ]]; then opt_apply
        elif [[ ${OPT[optimize]} == off && ${OPTIMIZED:-0} == 1 ]]; then opt_revert; fi
    fi
    return 0
}

# rebuild everything from the stored configuration
rebuild_all() {
    apply_all
    sub_server_setup
}

# tinybox set [options]: change settings after installation; snapshot first, roll back on failure
cmd_set() {
    settings_reset
    settings_parse "$@"
    [[ ${#OPT[@]} -gt 0 ]] || die "usage: tinybox set OPTION VALUE ... (see tinybox help)"
    local snap
    snap=$(snapshot_create pre-set) || die "$(t snap_fail)"
    if ( settings_set_apply ) && svc_active "$SVC_CORE"; then
        cfg_load
        ok "$(t settings_applied)"
        show_nodes
    else
        err "$(t settings_rollback)"
        snapshot_restore "$snap" >/dev/null
        cfg_load
        ( rebuild_all ) >/dev/null 2>&1 || true
        return 1
    fi
}

settings_set_apply() {
    settings_apply_config
    settings_apply_domain
    settings_apply_protocols ''
    settings_apply_sub_port
    settings_apply_extras
    rebuild_all
    sb_check_config
}
