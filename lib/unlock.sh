# shellcheck shell=bash
# TinyBox - Reality target picker, streaming and chat service availability check and optional
# Cloudflare WARP routing for selected services (sing-box WireGuard endpoint, no extra process).

UA_BROWSER="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

# ---------- Reality target ----------
cmd_sni() {
    local sub=${1:-test} best line
    [[ $# -gt 0 ]] && shift
    case $sub in
        test|list)
            title "$(t sni_title)"
            info "$(t sni_testing)"
            printf '  %s %s\n' "$(pad "$(t sni_domain)" 26)" "$(t latency)"
            while IFS= read -r line; do
                [[ -n $line ]] || continue
                printf '  %s %s ms\n' "$(pad "${line#* }" 26)" "${line%% *}"
            done < <(sni_rank "$@")
            printf '\n  %s %s\n' "$(pad "$(t current)" 26)" "${REALITY_SNI:--}" ;;
        auto)
            proto_enabled reality || die "$(t proto_not_enabled reality)"
            info "$(t sni_testing)"
            best=$(sni_rank "$@" | head -n1 | awk '{print $2}')
            [[ -n $best ]] || die "$(t sni_none)"
            sni_apply "$best" ;;
        set)
            [[ -n ${1:-} ]] || die "usage: tinybox sni set DOMAIN"
            proto_enabled reality || die "$(t proto_not_enabled reality)"
            if ! sni_probe "$1" >/dev/null; then
                warn "$(t sni_unusable "$1")"
                confirm "$(t continue_anyway)" n || return 0
            fi
            sni_apply "$1" ;;
        *) die "usage: tinybox sni [test|auto|set DOMAIN] [DOMAIN...]" ;;
    esac
}

sni_apply() {
    if [[ $1 == "${REALITY_SNI:-}" ]]; then ok "$(t sni_kept "$1")"; return 0; fi
    cfg_set REALITY_SNI "$1"
    apply_all
    ok "$(t sni_set "$1")"
}

# ---------- service availability ----------
# _ck URL [curl args...] -> page body (empty on failure); honours UNLOCK_PROXY
_ck() {
    local url=$1; shift
    curl -sL -m 10 -A "$UA_BROWSER" ${UNLOCK_PROXY:+--proxy "$UNLOCK_PROXY"} "$@" "$url" 2>/dev/null || true
}
_ck_code() { # URL -> "HTTP_CODE FINAL_URL"
    curl -s -o /dev/null -m 10 -A "$UA_BROWSER" ${UNLOCK_PROXY:+--proxy "$UNLOCK_PROXY"} -w '%{http_code} %{redirect_url}' "$1" 2>/dev/null || echo "000 "
}

unlock_line() { # NAME STATUS(yes|no|partial|unknown) DETAIL
    local c
    case $2 in yes) c=$C_GREEN ;; no) c=$C_RED ;; *) c=$C_YELLOW ;; esac
    printf '  %s %b %s\n' "$(pad "$1" 16)" "$c$(pad "$(t "ul_$2")" 10)$C_RESET" "${3:-}"
}

unlock_check() {
    local body code a b loc region
    # IP information
    body=$(curl -s -m 10 ${UNLOCK_PROXY:+--proxy "$UNLOCK_PROXY"} https://ipinfo.io/json 2>/dev/null || true)
    if [[ -n $body ]]; then
        printf '  %s %s  %s  %s\n' "$(pad IP 16)" "$(jq -r '.ip // "-"' <<<"$body" 2>/dev/null)" \
            "$(jq -r '"\(.city // "-"), \(.country // "-")"' <<<"$body" 2>/dev/null)" "$(jq -r '.org // ""' <<<"$body" 2>/dev/null)"
    fi
    # ChatGPT / OpenAI
    loc=$(_ck https://chatgpt.com/cdn-cgi/trace | sed -n 's/^loc=//p' || true)
    body=$(_ck https://ios.chat.openai.com/)
    if [[ -z $loc ]]; then unlock_line ChatGPT unknown
    elif [[ $body == *unsupported_country* || $body == *"VPN"* || " CN HK MO RU BY IR KP CU SY " == *" $loc "* ]]; then unlock_line ChatGPT no "$loc"
    else unlock_line ChatGPT yes "$loc"; fi
    # Claude
    read -r code loc <<<"$(_ck_code https://claude.ai/)"
    if [[ $code == 000 ]]; then unlock_line Claude unknown
    elif [[ $loc == *unavailable* ]]; then unlock_line Claude no
    else unlock_line Claude yes; fi
    # Gemini: the API answers unsupported regions with a location error before checking the key
    body=$(_ck https://generativelanguage.googleapis.com/v1beta/models)
    if [[ -z $body ]]; then unlock_line Gemini unknown
    elif [[ $body == *"location is not supported"* ]]; then unlock_line Gemini no
    else unlock_line Gemini yes; fi
    # Netflix: an original title is available almost everywhere, a licensed one only with a full library
    a=$(_ck_code https://www.netflix.com/title/81280792); a=${a%% *}
    b=$(_ck_code https://www.netflix.com/title/70143836); b=${b%% *}
    region=$(_ck https://www.netflix.com/title/80018499 | grep -o '"requestCountry":{[^}]*"id":"[A-Z]*"' | head -n1 | grep -o '"id":"[A-Z]*"' | cut -d'"' -f4 || true)
    if [[ $a == 000 ]]; then unlock_line Netflix unknown
    elif [[ $b == 200 ]]; then unlock_line Netflix yes "$region"
    elif [[ $a == 200 ]]; then unlock_line Netflix partial "$(t ul_originals) $region"
    else unlock_line Netflix no; fi
    # Disney+
    read -r code loc <<<"$(_ck_code https://www.disneyplus.com/)"
    if [[ $code == 000 ]]; then unlock_line Disney+ unknown
    elif [[ $loc == *unavailable* || $loc == *preview* ]]; then unlock_line Disney+ no
    else unlock_line Disney+ yes "$(t ul_heuristic)"; fi
    # YouTube Premium
    body=$(_ck https://www.youtube.com/premium -H 'Accept-Language: en')
    region=$(grep -o '"INNERTUBE_CONTEXT_GL":"[A-Z]*"' <<<"$body" | head -n1 | cut -d'"' -f4 || true)
    if [[ -z $body ]]; then unlock_line YouTube unknown
    elif [[ $body == *"Premium is not available"* ]]; then unlock_line YouTube no "$region"
    else unlock_line YouTube yes "$region"; fi
    # TikTok
    region=$(_ck https://www.tiktok.com/ | grep -o '"region":"[A-Z]*"' | head -n1 | cut -d'"' -f4 || true)
    if [[ -n $region ]]; then unlock_line TikTok yes "$region"; else unlock_line TikTok unknown; fi
    return 0
}

cmd_unlock() {
    local via=${1:-}
    if [[ $via == --warp ]]; then
        warp_ready || die "$(t warp_not_ready)"
        title "$(t unlock_title) (WARP)"
        warp_temp_proxy unlock_check
    else
        title "$(t unlock_title)"
        unlock_check
    fi
    info "$(t unlock_note)"
}

# ---------- WARP ----------
warp_ready() { [[ -n ${WARP_PRIVKEY:-} && -n ${WARP_PEER_PUB:-} && -n ${WARP_V4:-} ]]; }

warp_register() {
    local kp priv pub resp cid
    kp=$("$TB_SB" generate wg-keypair) || die "wg-keypair failed"
    priv=$(awk -F': *' '/PrivateKey/{print $2}' <<<"$kp"); pub=$(awk -F': *' '/PublicKey/{print $2}' <<<"$kp")
    info "$(t warp_registering)"
    resp=$(curl -fsS -m 20 -X POST https://api.cloudflareclient.com/v0a2158/reg \
        -H 'CF-Client-Version: a-6.10-2158' -H 'Content-Type: application/json' -H 'User-Agent: okhttp/3.12.1' \
        -d "{\"key\":\"$pub\",\"install_id\":\"\",\"fcm_token\":\"\",\"tos\":\"$(date -u +%Y-%m-%dT%H:%M:%S.000Z)\",\"model\":\"PC\",\"serial_number\":\"\",\"locale\":\"en_US\"}" \
        2>/dev/null) || die "$(t warp_reg_failed)"
    jq -e '.config.peers[0].public_key' <<<"$resp" >/dev/null 2>&1 || die "$(t warp_reg_failed)"
    cid=$(jq -r '.config.client_id // ""' <<<"$resp")
    cfg_set WARP_PRIVKEY "$priv"
    cfg_set WARP_PEER_PUB "$(jq -r '.config.peers[0].public_key' <<<"$resp")"
    cfg_set WARP_V4 "$(jq -r '.config.interface.addresses.v4' <<<"$resp")"
    cfg_set WARP_V6 "$(jq -r '.config.interface.addresses.v6 // ""' <<<"$resp")"
    cfg_set WARP_ID "$(jq -r '.id // ""' <<<"$resp")"
    cfg_set WARP_RESERVED "$(printf '%s' "$cid" | base64 -d 2>/dev/null | od -An -tu1 | xargs | tr ' ' ',')"
    ok "$(t warp_registered)"
}

warp_endpoint_json() {
    local server=162.159.192.1
    [[ -z ${PUBLIC_V4:-} && -n ${PUBLIC_V6:-} ]] && server=2606:4700:d0::a29f:c001
    jq -nc --arg priv "$WARP_PRIVKEY" --arg peer "$WARP_PEER_PUB" --arg v4 "$WARP_V4" --arg v6 "${WARP_V6:-}" \
        --arg server "$server" --arg res "${WARP_RESERVED:-}" '
        {type: "wireguard", tag: "warp", system: false, mtu: 1280,
         address: ([$v4 + "/32"] + (if $v6 != "" then [$v6 + "/128"] else [] end)),
         private_key: $priv,
         peers: [{address: $server, port: 2408, public_key: $peer, allowed_ips: ["0.0.0.0/0", "::/0"]}
                 + (if $res != "" then {reserved: ($res | split(",") | map(tonumber))} else {} end)]}'
}

warp_rules_json() {
    local svc
    svc=$(printf '%s' "${WARP_SERVICES:-openai,claude,gemini}" | jq -Rc 'split(",") | map(select(length > 0))')
    jq -c --argjson s "$svc" --arg extra "${WARP_DOMAINS:-}" \
        '([.[$s[]] // empty] | add // []) + ($extra | split(",") | map(select(length > 0)))
         | if length > 0 then [{domain_suffix: unique, outbound: "warp"}] else [] end' \
        "$TB_HOME/templates/rules/services.json"
}

warp_services_valid() { # LIST
    local s known
    known=$(jq -r 'keys | join(" ")' "$TB_HOME/templates/rules/services.json")
    for s in ${1//,/ }; do [[ " $known " == *" $s "* ]] || die "$(t warp_bad_service "$s" "$known")"; done
}

# run FUNCTION with UNLOCK_PROXY pointing at a temporary sing-box that only exits through WARP
warp_temp_proxy() {
    local fn=$1 port cfg pid
    port=$(random_port tcp 40000 49999) || die "$(t no_free_port)"
    cfg=$(mktemp)
    jq -n --argjson ep "$(warp_endpoint_json)" --argjson port "$port" \
        '{log: {disabled: true}, inbounds: [{type: "mixed", listen: "127.0.0.1", listen_port: $port}],
          endpoints: [$ep], route: {final: "warp", default_domain_resolver: "local"},
          dns: {servers: [{type: "local", tag: "local"}]}}' >"$cfg"
    "$TB_SB" run -c "$cfg" >/dev/null 2>&1 &
    pid=$!
    # never leave the helper running, even when the check is interrupted
    # shellcheck disable=SC2064
    trap "kill $pid 2>/dev/null; rm -f '$cfg'" EXIT INT TERM
    sleep 3
    UNLOCK_PROXY="socks5h://127.0.0.1:$port" "$fn" || true
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    rm -f "$cfg"
    trap - EXIT INT TERM
}

cmd_warp() {
    local sub=${1:-status}
    case $sub in
        on)
            [[ -n ${2:-} ]] && { warp_services_valid "$2"; cfg_set WARP_SERVICES "$2"; }
            warp_ready || warp_register
            cfg_set WARP_ENABLED 1
            apply_all
            ok "$(t warp_on "${WARP_SERVICES:-openai,claude,gemini}")" ;;
        off) cfg_set WARP_ENABLED 0; apply_all; ok "$(t warp_off)" ;;
        services)
            [[ -n ${2:-} ]] || die "usage: tinybox warp services openai,claude,gemini,netflix,disney,youtube,tiktok,spotify"
            warp_services_valid "$2"; cfg_set WARP_SERVICES "$2"
            [[ ${WARP_ENABLED:-0} == 1 ]] && apply_all
            ok "$(t saved)" ;;
        domains)
            cfg_set WARP_DOMAINS "${2:-}"
            [[ ${WARP_ENABLED:-0} == 1 ]] && apply_all
            ok "$(t saved)" ;;
        reset) cfg_unset WARP_PRIVKEY; warp_register; [[ ${WARP_ENABLED:-0} == 1 ]] && apply_all; true ;;
        status|'')
            title "WARP"
            printf '  %s %s\n' "$(pad "$(t state)" 14)" "$([[ ${WARP_ENABLED:-0} == 1 ]] && echo on || echo off)"
            printf '  %s %s\n' "$(pad "$(t warp_account)" 14)" "$(warp_ready && echo "${WARP_V4:-}" || echo -)"
            printf '  %s %s\n' "$(pad "$(t warp_services)" 14)" "${WARP_SERVICES:-openai,claude,gemini}"
            printf '  %s %s\n' "$(pad "$(t warp_domains)" 14)" "${WARP_DOMAINS:--}"
            printf '  %s %s\n' "$(pad "$(t warp_known)" 14)" "$(jq -r 'keys | join(",")' "$TB_HOME/templates/rules/services.json")" ;;
        *) die "usage: tinybox warp on [SERVICES] | off | services LIST | domains LIST | reset | status" ;;
    esac
}

menu_tools() {
    local v
    while true; do
        printf '\n  1) %s\n  2) %s\n  3) %s\n  4) %s\n  5) %s\n  6) %s\n  7) %s\n  8) %s\n  9) %s\n  0) %s\n' \
            "$(t tm_sni_test)" "$(t tm_sni_auto)" "$(t tm_unlock)" "$(t tm_warp)" "$(t tm_hop)" \
            "$(t tm_merge)" "$(t tm_snapshot)" "$(t tm_sub_allow)" "$(t tm_traffic_toggle)" "$(t back)"
        case $(ask "$(t choose)" 0) in
            1) cmd_sni test; pause ;;
            2) ( cmd_sni auto ) || true; cfg_load; pause ;;
            3) cmd_unlock; warp_ready && confirm "$(t ask_unlock_warp)" n && cmd_unlock --warp; pause ;;
            4) cmd_warp status
               printf '  1) %s  2) %s  3) %s\n' "$(t enable)" "$(t disable)" "$(t warp_services)"
               case $(ask "$(t choose)" 0) in
                   1) ( cmd_warp on "$(ask "$(t warp_services)" "${WARP_SERVICES:-openai,claude,gemini}")" ) || true ;;
                   2) ( cmd_warp off ) || true ;;
                   3) ( cmd_warp services "$(ask "$(t warp_services)" "${WARP_SERVICES:-openai,claude,gemini}")" ) || true ;;
               esac
               cfg_load; pause ;;
            5) v=$(ask "$(t ask_hop_range)" "${HY2_HOP:-20000-20999}")
               ( hop_set "$v" ) || true; cfg_load; pause ;;
            6) menu_merge ;;
            7) menu_snapshot ;;
            8) v=$(ask "$(t ask_sub_allow)" "${SUB_ALLOW:-off}")
               ( cmd_sub_allow "$v" ) || true; cfg_load; pause ;;
            9) if [[ ${TRAFFIC_ACCT:-on} == off ]]; then ( cmd_traffic on ) || true; else ( cmd_traffic off ) || true; fi
               cfg_load; pause ;;
            *) return 0 ;;
        esac
    done
}

# restrict the subscription server to client networks (busybox httpd only)
cmd_sub_allow() { # CIDR,CIDR | off
    local v=${1:-}
    if [[ -z $v || $v == off ]]; then cfg_unset SUB_ALLOW
    else
        local c
        for c in ${v//,/ }; do [[ $c =~ ^[0-9.]+(/[0-9]+)?$ ]] || die "$(t bad_cidr "$c")"; done
        cfg_set SUB_ALLOW "$v"
        [[ ${SUB_BACKEND:-} == busybox ]] || warn "$(t sub_allow_busybox)"
    fi
    sub_server_setup
    ok "$(t saved)"
}
