# shellcheck shell=bash
# TinyBox - protocol registry, secrets, ports and server config generation.

ALL_PROTOCOLS="reality hy2 tuic ss ws anytls"
SS_METHOD_DEFAULT=2022-blake3-aes-128-gcm
REALITY_SNI_CANDIDATES="www.microsoft.com learn.microsoft.com www.apple.com addons.mozilla.org www.nvidia.com www.amd.com www.cloudflare.com www.tesla.com dl.google.com www.lovelive-anime.jp www.yahoo.co.jp swdist.apple.com"
CDN_TLS_PORTS="2053 2083 2087 2096 8443"

proto_valid() { [[ " $ALL_PROTOCOLS " == *" $1 "* ]]; }

proto_alias() { # normalise user input
    case ${1,,} in
        reality|vless|vless-reality|vless_reality) echo reality ;;
        hy2|hysteria2|hysteria) echo hy2 ;;
        tuic|tuic5|tuicv5) echo tuic ;;
        ss|ss2022|shadowsocks|shadowsocks2022|ss-2022) echo ss ;;
        ws|vless-ws|cdn|ws-tls) echo ws ;;
        anytls|any-tls) echo anytls ;;
        *) echo "$1" ;;
    esac
}

proto_var() { # PROTO -> variable prefix
    case $1 in reality) echo REALITY ;; hy2) echo HY2 ;; tuic) echo TUIC ;; ss) echo SS ;; ws) echo WS ;; anytls) echo ANYTLS ;; esac
}

proto_label() {
    case $1 in
        reality) echo "VLESS-Reality-Vision" ;; hy2) echo "Hysteria2" ;; tuic) echo "TUIC v5" ;;
        ss) echo "Shadowsocks-2022" ;; ws) echo "VLESS-WS-TLS (CDN)" ;; anytls) echo "AnyTLS" ;;
    esac
}

proto_suffix() {
    case $1 in reality) echo Reality ;; hy2) echo Hy2 ;; tuic) echo TUIC ;; ss) echo SS2022 ;; ws) echo CDN ;; anytls) echo AnyTLS ;; esac
}

proto_transport() { case $1 in hy2|tuic) echo udp ;; *) echo tcp ;; esac; }
proto_transports() { case $1 in hy2|tuic) echo udp ;; ss) echo "tcp udp" ;; *) echo tcp ;; esac; }

proto_list_enabled() { printf '%s' "${PROTOCOLS:-}" | tr ',' ' '; }
proto_enabled() { [[ " $(proto_list_enabled) " == *" $1 "* ]]; }

proto_port() { local v; v="$(proto_var "$1")_PORT"; printf '%s' "${!v:-}"; }
proto_name() {
    local v; v="$(proto_var "$1")_NAME"
    printf '%s' "${!v:-$(node_prefix)-$(proto_suffix "$1")}"
}

node_prefix() {
    local p=${NODE_PREFIX:-}
    [[ -n $p ]] || p=$(hostname -s 2>/dev/null || hostname 2>/dev/null || echo TinyBox)
    sanitize_name "$p"
}

# port used by protocol X (any transport) other than PROTO itself
port_conflict() { # PORT TRANSPORT EXCEPT_PROTO
    local port=$1 tr=$2 except=$3 p
    for p in $(proto_list_enabled); do
        [[ $p == "$except" ]] && continue
        [[ $(proto_port "$p") == "$port" && " $(proto_transports "$p") " == *" $tr "* ]] && return 0
    done
    [[ $tr == tcp && ${SUB_PORT:-} == "$port" ]] && return 0
    return 1
}

port_usable() { # PORT PROTO -> free on the system for every transport the protocol needs
    local port=$1 proto=$2 tr
    for tr in $(proto_transports "$proto"); do
        port_conflict "$port" "$tr" "$proto" && return 1
        # UDP ports inside the Hysteria2 hopping range are redirected to Hysteria2
        if [[ $tr == udp && -n ${HY2_HOP:-} ]] && (( port >= ${HY2_HOP%-*} && port <= ${HY2_HOP#*-} )); then return 1; fi
        # a port our own running service holds is fine to keep
        if port_in_use "$port" "$tr" && [[ $(proto_port "$proto") != "$port" ]]; then return 1; fi
    done
    return 0
}

pick_port() { # PROTO
    local proto=$1 cand p i
    if [[ -n ${NAT_RANGE:-} ]]; then
        local lo=${NAT_RANGE%-*} hi=${NAT_RANGE#*-}
        for (( i = 0; i < 300; i++ )); do
            p=$(( lo + ( (RANDOM << 15 | RANDOM) % (hi - lo + 1) ) ))
            port_usable "$p" "$proto" && { printf '%s' "$p"; return 0; }
        done
        for (( p = lo; p <= hi; p++ )); do port_usable "$p" "$proto" && { printf '%s' "$p"; return 0; }; done
        return 1
    fi
    case $proto in
        reality|hy2) cand=443 ;;
        ws) cand=$CDN_TLS_PORTS ;;
        *) cand='' ;;
    esac
    for p in $cand; do port_usable "$p" "$proto" && { printf '%s' "$p"; return 0; }; done
    for (( i = 0; i < 300; i++ )); do
        p=$(( 20000 + ( (RANDOM << 15 | RANDOM) % 40000 ) ))
        port_usable "$p" "$proto" && { printf '%s' "$p"; return 0; }
    done
    return 1
}

# ---------- secrets ----------
# sni_probe DOMAIN -> "ms" when the site speaks TLS 1.3 + HTTP/2 from here, fails otherwise
sni_probe() {
    local d=$1 out ver tcon tls
    out=$(curl -so /dev/null --tlsv1.3 --http2 -m 6 -w '%{http_version} %{time_connect} %{time_appconnect}' "https://$d/" 2>/dev/null) || true
    read -r ver tcon tls <<<"$out"
    [[ ${ver:-} == 2 ]] || return 1
    awk -v a="${tls:-0}" -v b="${tcon:-0}" 'BEGIN{printf "%d", (a > 0 ? a : b) * 1000}'
}

# sni_rank [DOMAIN...] -> "ms domain" lines, best first (only usable sites)
sni_rank() {
    local d ms list=("$@")
    [[ ${#list[@]} -gt 0 ]] || read -r -a list <<<"$REALITY_SNI_CANDIDATES"
    for d in "${list[@]}"; do
        ms=$(sni_probe "$d") && printf '%s %s\n' "$ms" "$d"
    done | sort -n
}

reality_pick_sni() {
    local best cands=()
    have curl || { echo www.microsoft.com; return; }
    read -r -a cands <<<"$REALITY_SNI_CANDIDATES"
    best=$(sni_rank "${cands[@]}" | head -n1 | awk '{print $2}')
    echo "${best:-www.microsoft.com}"
}

ensure_self_cert() {
    local sni=${SELF_SNI:-bing.com} cnf
    mkdir -p "$TB_CERT_DIR"; chmod 700 "$TB_CERT_DIR"
    if [[ -s $TB_CERT_DIR/self.crt && -s $TB_CERT_DIR/self.key && ${SELF_SNI_DONE:-} == "$sni" ]]; then return 0; fi
    cnf=$(mktemp)
    printf '[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n[dn]\nCN=%s\n[ext]\nsubjectAltName=DNS:%s\nbasicConstraints=critical,CA:TRUE\nkeyUsage=critical,digitalSignature,keyCertSign\nextendedKeyUsage=serverAuth\n' "$sni" "$sni" >"$cnf"
    openssl ecparam -genkey -name prime256v1 -noout -out "$TB_CERT_DIR/self.key" 2>/dev/null \
        || die "openssl failed to create a key"
    openssl req -new -x509 -days 3650 -key "$TB_CERT_DIR/self.key" -out "$TB_CERT_DIR/self.crt" -config "$cnf" 2>/dev/null \
        || die "openssl failed to create a certificate"
    rm -f "$cnf"
    chmod 600 "$TB_CERT_DIR/self.key"
    cfg_set SELF_SNI "$sni"
    cfg_set SELF_SNI_DONE "$sni"
    cfg_set SELF_FP "$(openssl x509 -in "$TB_CERT_DIR/self.crt" -noout -fingerprint -sha256 | cut -d= -f2 | tr -d ':' | tr '[:upper:]' '[:lower:]')"
}

# certificate used by TLS-based UDP protocols and WS
cert_paths() { # echoes "CERT KEY"
    if [[ -n ${DOMAIN:-} && ${CERT_READY:-0} == 1 && -s ${DOMAIN_CERT:-/nonexistent} ]]; then
        printf '%s %s' "$DOMAIN_CERT" "$DOMAIN_KEY"
    else
        printf '%s %s' "$TB_CERT_DIR/self.crt" "$TB_CERT_DIR/self.key"
    fi
}
using_real_cert() { [[ $(cert_paths) != "$TB_CERT_DIR/self.crt"* ]]; }

ensure_secrets() {
    [[ -n ${UUID:-} ]] || cfg_set UUID "$(gen_uuid)"
    [[ -n ${SUB_TOKEN:-} ]] || cfg_set SUB_TOKEN "$(rand_hex 16)"
    ensure_self_cert
}

proto_init() { # PROTO [PORT]
    local p=$1 port=${2:-} kp v
    v=$(proto_var "$p")
    case $p in
        reality)
            if [[ -z ${REALITY_PRIVKEY:-} || -z ${REALITY_PUBKEY:-} ]]; then
                kp=$("$TB_SB" generate reality-keypair) || die "reality-keypair failed"
                cfg_set REALITY_PRIVKEY "$(printf '%s\n' "$kp" | awk -F': *' '/PrivateKey/{print $2}')"
                cfg_set REALITY_PUBKEY "$(printf '%s\n' "$kp" | awk -F': *' '/PublicKey/{print $2}')"
            fi
            [[ -n ${REALITY_SID:-} ]] || cfg_set REALITY_SID "$(rand_hex 8)"
            if [[ -z ${REALITY_SNI:-} ]]; then
                info "$(t sni_probe)"
                cfg_set REALITY_SNI "$(reality_pick_sni)"
            fi ;;
        hy2)
            [[ -n ${HY2_PASS:-} ]] || cfg_set HY2_PASS "$(rand_pass 18)"
            [[ -n ${HY2_OBFS:-} ]] || cfg_set HY2_OBFS "$(rand_pass 12)" ;;
        tuic)
            [[ -n ${TUIC_PASS:-} ]] || cfg_set TUIC_PASS "$(rand_pass 18)" ;;
        anytls)
            [[ -n ${ANYTLS_PASS:-} ]] || cfg_set ANYTLS_PASS "$(rand_pass 18)" ;;
        ss)
            [[ -n ${SS_METHOD:-} ]] || cfg_set SS_METHOD "$SS_METHOD_DEFAULT"
            if [[ -z ${SS_PASS:-} ]]; then
                if [[ $SS_METHOD == *256* || $SS_METHOD == *chacha20* ]]; then cfg_set SS_PASS "$(rand_b64 32)"
                else cfg_set SS_PASS "$(rand_b64 16)"; fi
            fi ;;
        ws)
            [[ -n ${DOMAIN:-} ]] || die "$(t ws_needs_domain)"
            [[ -n ${WS_PATH:-} ]] || cfg_set WS_PATH "/$(rand_hex 8)" ;;
    esac
    if [[ -n $port ]]; then
        is_port "$port" || die "invalid port: $port"
        port_usable "$port" "$p" || die "$(t port_busy "$port")"
        cfg_set "${v}_PORT" "$port"
    elif [[ -z $(proto_port "$p") ]]; then
        port=$(pick_port "$p") || die "$(t no_free_port)"
        cfg_set "${v}_PORT" "$port"
    fi
}

proto_add() { # PROTO [PORT]
    local p; p=$(proto_alias "$1")
    proto_valid "$p" || die "$(t unknown_proto "$1")"
    proto_init "$p" "${2:-}"
    if ! proto_enabled "$p"; then
        cfg_set PROTOCOLS "$(printf '%s %s' "$(proto_list_enabled)" "$p" | xargs | tr ' ' ',')"
    fi
}

proto_remove() {
    local p out='' x tr
    p=$(proto_alias "$1")
    proto_enabled "$p" || { warn "$(t proto_not_enabled "$p")"; return 0; }
    for x in $(proto_list_enabled); do [[ $x == "$p" ]] || out+="$x "; done
    [[ -n ${out// /} ]] || die "$(t last_proto)"
    proto_release "$p"
    cfg_set PROTOCOLS "$(printf '%s' "$out" | xargs | tr ' ' ',')"
}

# close firewall ports and forget the port of a protocol (no checks)
proto_release() {
    local p=$1 tr port
    port=$(proto_port "$p")
    if [[ -n $port ]]; then
        for tr in $(proto_transports "$p"); do fw_close "$port" "$tr"; done
    fi
    cfg_unset "$(proto_var "$p")_PORT"
}

proto_set_port() { # PROTO PORT
    local p old tr
    p=$(proto_alias "$1")
    proto_enabled "$p" || die "$(t proto_not_enabled "$p")"
    is_port "$2" || die "invalid port: $2"
    old=$(proto_port "$p")
    [[ $old == "$2" ]] && return 0
    port_usable "$2" "$p" || die "$(t port_busy "$2")"
    for tr in $(proto_transports "$p"); do fw_close "$old" "$tr"; done
    cfg_set "$(proto_var "$p")_PORT" "$2"
}

proto_rename() { # PROTO NAME
    local p name
    p=$(proto_alias "$1"); name=$(sanitize_name "$2")
    proto_valid "$p" || die "$(t unknown_proto "$1")"
    [[ -n $name ]] || die "empty name"
    cfg_set "$(proto_var "$p")_NAME" "$name"
}

# ---------- server config ----------
listen_addr() { [[ ${HAS_IPV6:-0} == 1 ]] && echo '::' || echo '0.0.0.0'; }

dns_json() {
    local d=${SERVER_DNS:-local} host path
    case $d in
        local|system|'') jq -nc '{servers:[{type:"local",tag:"dns"}]}' ;;
        https://*)
            host=${d#https://}; path=/${host#*/}; host=${host%%/*}
            [[ $path == "/$host" ]] && path=/dns-query
            if [[ $host =~ ^[0-9.]+$ || $host == *:* ]]; then
                jq -nc --arg h "$host" --arg p "$path" '{servers:[{type:"https",tag:"dns",server:$h,path:$p}]}'
            else
                jq -nc --arg h "$host" --arg p "$path" \
                    '{servers:[{type:"https",tag:"dns",server:$h,path:$p,domain_resolver:"bootstrap"},{type:"local",tag:"bootstrap"}]}'
            fi ;;
        tls://*)
            host=${d#tls://}
            jq -nc --arg h "$host" '{servers:[{type:"tls",tag:"dns",server:$h}]}' ;;
        *)
            jq -nc --arg h "$d" '{servers:[{type:"udp",tag:"dns",server:$h}]}' ;;
    esac
}

# users_for PROTO -> JSON array of {name, uuid, password} for the owner and every enabled user
users_for() {
    local p=$1 owner_pass=''
    case $p in hy2) owner_pass=$HY2_PASS ;; tuic) owner_pass=$TUIC_PASS ;; anytls) owner_pass=${ANYTLS_PASS:-} ;; esac
    jq -c --arg uuid "${UUID:-}" --arg pw "$owner_pass" \
        '[{name: "default", uuid: $uuid, password: $pw}] + [.users[]? | select(.enabled) | {name, uuid, password: .pass}]' \
        <<<"$(users_db)"
}

build_inbound() { # PROTO
    local p=$1 listen cert key users
    listen=$(listen_addr)
    read -r cert key <<<"$(cert_paths)"
    users=$(users_for "$p")
    local tpl="$TB_HOME/templates/singbox/$p.jq"
    case $p in
        reality) jq -nc --arg listen "$listen" --arg port "$REALITY_PORT" --argjson users "$users" --arg sni "$REALITY_SNI" \
                    --arg private_key "$REALITY_PRIVKEY" --arg short_id "$REALITY_SID" -f "$tpl" ;;
        hy2)     jq -nc --arg listen "$listen" --arg port "$HY2_PORT" --argjson users "$users" --arg obfs "$HY2_OBFS" \
                    --arg cert "$cert" --arg key "$key" -f "$tpl" ;;
        tuic)    jq -nc --arg listen "$listen" --arg port "$TUIC_PORT" --argjson users "$users" \
                    --arg cert "$cert" --arg key "$key" -f "$tpl" ;;
        ss)      jq -nc --arg listen "$listen" --arg port "$SS_PORT" --arg method "$SS_METHOD" --arg password "$SS_PASS" -f "$tpl" ;;
        ws)      jq -nc --arg listen "$listen" --arg port "$WS_PORT" --argjson users "$users" --arg path "$WS_PATH" \
                    --arg domain "$DOMAIN" --arg cert "$cert" --arg key "$key" -f "$tpl" ;;
        anytls)  jq -nc --arg listen "$listen" --arg port "$ANYTLS_PORT" --argjson users "$users" \
                    --arg cert "$cert" --arg key "$key" -f "$tpl" ;;
    esac
}

config_build() {
    local p inbounds='[]' tags='[]' rules logj tmp ib
    for p in $(proto_list_enabled); do
        ib=$(build_inbound "$p") || die "failed to render inbound $p"
        inbounds=$(jq -c --argjson i "$ib" '. + [$i]' <<<"$inbounds")
        tags=$(jq -c --arg t "$(jq -r .tag <<<"$ib")" '. + [$t]' <<<"$tags")
    done
    rules=$(jq -nc --argjson tags "$tags" '[{inbound:$tags, action:"sniff"}]')
    if [[ ${BLOCK_BT:-1} == 1 ]]; then rules=$(jq -c '. + [{protocol:"bittorrent", action:"reject"}]' <<<"$rules"); fi
    if [[ ${BLOCK_PRIVATE:-1} == 1 ]]; then rules=$(jq -c '. + [{ip_is_private:true, action:"reject"}]' <<<"$rules"); fi
    local outbounds='[]' endpoints='[]'
    # optional WARP endpoint for selected services
    if [[ ${WARP_ENABLED:-0} == 1 ]] && warp_ready; then
        endpoints=$(jq -c --argjson e "$(warp_endpoint_json)" '. + [$e]' <<<"$endpoints")
        rules=$(jq -c --argjson r "$(warp_rules_json)" '. + $r' <<<"$rules")
    fi
    # per-user accounting: each user leaves through its own marked direct outbound
    if acct_enabled; then
        outbounds=$(acct_outbounds_json)
        rules=$(jq -c --argjson r "$(acct_rules_json)" '. + $r' <<<"$rules")
    fi
    if [[ ${LOG_ENABLED:-0} == 1 ]]; then logj='{"level":"warn","timestamp":true}'; else logj='{"disabled":true}'; fi
    tmp=$(mktemp)
    jq -n --argjson log "$logj" --argjson dns "$(dns_json)" --argjson inbounds "$inbounds" --argjson rules "$rules" \
        --argjson outbounds "$outbounds" --argjson endpoints "$endpoints" \
        --arg strategy "${DNS_STRATEGY:-prefer_ipv4}" -f "$TB_HOME/templates/singbox/server.jq" >"$tmp" \
        || die "failed to render config"
    if [[ -f $TB_SB_CONF ]]; then cp -f "$TB_SB_CONF" "$TB_SB_CONF.prev"; fi
    install -m 600 "$tmp" "$TB_SB_CONF"; rm -f "$tmp"
    if [[ -x $TB_SB ]] && ! sb_check_config; then
        [[ -f $TB_SB_CONF.prev ]] && mv -f "$TB_SB_CONF.prev" "$TB_SB_CONF"
        die "$(t config_invalid)"
    fi
}

# rebuild everything derived from state and restart
apply_all() {
    config_build
    nft_apply
    sb_write_service
    fw_sync
    sub_generate
    core_restart || true
}

regen_keys() {
    local k
    for k in UUID REALITY_PRIVKEY REALITY_PUBKEY REALITY_SID HY2_PASS HY2_OBFS TUIC_PASS SS_PASS WS_PATH ANYTLS_PASS SELF_SNI_DONE; do
        cfg_unset "$k"
    done
    rm -f "$TB_CERT_DIR/self.crt" "$TB_CERT_DIR/self.key"
    ensure_secrets
    for k in $(proto_list_enabled); do proto_init "$k"; done
    ok "$(t keys_regenerated)"
}
