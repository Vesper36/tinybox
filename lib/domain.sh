# shellcheck shell=bash
# TinyBox - domain, certificates (acme.sh HTTP-01 / Cloudflare DNS, or Caddy) and HTTPS subscription.

ACME_HOME() { printf '%s/acme.sh' "$TB_DIR"; }
# acme.sh is pinned to a release and its archive checksum (acme.sh keeps itself updated afterwards only
# when its own auto-upgrade is switched on, which TinyBox does not do)
ACME_VERSION=3.1.8
ACME_SHA256=86aaff8ad8b4fd1c93a3fd376d2f7a90640d904fd84ccb28fdb60bdd72a1a3a7

# resolve A/AAAA through DoH so local resolvers do not interfere
dns_lookup() { # NAME TYPE
    curl -fsS -m 8 -H 'accept: application/dns-json' \
        "https://1.1.1.1/dns-query?name=$1&type=$2" 2>/dev/null \
        | jq -r '.Answer[]? | select(.type == 1 or .type == 28) | .data' 2>/dev/null || true
}

domain_check_dns() { # DOMAIN -> 0 when it points to this server
    local d=$1 a aaaa okv=0
    a=$(dns_lookup "$d" A); aaaa=$(dns_lookup "$d" AAAA)
    info "DNS $d: A=[${a//$'\n'/ }] AAAA=[${aaaa//$'\n'/ }]"
    [[ -n ${PUBLIC_V4:-} ]] && grep -qxF "$PUBLIC_V4" <<<"$a" && okv=1
    [[ -n ${PUBLIC_V6:-} ]] && grep -qxF "$PUBLIC_V6" <<<"$aaaa" && okv=1
    [[ $okv == 1 ]]
}

acme_install() {
    local home; home=$(ACME_HOME)
    [[ -x $home/acme.sh ]] && return 0
    pkg_try socat cron cronie
    local tmp; tmp=$(mktemp -d)
    fetch "https://github.com/acmesh-official/acme.sh/archive/refs/tags/${ACME_VERSION}.tar.gz" "$tmp/acme.tgz" \
        || die "acme.sh download failed"
    verify_sha256 "$tmp/acme.tgz" "$ACME_SHA256" "acme.sh ${ACME_VERSION}"
    tar -xzf "$tmp/acme.tgz" -C "$tmp"
    (cd "$tmp/acme.sh-${ACME_VERSION}" && ./acme.sh --install --home "$home" --config-home "$home/data" >/dev/null 2>&1) \
        || die "acme.sh install failed"
    rm -rf "$tmp"
    "$home/acme.sh" --set-default-ca --server letsencrypt --config-home "$home/data" >/dev/null 2>&1 || true
}

acme_issue() { # METHOD (http|cloudflare)
    local method=$1 home args=() rc=0
    home=$(ACME_HOME)
    acme_install
    if [[ -n ${ACME_EMAIL:-} ]]; then
        "$home/acme.sh" --register-account -m "$ACME_EMAIL" --server letsencrypt --config-home "$home/data" >/dev/null 2>&1 \
            || warn "ACME account registration with $ACME_EMAIL failed; continuing without email"
    fi
    args=(--issue -d "$DOMAIN" --keylength ec-384 --config-home "$home/data" --server letsencrypt)
    if [[ $method == cloudflare ]]; then
        [[ -n ${CF_TOKEN:-} ]] || die "$(t cf_token_needed)"
        export CF_Token=$CF_TOKEN
        [[ -n ${CF_ACCOUNT_ID:-} ]] && export CF_Account_ID=$CF_ACCOUNT_ID
        args+=(--dns dns_cf)
    else
        if port_in_use 80 tcp; then
            if svc_active "$SVC_SUB" && [[ ${SUB_BACKEND:-} == caddy ]]; then svc_stop "$SVC_SUB"
            else die "$(t port80_busy)"; fi
        fi
        args+=(--standalone --pre-hook "$TB_CMD _acme-pre" --post-hook "$TB_CMD _acme-post")
    fi
    info "$(t cert_issuing "$DOMAIN")"
    "$home/acme.sh" "${args[@]}" >>"$TB_LOG" 2>&1 || rc=$?
    # rc 2 = cert still valid, skipped
    if [[ $rc != 0 && $rc != 2 ]]; then die "$(t cert_fail) ($TB_LOG, $home/data/acme.sh.log)"; fi
    mkdir -p "$TB_CERT_DIR"
    "$home/acme.sh" --install-cert -d "$DOMAIN" --ecc --config-home "$home/data" \
        --fullchain-file "$TB_CERT_DIR/$DOMAIN.crt" --key-file "$TB_CERT_DIR/$DOMAIN.key" \
        --reloadcmd "$TB_CMD _cert-reload" >/dev/null 2>&1 || die "$(t cert_fail)"
    chmod 600 "$TB_CERT_DIR/$DOMAIN.key"
    cfg_set DOMAIN_CERT "$TB_CERT_DIR/$DOMAIN.crt"
    cfg_set DOMAIN_KEY "$TB_CERT_DIR/$DOMAIN.key"
}

# Caddy obtains the certificate itself; sing-box reads it from Caddy's storage
caddy_issue() {
    local base crt i
    caddy_install
    port_in_use 80 tcp && ! svc_active "$SVC_SUB" && die "$(t port80_busy)"
    CERT_READY=1   # let caddy_write_config emit the https site
    caddy_write_config
    sub_server_setup
    base="$TB_DIR/caddy-data/certificates"
    info "$(t cert_issuing "$DOMAIN")"
    for (( i = 0; i < 45; i++ )); do
        crt=$(find "$base" -name "$DOMAIN.crt" 2>/dev/null | head -n1)
        [[ -n $crt ]] && break
        sleep 2
    done
    if [[ -z $crt ]]; then CERT_READY=0; cfg_set CERT_READY 0; die "$(t cert_fail)"; fi
    cfg_set DOMAIN_CERT "$crt"
    cfg_set DOMAIN_KEY "${crt%.crt}.key"
    cron_add "17 4 * * * $TB_CMD _cert-reload >/dev/null 2>&1"
}

domain_setup() { # DOMAIN METHOD
    local d=${1,,} method=${2:-http}
    [[ $d =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]] || die "$(t bad_domain "$d")"
    [[ -n ${PUBLIC_V4:-}${PUBLIC_V6:-} ]] || detect_network
    if [[ $method != cloudflare ]]; then
        if ! domain_check_dns "$d"; then
            warn "$(t dns_mismatch "$d" "${PUBLIC_V4:-$PUBLIC_V6}")"
            confirm "$(t continue_anyway)" n || return 1
        else
            ok "$(t dns_ok)"
        fi
    fi
    cfg_set DOMAIN "$d"
    cfg_set CERT_METHOD "$method"
    cfg_set CERT_READY 0
    case $method in
        http|cloudflare) acme_issue "$method" ;;
        caddy) caddy_issue ;;
        *) die "unknown method: $method" ;;
    esac
    cfg_set CERT_READY 1
    [[ ${DOMAIN_REDIRECT:-0} == 1 ]] && fw_open 80 tcp
    sub_server_setup
    apply_all
    ok "$(t domain_done "$d")"
    info "$(t real_cert_note)"
}

domain_remove() {
    [[ -n ${DOMAIN:-} ]] || { info "$(t nothing_to_do)"; return 0; }
    if proto_enabled ws; then proto_remove ws; fi
    # VMess falls back to plain WebSocket and the reverse proxy goes with the certificate
    [[ ${VMESS_TLS:-0} == 1 ]] && cfg_set VMESS_TLS 0
    cfg_unset REVERSE_PROXY
    if [[ -x $(ACME_HOME)/acme.sh ]]; then
        "$(ACME_HOME)/acme.sh" --remove -d "$DOMAIN" --ecc --config-home "$(ACME_HOME)/data" >/dev/null 2>&1 || true
    fi
    rm -f "$TB_CERT_DIR/$DOMAIN.crt" "$TB_CERT_DIR/$DOMAIN.key"
    fw_close 80 tcp
    local k
    for k in DOMAIN CERT_METHOD CERT_READY CERT_HASH DOMAIN_CERT DOMAIN_KEY DOMAIN_REDIRECT WS_CDN_ADDR; do cfg_unset "$k"; done
    sub_server_setup
    apply_all
    ok "$(t domain_removed)"
}

domain_toggle_redirect() {
    if [[ ${DOMAIN_REDIRECT:-0} == 1 ]]; then cfg_set DOMAIN_REDIRECT 0; fw_close 80 tcp
    else cfg_set DOMAIN_REDIRECT 1; fw_open 80 tcp; fi
    sub_server_setup
    ok "HTTP->HTTPS redirect: $([[ $DOMAIN_REDIRECT == 1 ]] && echo on || echo off)"
}

# restart services when the certificate on disk changed
cert_reload() {
    local h old
    [[ -n ${DOMAIN_CERT:-} && -f $DOMAIN_CERT ]] || return 0
    h=$(sha256_of "$DOMAIN_CERT"); old=${CERT_HASH:-}
    [[ $h == "$old" && ${1:-} != force ]] && return 0
    cfg_set CERT_HASH "$h"
    svc_restart "$SVC_CORE" || true
    [[ ${SUB_BACKEND:-} == caddy && ${CERT_METHOD:-} != caddy ]] && { svc_restart "$SVC_SUB" || true; }
    log INFO "certificate reloaded"
}

domain_show() {
    title "$(t domain_title)"
    printf '  %s %s\n' "$(pad "$(t domain)" 14)" "${DOMAIN:--}"
    printf '  %s %s\n' "$(pad "$(t cert_method)" 14)" "${CERT_METHOD:--}"
    printf '  %s %s\n' "$(pad "$(t cert_status)" 14)" "$([[ ${CERT_READY:-0} == 1 ]] && echo OK || echo -)"
    if [[ ${CERT_READY:-0} == 1 && -f ${DOMAIN_CERT:-/x} ]]; then
        printf '  %s %s\n' "$(pad "$(t cert_expiry)" 14)" "$(openssl x509 -in "$DOMAIN_CERT" -noout -enddate | cut -d= -f2)"
    fi
    printf '  %-14s %s\n' "HTTP->HTTPS" "$([[ ${DOMAIN_REDIRECT:-0} == 1 ]] && echo on || echo off)"
    printf '  %-14s %s\n' "CDN address" "${WS_CDN_ADDR:-${DOMAIN:--}}"
}

domain_menu() {
    local d m
    while true; do
        domain_show
        printf '\n  1) %s\n  2) %s\n  3) %s\n  4) %s\n  5) %s\n  6) %s\n  7) %s\n  0) %s\n' \
            "$(t dm_set)" "$(t dm_check)" "$(t dm_redirect)" "$(t dm_ws)" "$(t dm_cdn_addr)" "$(t dm_renew)" "$(t dm_remove)" "$(t back)"
        case $(ask "$(t choose)" 0) in
            1)
                d=$(ask "$(t ask_domain)" "${DOMAIN:-}")
                [[ -n $d ]] || continue
                printf '  1) %s\n  2) %s\n  3) %s\n' "$(t cm_http)" "$(t cm_cf)" "$(t cm_caddy)"
                case $(ask "$(t choose)" 1) in
                    2) m=cloudflare
                       cfg_try CF_TOKEN "$(ask "Cloudflare API Token (Zone.DNS:Edit)" "${CF_TOKEN:-}")" || continue ;;
                    3) m=caddy ;;
                    *) m=http ;;
                esac
                cfg_try ACME_EMAIL "$(ask "$(t ask_email)" "${ACME_EMAIL:-}")" || continue
                domain_setup "$d" "$m" || true; pause ;;
            2) if [[ -n ${DOMAIN:-} ]]; then
                   if domain_check_dns "$DOMAIN"; then ok "$(t dns_ok)"
                   else warn "$(t dns_mismatch "$DOMAIN" "${PUBLIC_V4:-$PUBLIC_V6}")"; fi
               fi
               pause ;;
            3) [[ -n ${DOMAIN:-} ]] && domain_toggle_redirect; pause ;;
            4) if [[ -n ${DOMAIN:-} && ${CERT_READY:-0} == 1 ]]; then proto_add ws; apply_all; show_nodes; else warn "$(t ws_needs_domain)"; fi; pause ;;
            5) cfg_try WS_CDN_ADDR "$(host_bare "$(ask "$(t ask_cdn_addr)" "${WS_CDN_ADDR:-${DOMAIN:-}}")")" && sub_generate; pause ;;
            6) if [[ ${CERT_METHOD:-} == http || ${CERT_METHOD:-} == cloudflare ]]; then
                   "$(ACME_HOME)/acme.sh" --renew -d "$DOMAIN" --ecc --force --config-home "$(ACME_HOME)/data" || true
               fi
               cert_reload force; pause ;;
            7) confirm "$(t confirm_remove_domain)" n && domain_remove; pause ;;
            *) return 0 ;;
        esac
    done
}
