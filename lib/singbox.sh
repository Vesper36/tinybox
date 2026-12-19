# shellcheck shell=bash
# TinyBox - sing-box core install/update and service management.

SB_REPO=SagerNet/sing-box
SVC_CORE=tinybox
SVC_SUB=tinybox-sub

sb_installed_version() {
    [[ -x $TB_SB ]] || return 1
    "$TB_SB" version 2>/dev/null | awk 'NR==1{print $3}'
}

sb_latest_version() {
    local tag
    if [[ -n ${TB_SINGBOX_VERSION:-} ]]; then printf '%s' "${TB_SINGBOX_VERSION#v}"; return 0; fi
    tag=$(latest_release "$SB_REPO") || true
    [[ -n $tag ]] || return 1
    printf '%s' "${tag#v}"
}

sb_install() { # [force]
    local force=${1:-0} ver cur asset url tmp
    [[ -n $ARCH ]] || die "$(t arch_unsupported "$ARCH_RAW")"
    ver=$(sb_latest_version) || die "$(t sb_ver_fail)"
    cur=$(sb_installed_version || true)
    if [[ $force != 1 && $cur == "$ver" ]]; then ok "sing-box $cur $(t up_to_date)"; return 0; fi
    asset="sing-box-${ver}-linux-${ARCH}.tar.gz"
    url="https://github.com/${SB_REPO}/releases/download/v${ver}/${asset}"
    info "$(t downloading) $asset"
    tmp=$(mktemp -d)
    fetch "$url" "$tmp/$asset" || die "$(t download_fail) $url"
    verify_asset "$tmp/$asset" "$SB_REPO" "v${ver}" "$asset"
    tar -xzf "$tmp/$asset" -C "$tmp" || die "extract failed"
    mkdir -p "$TB_BIN"
    install -m 755 "$tmp/sing-box-${ver}-linux-${ARCH}/sing-box" "$TB_SB.new"
    "$TB_SB.new" version >/dev/null 2>&1 || { rm -f "$TB_SB.new"; die "downloaded binary does not run on this system"; }
    # optional companion library shipped by newer releases
    if [[ -f "$tmp/sing-box-${ver}-linux-${ARCH}/libcronet.so" ]]; then
        install -m 644 "$tmp/sing-box-${ver}-linux-${ARCH}/libcronet.so" "$TB_BIN/libcronet.so"
    fi
    mv -f "$TB_SB.new" "$TB_SB"
    rm -rf "$tmp"
    cfg_set SB_VERSION "$ver"
    ok "sing-box $ver $(t installed)"
}

sb_update() {
    local cur new
    cur=$(sb_installed_version || echo none)
    new=$(sb_latest_version) || die "$(t sb_ver_fail)"
    info "sing-box: $cur -> $new"
    if [[ $cur == "$new" ]]; then ok "$(t up_to_date)"; return 0; fi
    cp -f "$TB_SB" "$TB_SB.bak" 2>/dev/null || true
    sb_install 1
    if ! sb_check_config; then
        warn "$(t sb_rollback)"
        mv -f "$TB_SB.bak" "$TB_SB"
        cfg_set SB_VERSION "$cur"
        return 1
    fi
    svc_restart "$SVC_CORE" || true
    sleep 2
    if ! svc_active "$SVC_CORE"; then
        warn "$(t sb_rollback_start)"
        mv -f "$TB_SB.bak" "$TB_SB"
        cfg_set SB_VERSION "$cur"
        svc_restart "$SVC_CORE" || true
        return 1
    fi
    rm -f "$TB_SB.bak"
    ok "$(t svc_running)"
}

sb_check_config() {
    [[ -f $TB_SB_CONF ]] || return 0
    "$TB_SB" check -c "$TB_SB_CONF" >/dev/null 2>"$TB_DIR/.check.err" && return 0
    err "sing-box check: $(head -c 600 "$TB_DIR/.check.err")"
    return 1
}

# ---------- memory limits ----------
# echoes "GOMEMLIMIT MEMORYMAX" (empty when not limited)
mem_limits() {
    local mode=${LOW_MEM:-auto}
    if [[ $mode == off ]] || { [[ $mode == auto ]] && (( MEM_MB > 1024 )); }; then echo " "; return 0; fi
    if   (( MEM_MB <= 256 ));  then echo "64MiB 160M"
    elif (( MEM_MB <= 512 ));  then echo "128MiB 300M"
    elif (( MEM_MB <= 1024 )); then echo "220MiB 500M"
    else echo "$(( MEM_MB * 30 / 100 ))MiB $(( MEM_MB * 60 / 100 ))M"; fi
}

# ---------- generic service handling ----------
# systemd sandbox of the subscription server: no capability but binding a low port, read-only system,
# a cap on processes (busybox forks per connection) and memory
svc_sub_harden() { # BACKEND
    printf 'ProtectSystem=strict\nPrivateDevices=true\nProtectKernelTunables=true\nProtectKernelModules=true\n'
    printf 'ProtectControlGroups=true\nRestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX AF_NETLINK\nRestrictSUIDSGID=true\n'
    printf 'LockPersonality=true\nTasksMax=64\nMemoryMax=160M\n'
    [[ $1 == caddy ]] && printf 'ReadWritePaths=-%s/caddy-data\n' "$TB_DIR"
    return 0
}

svc_write() { # NAME DESCRIPTION EXEC [GOMEMLIMIT] [MEMMAX] [PRE_COMMAND] [CAPS] [EXTRA_SYSTEMD_LINES]
    local name=$1 desc=$2 exec=$3 gml=${4:-} mmax=${5:-} pre=${6:-} env='' memline='' logline='' preline=''
    local caps=${7:-CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW} harden=${8:-}
    if [[ $INIT_SYS == systemd ]]; then
        [[ -n $gml ]] && env="Environment=GOMEMLIMIT=$gml"
        [[ -n $mmax ]] && memline="MemoryMax=$mmax"
        [[ -n $pre ]] && preline="ExecStartPre=-/bin/sh -c '$pre'"
        render_template "$TB_HOME/templates/service/systemd.service" \
            "DESC=$desc" "EXEC=$exec" "ENV=$env" "MEMMAX=$memline" "WORKDIR=$TB_DIR" "PRE=$preline" \
            "CAPS=$caps" "HARDEN=$harden" >"/etc/systemd/system/${name}.service"
        chmod 644 "/etc/systemd/system/${name}.service"
        systemctl daemon-reload
        systemctl enable "$name" >/dev/null 2>&1 || true
    elif [[ $INIT_SYS == openrc ]]; then
        [[ -n $gml ]] && env="export GOMEMLIMIT=$gml"
        if [[ ${LOG_ENABLED:-0} == 1 ]]; then
            logline="output_log=\"/var/log/${name}.log\"
error_log=\"/var/log/${name}.log\""
        fi
        [[ -n $pre ]] && preline="start_pre() {
    $pre
    return 0
}"
        render_template "$TB_HOME/templates/service/openrc.init" \
            "NAME=$name" "DESC=$desc" "CMD=${exec%% *}" "ARGS=${exec#* }" "ENV=$env" "LOG=$logline" "WORKDIR=$TB_DIR" "PRE=$preline" \
            >"/etc/init.d/${name}"
        chmod 755 "/etc/init.d/${name}"
        rc-update add "$name" default >/dev/null 2>&1 || true
    else
        die "$(t no_init)"
    fi
}

svc_remove() {
    local name=$1
    svc_stop "$name"
    if [[ $INIT_SYS == systemd ]]; then
        systemctl disable "$name" >/dev/null 2>&1 || true
        rm -f "/etc/systemd/system/${name}.service"
        systemctl daemon-reload 2>/dev/null || true
    elif [[ $INIT_SYS == openrc ]]; then
        rc-update del "$name" default >/dev/null 2>&1 || true
        rm -f "/etc/init.d/${name}"
    fi
}

svc_exists() {
    [[ -f /etc/systemd/system/$1.service || -f /etc/init.d/$1 ]]
}

# services must not inherit the lock descriptor (OpenRC starts daemons as children of this process)
svc_restart() {
    if [[ $INIT_SYS == systemd ]]; then systemctl restart "$1" 8>&-
    else rc-service "$1" restart >/dev/null 8>&-; fi
}

svc_stop() {
    if [[ $INIT_SYS == systemd ]]; then systemctl stop "$1" 2>/dev/null || true
    elif [[ $INIT_SYS == openrc ]]; then rc-service "$1" stop >/dev/null 2>&1 || true; fi
}

svc_start() {
    if [[ $INIT_SYS == systemd ]]; then systemctl start "$1" 8>&-
    else rc-service "$1" start >/dev/null 8>&-; fi
}

svc_active() {
    if [[ $INIT_SYS == systemd ]]; then systemctl is-active --quiet "$1"
    else rc-service "$1" status >/dev/null 2>&1; fi
}

sb_write_service() {
    local lim gml mmax
    lim=$(mem_limits); gml=${lim%% *}; mmax=${lim#* }
    svc_write "$SVC_CORE" "TinyBox proxy service (sing-box)" "$TB_SB run -c $TB_SB_CONF" "$gml" "$mmax" "$(nft_boot_cmd)"
}

core_restart() {
    sb_check_config || die "$(t config_invalid)"
    svc_restart "$SVC_CORE" || true
    sleep 1
    if svc_active "$SVC_CORE"; then ok "$(t svc_running)"; else err "$(t svc_failed)"; return 1; fi
}
