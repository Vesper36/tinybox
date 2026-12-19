# shellcheck shell=bash
# TinyBox - Cloudflare Argo tunnel for the VMess-WS-Argo node. cloudflared is downloaded only when
# the node is enabled. Temporary tunnels (trycloudflare.com) need no account but get a new hostname
# whenever cloudflared restarts; fixed tunnels use a token and a hostname from the Cloudflare dashboard
# (public hostname -> http://localhost:<argo port>).

SVC_ARGO=tinybox-argo
ARGO_BIN() { printf '%s/cloudflared' "$TB_BIN"; }
argo_log() { printf '%s/argo.log' "$TB_DIR"; }

argo_wanted() { proto_enabled argo; }

# hostname clients connect to
argo_host() {
    local h=${ARGO_HOST:-}
    [[ ${ARGO_MODE:-temp} == fixed ]] && h=${ARGO_DOMAIN:-}
    [[ -n $h ]] || return 1
    printf '%s' "$h"
}

cloudflared_install() {
    local a bin tag url digest tmp
    bin=$(ARGO_BIN)
    [[ -x $bin ]] && return 0
    case $ARCH in amd64) a=amd64 ;; arm64) a=arm64 ;; armv7|armv6) a=arm ;; 386) a=386 ;; *) die "$(t arch_unsupported "$ARCH_RAW")" ;; esac
    tag=$(latest_release cloudflare/cloudflared) || die "$(t download_fail) cloudflared"
    url="https://github.com/cloudflare/cloudflared/releases/download/${tag}/cloudflared-linux-${a}"
    info "$(t downloading) cloudflared ${tag}"
    tmp=$(mktemp)
    fetch "$url" "$tmp" || { rm -f "$tmp"; die "$(t download_fail) $url"; }
    digest=$(release_digest cloudflare/cloudflared "$tag" "cloudflared-linux-${a}")
    if [[ -n $digest ]]; then
        [[ $(sha256_of "$tmp") == "$digest" ]] || { rm -f "$tmp"; die "$(t checksum_bad) (cloudflared)"; }
        ok "$(t checksum_ok) sha256:${digest:0:16}..."
    else
        warn "$(t checksum_skip)"
    fi
    mkdir -p "$TB_BIN"
    install -m 755 "$tmp" "$bin"; rm -f "$tmp"
    "$bin" --version >/dev/null 2>&1 || { rm -f "$bin"; die "cloudflared does not run on this system"; }
    ok "cloudflared $tag $(t installed)"
}

argo_write_service() {
    local exec gml='' lim
    if [[ ${ARGO_MODE:-temp} == fixed ]]; then
        [[ -n ${ARGO_TOKEN:-} ]] || die "$(t argo_need_token)"
        printf '%s' "$ARGO_TOKEN" >"$TB_DIR/argo.token"; chmod 600 "$TB_DIR/argo.token"
        exec="$(ARGO_BIN) tunnel --no-autoupdate --edge-ip-version auto --protocol http2 run --token-file $TB_DIR/argo.token"
    else
        rm -f "$TB_DIR/argo.token"
        exec="$(ARGO_BIN) tunnel --no-autoupdate --edge-ip-version auto --protocol http2 --logfile $(argo_log) --loglevel info --url http://127.0.0.1:$ARGO_PORT"
    fi
    # follow the low-memory setting of the proxy service
    lim=$(mem_limits); [[ -n ${lim// /} ]] && gml=48MiB
    svc_write "$SVC_ARGO" "TinyBox Argo tunnel (cloudflared)" "$exec" "$gml" "" "rm -f $(argo_log)"
}

argo_unit_sum() {
    cat "/etc/systemd/system/${SVC_ARGO}.service" "/etc/init.d/${SVC_ARGO}" "$TB_DIR/argo.token" 2>/dev/null | sha256sum
}

# read the trycloudflare hostname cloudflared reported; returns 1 when there is none yet
argo_read_host() {
    local h
    h=$(grep -o 'https://[a-z0-9-]*\.trycloudflare\.com' "$(argo_log)" 2>/dev/null | grep -v '//api\.' | tail -n1) || true
    [[ -n $h ]] || return 1
    printf '%s' "${h#https://}"
}

# wait for a temporary tunnel and store its hostname; returns 0 when the hostname changed
argo_refresh_host() { # [WAIT_SECONDS]
    local wait=${1:-0} i h
    [[ ${ARGO_MODE:-temp} == temp ]] || return 1
    for (( i = 0; i <= wait; i += 2 )); do
        h=$(argo_read_host) && break
        (( wait > 0 )) && sleep 2
    done
    [[ -n ${h:-} && $h != "${ARGO_HOST:-}" ]] || return 1
    cfg_set ARGO_HOST "$h"
    log INFO "argo host $h"
    return 0
}

# bring cloudflared in line with the configuration (install, service, hostname) or remove it
argo_sync() {
    if ! argo_wanted; then
        if svc_exists "$SVC_ARGO"; then svc_remove "$SVC_ARGO"; fi
        rm -f "$(ARGO_BIN)" "$(argo_log)" "$TB_DIR/argo.token"
        [[ -n ${ARGO_HOST:-} ]] && cfg_unset ARGO_HOST
        return 0
    fi
    local before after
    cloudflared_install
    before=$(argo_unit_sum)
    argo_write_service
    after=$(argo_unit_sum)
    # a restart gives a temporary tunnel a new hostname: only restart when something changed
    if [[ $before == "$after" ]] && svc_active "$SVC_ARGO" && { [[ ${ARGO_MODE:-temp} == fixed ]] || argo_host >/dev/null; }; then
        return 0
    fi
    svc_restart "$SVC_ARGO" || { warn "$(t argo_failed)"; return 1; }
    if [[ ${ARGO_MODE:-temp} == temp ]]; then
        cfg_unset ARGO_HOST
        info "$(t argo_waiting)"
        argo_refresh_host 40 || true
        if [[ -n ${ARGO_HOST:-} ]]; then ok "Argo: $ARGO_HOST"; else warn "$(t argo_no_host)"; fi
    else
        [[ -n ${ARGO_DOMAIN:-} ]] || warn "$(t argo_need_domain)"
        info "$(t argo_fixed_hint "${ARGO_PORT:-}")"
    fi
    return 0
}

argo_remove() {
    svc_exists "$SVC_ARGO" && svc_remove "$SVC_ARGO"
    rm -f "$(ARGO_BIN)" "$(argo_log)" "$TB_DIR/argo.token"
}
