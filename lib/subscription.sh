# shellcheck shell=bash
# TinyBox - share links, subscription files (base64 / mihomo / sing-box) and the static server.

# ---------- per-node data ----------
# TLS parameters clients use for hy2/tuic
udp_tls_sni() { if using_real_cert; then printf '%s' "$DOMAIN"; else printf '%s' "${SELF_SNI:-bing.com}"; fi; }
udp_tls_insecure() { if using_real_cert; then echo 0; else echo 1; fi; }

node_link() { # PROTO
    local p=$1 host name sni ins
    host=$(link_host); name=$(urlencode "$(proto_name "$p")")
    sni=$(udp_tls_sni); ins=$(udp_tls_insecure)
    case $p in
        reality)
            printf 'vless://%s@%s:%s?encryption=none&flow=xtls-rprx-vision&security=reality&sni=%s&fp=chrome&pbk=%s&sid=%s&type=tcp&headerType=none#%s\n' \
                "$UUID" "$host" "$REALITY_PORT" "$REALITY_SNI" "$REALITY_PUBKEY" "$REALITY_SID" "$name" ;;
        hy2)
            local pin=''
            [[ $ins == 1 ]] && pin="&pinSHA256=${SELF_FP}"
            printf 'hysteria2://%s@%s:%s/?sni=%s&obfs=salamander&obfs-password=%s&insecure=%s%s#%s\n' \
                "$(urlencode "$HY2_PASS")" "$host" "$HY2_PORT" "$sni" "$(urlencode "$HY2_OBFS")" "$ins" "$pin" "$name" ;;
        tuic)
            printf 'tuic://%s:%s@%s:%s?sni=%s&alpn=h3&congestion_control=bbr&udp_relay_mode=native&allow_insecure=%s#%s\n' \
                "$UUID" "$(urlencode "$TUIC_PASS")" "$host" "$TUIC_PORT" "$sni" "$ins" "$name" ;;
        ss)
            printf 'ss://%s:%s@%s:%s#%s\n' "$SS_METHOD" "$(urlencode "$SS_PASS")" "$host" "$SS_PORT" "$name" ;;
        ws)
            local addr=${WS_CDN_ADDR:-$DOMAIN}
            [[ $addr == *:* ]] && addr="[$addr]"
            printf 'vless://%s@%s:%s?encryption=none&security=tls&sni=%s&fp=chrome&type=ws&host=%s&path=%s#%s\n' \
                "$UUID" "$addr" "$WS_PORT" "$DOMAIN" "$DOMAIN" "$(urlencode "${WS_PATH}?ed=2048")" "$name" ;;
    esac
}

all_links() { local p; for p in $(proto_list_enabled); do node_link "$p"; done; }

# ---------- mihomo / Clash Meta ----------
yq_str() { printf '"%s"' "${1//\"/\\\"}"; }

clash_proxy() { # PROTO
    local p=$1 name server sni ins
    name=$(yq_str "$(proto_name "$p")"); server=$(plain_host)
    sni=$(udp_tls_sni); ins=$(udp_tls_insecure)
    case $p in
        reality) cat <<EOF
  - name: $name
    type: vless
    server: $server
    port: $REALITY_PORT
    uuid: $UUID
    network: tcp
    udp: true
    tls: true
    flow: xtls-rprx-vision
    servername: $REALITY_SNI
    client-fingerprint: chrome
    reality-opts:
      public-key: $REALITY_PUBKEY
      short-id: $REALITY_SID
EOF
        ;;
        hy2) cat <<EOF
  - name: $name
    type: hysteria2
    server: $server
    port: $HY2_PORT
    password: $(yq_str "$HY2_PASS")
    sni: $sni
    alpn: [h3]
    obfs: salamander
    obfs-password: $(yq_str "$HY2_OBFS")
    skip-cert-verify: $([[ $ins == 1 ]] && echo true || echo false)
EOF
            [[ $ins == 1 ]] && echo "    fingerprint: $SELF_FP"
        ;;
        tuic) cat <<EOF
  - name: $name
    type: tuic
    server: $server
    port: $TUIC_PORT
    uuid: $UUID
    password: $(yq_str "$TUIC_PASS")
    sni: $sni
    alpn: [h3]
    congestion-controller: bbr
    udp-relay-mode: native
    reduce-rtt: true
    skip-cert-verify: $([[ $ins == 1 ]] && echo true || echo false)
EOF
            [[ $ins == 1 ]] && echo "    fingerprint: $SELF_FP"
        ;;
        ss) cat <<EOF
  - name: $name
    type: ss
    server: $server
    port: $SS_PORT
    cipher: $SS_METHOD
    password: $(yq_str "$SS_PASS")
    udp: true
EOF
        ;;
        ws) cat <<EOF
  - name: $name
    type: vless
    server: ${WS_CDN_ADDR:-$DOMAIN}
    port: $WS_PORT
    uuid: $UUID
    udp: true
    tls: true
    servername: $DOMAIN
    client-fingerprint: chrome
    network: ws
    ws-opts:
      path: $(yq_str "$WS_PATH")
      headers:
        Host: $DOMAIN
      max-early-data: 2048
      early-data-header-name: Sec-WebSocket-Protocol
EOF
        ;;
    esac
    return 0
}

clash_config() {
    local p proxies='' names=''
    for p in $(proto_list_enabled); do
        proxies+=$(clash_proxy "$p")$'\n'
        names+="      - $(yq_str "$(proto_name "$p")")"$'\n'
    done
    local tpl; tpl=$(<"$TB_HOME/templates/clash/mihomo.yaml")
    tpl=${tpl//"{{PROXIES}}"/"${proxies%$'\n'}"}
    tpl=${tpl//"{{PROXY_NAMES}}"/"${names%$'\n'}"}
    printf '%s\n' "$tpl"
}

# ---------- sing-box client ----------
sb_client_outbound() { # PROTO
    local p=$1 tag server sni ins cert_pem=''
    tag=$(proto_name "$p"); server=$(plain_host); sni=$(udp_tls_sni); ins=$(udp_tls_insecure)
    [[ $ins == 1 ]] && cert_pem=$(cat "$TB_CERT_DIR/self.crt")
    # pin the self-signed certificate instead of skipping verification
    local tlsj
    tlsj=$(jq -nc --arg sni "$sni" --arg pem "$cert_pem" \
        '{enabled:true, server_name:$sni, alpn:["h3"]} + (if $pem != "" then {certificate: ($pem | split("\n") | map(select(length > 0)))} else {} end)')
    case $p in
        reality)
            jq -nc --arg tag "$tag" --arg s "$server" --argjson port "$REALITY_PORT" --arg uuid "$UUID" --arg sni "$REALITY_SNI" \
                --arg pbk "$REALITY_PUBKEY" --arg sid "$REALITY_SID" \
                '{type:"vless", tag:$tag, server:$s, server_port:$port, uuid:$uuid, flow:"xtls-rprx-vision",
                  tls:{enabled:true, server_name:$sni, utls:{enabled:true, fingerprint:"chrome"},
                       reality:{enabled:true, public_key:$pbk, short_id:$sid}}}' ;;
        hy2)
            jq -nc --arg tag "$tag" --arg s "$server" --argjson port "$HY2_PORT" --arg pw "$HY2_PASS" --arg obfs "$HY2_OBFS" \
                --argjson tls "$tlsj" \
                '{type:"hysteria2", tag:$tag, server:$s, server_port:$port, password:$pw,
                  obfs:{type:"salamander", password:$obfs}, tls:$tls}' ;;
        tuic)
            jq -nc --arg tag "$tag" --arg s "$server" --argjson port "$TUIC_PORT" --arg uuid "$UUID" --arg pw "$TUIC_PASS" \
                --argjson tls "$tlsj" \
                '{type:"tuic", tag:$tag, server:$s, server_port:$port, uuid:$uuid, password:$pw,
                  congestion_control:"bbr", udp_relay_mode:"native", tls:$tls}' ;;
        ss)
            jq -nc --arg tag "$tag" --arg s "$server" --argjson port "$SS_PORT" --arg m "$SS_METHOD" --arg pw "$SS_PASS" \
                '{type:"shadowsocks", tag:$tag, server:$s, server_port:$port, method:$m, password:$pw}' ;;
        ws)
            jq -nc --arg tag "$tag" --arg s "${WS_CDN_ADDR:-$DOMAIN}" --argjson port "$WS_PORT" --arg uuid "$UUID" \
                --arg d "$DOMAIN" --arg path "$WS_PATH" \
                '{type:"vless", tag:$tag, server:$s, server_port:$port, uuid:$uuid,
                  tls:{enabled:true, server_name:$d, utls:{enabled:true, fingerprint:"chrome"}},
                  transport:{type:"ws", path:$path, headers:{Host:$d}, max_early_data:2048, early_data_header_name:"Sec-WebSocket-Protocol"}}' ;;
    esac
}

singbox_client_config() {
    local p obs='[]' tags='[]' ob
    for p in $(proto_list_enabled); do
        ob=$(sb_client_outbound "$p")
        obs=$(jq -c --argjson o "$ob" '. + [$o]' <<<"$obs")
        tags=$(jq -c --arg t "$(proto_name "$p")" '. + [$t]' <<<"$tags")
    done
    jq -n --argjson nodes "$obs" --argjson tags "$tags" -f "$TB_HOME/templates/singbox/client.jq"
}

# ---------- files & server ----------
sub_dir() { printf '%s/www/%s' "$TB_SUB_DIR" "$SUB_TOKEN"; }

sub_generate() {
    local d; d=$(sub_dir)
    rm -rf "$TB_SUB_DIR/www"
    mkdir -p "$d"
    printf '' >"$TB_SUB_DIR/www/index.html"
    all_links >"$d/links.txt"
    b64_encode <"$d/links.txt" >"$d/sub"
    clash_config >"$d/clash.yaml"
    singbox_client_config >"$d/singbox.json"
    chmod 755 "$TB_SUB_DIR" "$TB_SUB_DIR/www" "$d"
    chmod 644 "$d"/*
    log INFO "subscription regenerated"
}

sub_base_url() {
    local scheme=http host
    if [[ -n ${DOMAIN:-} && ${CERT_READY:-0} == 1 ]]; then scheme=https; host=$DOMAIN
    else host=$(link_host); fi
    printf '%s://%s:%s/%s' "$scheme" "$host" "$SUB_PORT" "$SUB_TOKEN"
}

sub_backend() {
    if [[ -n ${DOMAIN:-} && ${CERT_READY:-0} == 1 ]]; then echo caddy; return; fi
    if busybox_httpd_ok; then echo busybox; else echo caddy; fi
}
BUSYBOX_BIN=''


busybox_httpd_ok() {
    local bb
    for bb in busybox /bin/busybox /usr/bin/busybox busybox-extras; do
        if have "$bb" && "$bb" --list 2>/dev/null | grep -cx httpd >/dev/null; then BUSYBOX_BIN=$(command -v "$bb"); return 0; fi
    done
    return 1
}

caddy_install() {
    [[ -x $TB_BIN/caddy ]] && return 0
    local tag ver asset url tmp digest
    tag=$(latest_release caddyserver/caddy) || die "cannot resolve Caddy version"
    ver=${tag#v}
    asset="caddy_${ver}_linux_${ARCH}.tar.gz"
    url="https://github.com/caddyserver/caddy/releases/download/${tag}/${asset}"
    info "$(t downloading) $asset"
    tmp=$(mktemp -d)
    fetch "$url" "$tmp/$asset" || die "$(t download_fail) $url"
    digest=$(release_digest caddyserver/caddy "$tag" "$asset")
    if [[ -n $digest ]]; then
        [[ $(sha256_of "$tmp/$asset") == "$digest" ]] || die "$(t checksum_bad) ($asset)"
    else
        warn "$(t checksum_skip)"
    fi
    tar -xzf "$tmp/$asset" -C "$tmp" caddy || die "extract failed"
    install -m 755 "$tmp/caddy" "$TB_BIN/caddy"
    rm -rf "$tmp"
    ok "Caddy $ver $(t installed)"
}

caddy_write_config() {
    local f=$TB_DIR/Caddyfile site tlsline='' redirect=''
    mkdir -p "$TB_DIR/caddy-data"
    if [[ -n ${DOMAIN:-} && ${CERT_READY:-0} == 1 ]]; then
        site="https://${DOMAIN}:${SUB_PORT}"
        if [[ ${CERT_METHOD:-} == caddy ]]; then
            tlsline="tls ${ACME_EMAIL:-} {
		issuer acme {
			disable_tlsalpn_challenge
		}
	}"
        else
            tlsline="tls ${DOMAIN_CERT} ${DOMAIN_KEY}"
        fi
        if [[ ${DOMAIN_REDIRECT:-0} == 1 ]]; then
            redirect="http://${DOMAIN} {
    redir https://${DOMAIN}:${SUB_PORT}{uri} permanent
}"
        fi
    else
        site="http://:${SUB_PORT}"
    fi
    render_template "$TB_HOME/templates/Caddyfile" "SITE=$site" "ROOT=$TB_SUB_DIR/www" \
        "STORAGE=$TB_DIR/caddy-data" "TLS=$tlsline" "REDIRECT=$redirect" \
        "AUTOHTTPS=$([[ ${CERT_METHOD:-} == caddy && -n ${DOMAIN:-} ]] && echo '' || echo 'auto_https disable_redirects')" >"$f"
}

sub_server_setup() {
    local be exec
    [[ -n ${SUB_PORT:-} ]] || cfg_set SUB_PORT "$(random_port tcp)"
    be=$(sub_backend)
    if [[ $be == busybox ]] && busybox_httpd_ok; then
        printf '.yaml:text/yaml; charset=utf-8\n.json:application/json; charset=utf-8\n.txt:text/plain; charset=utf-8\n' \
            >"$TB_SUB_DIR/httpd.conf"
        exec="$BUSYBOX_BIN httpd -f -p $SUB_PORT -h $TB_SUB_DIR/www -c $TB_SUB_DIR/httpd.conf"
        # Caddy is only needed for HTTPS; drop a binary left from an earlier setup
        [[ -z ${DOMAIN:-} ]] && rm -f "$TB_BIN/caddy"
    else
        be=caddy
        caddy_install
        caddy_write_config
        exec="$TB_BIN/caddy run --config $TB_DIR/Caddyfile --adapter caddyfile"
    fi
    cfg_set SUB_BACKEND "$be"
    svc_write "$SVC_SUB" "TinyBox subscription server" "$exec" "" ""
    if [[ $INIT_SYS == systemd && $be == caddy ]]; then
        mkdir -p "/etc/systemd/system/${SVC_SUB}.service.d"
        printf '[Service]\nEnvironment=XDG_DATA_HOME=%s/caddy-data XDG_CONFIG_HOME=%s/caddy-data HOME=%s\n' \
            "$TB_DIR" "$TB_DIR" "$TB_DIR" >"/etc/systemd/system/${SVC_SUB}.service.d/env.conf"
        systemctl daemon-reload
    elif [[ $INIT_SYS == systemd ]]; then
        rm -rf "/etc/systemd/system/${SVC_SUB}.service.d"; systemctl daemon-reload
    elif [[ $INIT_SYS == openrc && $be == caddy ]]; then
        printf 'export XDG_DATA_HOME=%s/caddy-data XDG_CONFIG_HOME=%s/caddy-data HOME=%s\n' "$TB_DIR" "$TB_DIR" "$TB_DIR" \
            >>"/etc/init.d/${SVC_SUB}"
    fi
    fw_open "$SUB_PORT" tcp
    svc_restart "$SVC_SUB" || warn "$(t sub_server_fail)"
}

rotate_token() {
    cfg_set SUB_TOKEN "$(rand_hex 16)"
    sub_generate
    ok "$(t token_rotated)"
}

show_qr() { # TEXT
    if have qrencode; then qrencode -t ANSIUTF8 -m 1 "$1"; else info "$(t no_qrencode)"; fi
}

show_nodes() { # [--qr]
    local qr=${1:-} p link base
    title "$(t nodes_title)"
    for p in $(proto_list_enabled); do
        link=$(node_link "$p")
        printf '%s%s%s  %s%s/%s%s\n' "$C_BOLD" "$(proto_name "$p")" "$C_RESET" "$C_DIM" "$(proto_label "$p")" \
            "$(proto_port "$p")$( [[ $(proto_transport "$p") == udp ]] && echo /udp || echo /tcp )" "$C_RESET"
        printf '%s\n' "$link"
        [[ $qr == --qr ]] && show_qr "$link"
        echo
    done
    base=$(sub_base_url)
    title "$(t sub_title)"
    printf '  %s %s\n' "$(pad "$(t sub_universal)" 22)" "$base/sub"
    printf '  %-22s %s\n' "Clash Meta / mihomo" "$base/clash.yaml"
    printf '  %-22s %s\n' "sing-box" "$base/singbox.json"
    printf '  %s %s\n' "$(pad "$(t sub_plain)" 22)" "$base/links.txt"
    [[ $qr == --qr ]] && { echo; show_qr "$base/sub"; }
    if [[ ${CERT_READY:-0} != 1 ]]; then echo; warn "$(t sub_http_note)"; fi
    return 0
}
