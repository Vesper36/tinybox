# shellcheck shell=bash
# TinyBox - install flow, status, logs, speed test, backup/restore, self-update, uninstall.

deps_install() {
    info "$(t deps_installing)"
    case $PKG_MGR in
        apt)    pkg_try curl ca-certificates jq openssl tar iproute2 procps qrencode busybox nftables ;;
        dnf|yum)
            pkg_try curl ca-certificates jq openssl tar iproute procps-ng
            pkg_try qrencode busybox nftables ;;
        apk)    pkg_try bash curl ca-certificates jq openssl tar iproute2 procps coreutils libqrencode-tools busybox-extras nftables ;;
        pacman) pkg_try curl ca-certificates jq openssl tar iproute2 procps-ng qrencode busybox nftables ;;
        zypper) pkg_try curl ca-certificates jq openssl tar iproute2 procps qrencode busybox nftables ;;
        *) warn "$(t no_pkg_mgr)" ;;
    esac
    have curl || die "curl is required"
    have openssl || die "openssl is required"
    # jq 1.6 (Debian 11, Ubuntu 20.04 / 22.04) starts about ten times slower than 1.7 and TinyBox calls it
    # often: use the pinned static 1.7.1 there
    if ! have jq; then jq_static_install
    elif [[ $(jq --version 2>/dev/null) =~ ^jq-1\.[0-6]([^0-9]|$) ]]; then ( jq_static_install ) || warn "jq 1.7.1 download failed; using the system jq"; fi
}

# jq 1.7.1 static builds, SHA256 from the release's sha256sum.txt
jq_static_install() {
    local a sum
    case $ARCH in
        amd64) a=amd64 sum=5942c9b0934e510ee61eb3e30273f1b3fe2590df93933a93d7c58b81d19c8ff5 ;;
        arm64) a=arm64 sum=4dd2d8a0661df0b22f1bb9a1f9830f06b6f3b8f7d91211a1ef5d7c4f06a8b4a5 ;;
        armv7|armv6) a=armhf sum=46d18f115cca638efed22b90342d52a84a25ab1bef570551d3a16f7eb065c298 ;;
        s390x) a=s390x sum=868b7c3ca74224a02ddb613261ddfc2e43b12daaedd5eb58373dbdc7f2c5f924 ;;
        386) a=i386 sum=bc473fd4b385789e9ce3d02a4c8df74dc988a34b20fe4e1a80da997eb360b599 ;;
        *) die "jq is required" ;;
    esac
    mkdir -p "$TB_BIN"
    fetch "https://github.com/jqlang/jq/releases/download/jq-1.7.1/jq-linux-${a}" "$TB_BIN/jq.new" || die "jq download failed"
    verify_sha256 "$TB_BIN/jq.new" "$sum" "jq-linux-${a}"
    mv -f "$TB_BIN/jq.new" "$TB_BIN/jq"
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

declare -A OPT

# protocols of a quick installation
QUICK_PROTOCOLS=reality,hy2

# quick or custom, asked once in an interactive terminal; quick after a short timeout
install_mode_prompt() {
    local ans=''
    {
        title "TinyBox $TB_VERSION"
        printf '  1) %s\n  2) %s\n' "$(t mode_quick)" "$(t mode_custom)"
    } >&2
    read -r -t 15 -p "$(t mode_ask) [1]: " ans </dev/tty 2>/dev/tty || { echo >&2; ans=1; }
    case $ans in 2|c|C|custom) echo custom ;; *) echo quick ;; esac
}

cmd_install() {
    local mode nargs=$# nat
    settings_reset
    settings_parse "$@"
    require_root
    [[ -n $ARCH ]] || die "$(t arch_unsupported "$ARCH_RAW")"
    [[ $INIT_SYS != none ]] || die "$(t no_init)"
    mode=${OPT[mode]:-}
    if [[ -z $mode ]]; then
        if [[ $nargs == 0 && -t 0 && ${TB_YES:-0} != 1 ]]; then mode=$(install_mode_prompt); else mode=quick; fi
    fi
    if [[ $mode == custom ]] && [[ ! -t 0 || ! -t 1 ]]; then die "$(t custom_needs_tty)"; fi
    title "TinyBox $TB_VERSION - $(t install_title) ($(t "mode_name_$mode"))"
    deps_install
    self_install
    info "$(t detecting_net)"
    detect_network
    cfg_set PUBLIC_V4 "$PUBLIC_V4"; cfg_set PUBLIC_V6 "$PUBLIC_V6"; cfg_set IS_NAT "$IS_NAT"
    env_report

    # NAT: the provider's port range is the one thing that cannot be detected
    if has_opt nat-range; then :
    elif [[ $IS_NAT == 1 && -z ${NAT_RANGE:-} ]]; then
        warn "$(t nat_detected)"
        nat=$(ask "$(t ask_nat_range)" "")
        if [[ $nat =~ ^[0-9]+-[0-9]+$ ]]; then OPT[nat-range]=$nat; else warn "$(t nat_no_range)"; fi
    fi

    if [[ $mode == custom ]]; then
        wizard_install || { warn "$(t wz_cancelled)"; return 1; }
    fi
    cfg_set INSTALL_MODE "$mode"

    # defaults of a first installation, then the chosen options
    [[ -n ${NODE_PREFIX:-} ]] || cfg_set NODE_PREFIX "$(node_prefix)"
    [[ -n ${SERVER_DNS:-} ]] || cfg_set SERVER_DNS local
    [[ -n ${LOW_MEM:-} ]] || cfg_set LOW_MEM auto
    [[ -n ${BLOCK_BT:-} ]] || cfg_set BLOCK_BT 1
    [[ -n ${BLOCK_PRIVATE:-} ]] || cfg_set BLOCK_PRIVATE 1
    [[ -n ${LOG_ENABLED:-} ]] || cfg_set LOG_ENABLED 0
    settings_apply_config

    # optimization: on for a first quick installation, otherwise as chosen before
    if ! has_opt optimize && [[ -z ${OPTIMIZED:-} ]]; then OPT[optimize]=on; fi
    if has_opt optimize; then
        if [[ ${OPT[optimize]} == on && ${OPTIMIZED:-0} != 1 ]]; then opt_apply
        elif [[ ${OPT[optimize]} == off && ${OPTIMIZED:-0} == 1 ]]; then opt_revert
        elif [[ ${OPT[optimize]} == off ]]; then cfg_set OPTIMIZED 0; fi
        unset 'OPT[optimize]'
    fi

    title "sing-box"
    sb_install
    [[ ${OPT[regen]:-0} == 1 ]] && regen_keys
    ensure_secrets

    has_opt protocols || OPT[protocols]=${PROTOCOLS:-$QUICK_PROTOCOLS}
    if [[ ${OPT[domain]:-off} != off ]]; then settings_apply_protocols defer; else settings_apply_protocols ''; fi
    if [[ -z $(proto_list_enabled) ]]; then
        # only certificate-bound nodes were chosen: start with Reality until the certificate exists
        proto_init reality; cfg_set PROTOCOLS reality
    fi
    cfg_set INSTALLED_AT "$(date +%F)"
    cfg_set TB_SCHEMA "$TB_SCHEMA_VERSION"
    settings_apply_sub_port
    apply_all
    sub_server_setup

    if [[ ${OPT[domain]:-off} != off ]]; then
        if ( settings_apply_domain ); then
            cfg_load
            if [[ -n ${DEFERRED_PROTOS:-} ]]; then
                OPT[protocols]=$(printf '%s %s' "$(proto_list_enabled)" "$DEFERRED_PROTOS" | xargs | tr ' ' ',')
                settings_apply_protocols ''
            fi
        else
            cfg_load
            warn "$(t domain_skipped)"
        fi
    fi
    ( settings_apply_extras ) || warn "$(t extras_failed)"
    cfg_load
    apply_all
    cron_add "17 4 * * * $TB_CMD _cert-reload >/dev/null 2>&1" 2>/dev/null || true
    tick_install
    ok "$(t install_done)"
    # the custom installation ends with QR codes for the links and subscriptions
    if [[ $mode == custom ]]; then show_nodes --qr; else show_nodes; fi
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

mem_summary() { # "used/total MB"
    awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} END{if (t) printf "%d / %d MB", (t - a) / 1024, t / 1024}' /proc/meminfo 2>/dev/null
}

cmd_status() {
    local p port tr st plain db in out n u
    title "$(t status_title)"
    printf '  %-16s %s\n' "TinyBox" "$TB_VERSION"
    printf '  %-16s %s\n' "sing-box" "$(sb_installed_version || echo -)"
    printf '  %s %b  %s\n' "$(pad "$(t svc_core)" 16)" "$(svc_state_str "$SVC_CORE")" "$(svc_active "$SVC_CORE" && svc_uptime "$SVC_CORE")"
    printf '  %s %b (%s)\n' "$(pad "$(t svc_sub)" 16)" "$(svc_state_str "$SVC_SUB")" "${SUB_BACKEND:--}"
    printf '  %s %b\n' "$(pad "$(t tick_timer)" 16)" "$(tick_state_str)"
    printf '  %-16s %s   (%s %s)\n' "RSS" "$(sb_rss_mb)" "$(t system)" "$(mem_summary)"
    printf '  %s %s\n' "$(pad "$(t mem_limit)" 16)" "$(mem_limits | xargs || true)"
    printf '  %-16s %s\n' "BBR" "$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)"
    printf '  %-16s %s\n' "DNS" "${SERVER_DNS:-local}"
    printf '  %s %s\n' "$(pad "$(t logs)" 16)" "$([[ ${LOG_ENABLED:-0} == 1 ]] && echo on || echo off)"
    printf '  %s %s\n' "$(pad "$(t host)" 16)" "$(link_host)"
    [[ -n ${NAT_RANGE:-} ]] && printf '  %-16s %s\n' "NAT" "$NAT_RANGE"
    [[ -n ${DOMAIN:-} ]] && printf '  %s %s (%s)\n' "$(pad "$(t domain)" 16)" "$DOMAIN" "$([[ ${CERT_READY:-0} == 1 ]] && echo HTTPS || echo pending)"
    [[ -n ${HY2_HOP:-} ]] && printf '  %s %s -> %s\n' "$(pad "$(t hop)" 16)" "$HY2_HOP" "${HY2_PORT:-}"
    [[ ${WARP_ENABLED:-0} == 1 ]] && printf '  %-16s %s\n' "WARP" "${WARP_SERVICES:-openai,claude,gemini}"
    [[ -n ${TG_TOKEN:-} ]] && printf '  %-16s %s\n' "Telegram" "on"
    printf '  %s %s\n' "$(pad "$(t traffic_acct)" 16)" "$(if acct_enabled; then echo on; elif [[ ${TRAFFIC_ACCT:-on} == off ]]; then echo off; else t acct_unavailable_short; fi)"
    echo
    acct_enabled && stats_collect
    db=$(stats_db)
    printf '  %s %s %s %s %s\n' "$(pad "$(t node)" 22)" "$(pad "$(t protocols)" 24)" "$(pad "$(t port)" 6)" "$(pad "$(t state)" 22)" "$(t traffic_title)"
    for p in $(proto_list_enabled); do
        port=$(proto_port "$p"); st=''; plain=''
        for tr in $(proto_transports "$p"); do
            if port_in_use "$port" "$tr"; then st+="${C_GREEN}${tr}:listen${C_RESET} "; plain+="$tr:listen "
            else st+="${C_RED}${tr}:down${C_RESET} "; plain+="$tr:down "; fi
        done
        (( ${#plain} < 22 )) && st+=$(printf '%*s' $(( 22 - ${#plain} )) '')
        read -r in out <<<"$(jq -r --arg p "$p" '"\(.nodes[$p].in // 0) \(.nodes[$p].out // 0)"' <<<"$db")"
        printf '  %-22s %-24s %-6s %b' "$(proto_name "$p")" "$(proto_label "$p")" "$port" "$st"
        if acct_enabled; then printf '  %s' "$(hbytes $(( in + out )))"; fi
        printf '\n'
    done
    if [[ -n ${SUB_PORT:-} ]]; then
        if port_in_use "$SUB_PORT" tcp; then st="${C_GREEN}tcp:listen${C_RESET}"; else st="${C_RED}tcp:down${C_RESET}"; fi
        printf '  %-22s %-24s %-6s %b\n' "subscription" "${SUB_BACKEND:-}" "$SUB_PORT" "$st"
    fi
    if acct_enabled; then
        echo
        printf '  %s %s %s\n' "$(pad "$(t user_name)" 22)" "$(pad "$(t user_state)" 12)" "$(t user_used) ($(t since) $(jq -r .since <<<"$db"))"
        printf '  %s %s %s\n' "$(pad default 22)" "$(pad "$(t user_owner)" 12)" "$(hbytes "$(stats_user_total default)")"
        for n in $(users_names all); do
            u=$(user_get "$n")
            printf '  %s %s %s%s\n' "$(pad "$n" 22)" "$(user_status_str "$u" 12)" "$(hbytes "$(user_used "$n")")" \
                "$(jq -r 'if .quota > 0 then " / \(.quota / 1073741824 * 100 | floor / 100) GB" else "" end' <<<"$u")"
        done
    fi
    return 0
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
    local extra=() f
    for f in users.json stats.json merge.list; do [[ -f $TB_DIR/$f ]] && extra+=("./$f"); done
    # created owner-only from the start: the archive holds every key and password
    ( umask 077
      tar -czf "$out" -C "$TB_DIR" --exclude=./bin --exclude=./script --exclude=./acme.sh --exclude=./www \
          ./tinybox.conf ./cert ./config.json ${extra[@]+"${extra[@]}"} 2>/dev/null || tar -czf "$out" -C "$TB_DIR" ./tinybox.conf ./cert )
    chmod 600 "$out"
    ok "$(t backup_done "$out")"
}

cmd_restore() {
    local f=${1:-}
    [[ -f $f ]] || die "$(t file_not_found "$f")"
    tar -tzf "$f" | grep -c 'tinybox.conf' >/dev/null || die "$(t bad_backup)"
    archive_safe "$f" || die "$(t bad_backup)"
    confirm "$(t confirm_restore)" n || return 0
    cp -a "$TB_CONF" "$TB_CONF.before-restore" 2>/dev/null || true
    tar -xzf "$f" -C "$TB_DIR"
    cfg_load
    [[ -x $TB_SB ]] || sb_install
    apply_all
    sub_server_setup
    tick_install
    ok "$(t restore_done)"
}

# archive_safe FILE: a backup or snapshot only holds TinyBox state files (no absolute paths, no "..")
archive_safe() {
    local re='^(\./)?(tinybox\.conf|config\.json|users\.json|stats\.json|merge\.list|nft\.conf|cert|script)(/[A-Za-z0-9._@+-]+)*/?$'
    ! tar -tzf "$1" 2>/dev/null | grep -Ev "$re" | grep -q . && ! tar -tzf "$1" 2>/dev/null | grep -q '\.\.'
}

# ---------- snapshots ----------
# A snapshot holds the scripts and every state file needed to return to a working setup.
snap_dir() { printf '%s/snapshots' "$TB_DIR"; }

snapshot_create() { # [LABEL] -> path
    local label=${1:-manual} out f items=()
    mkdir -p "$(snap_dir)"; chmod 700 "$(snap_dir)"
    out="$(snap_dir)/$(date +%Y%m%d-%H%M%S)-$(sanitize_name "$label").tar.gz"
    for f in script tinybox.conf users.json config.json nft.conf merge.list cert; do
        [[ -e $TB_DIR/$f ]] && items+=("./$f")
    done
    tar -czf "$out" -C "$TB_DIR" "${items[@]}" 2>/dev/null || { rm -f "$out"; return 1; }
    chmod 600 "$out"
    # keep the newest 8
    find "$(snap_dir)" -maxdepth 1 -name '*.tar.gz' | sort -r | tail -n +9 | xargs -r rm -f
    log INFO "snapshot $out"
    printf '%s' "$out"
}

snapshot_list() {
    local i=0 f
    title "$(t snap_title)"
    while IFS= read -r f; do
        [[ -n $f ]] || continue
        i=$((i + 1))
        printf '  %2d) %s  (%s)\n' "$i" "$(basename "$f" .tar.gz)" "$(du -h "$f" | cut -f1)"
    done < <(find "$(snap_dir)" -maxdepth 1 -name '*.tar.gz' 2>/dev/null | sort -r)
    [[ $i -gt 0 ]] || info "$(t snap_empty)"
    return 0
}

snapshot_path() { # N|NAME -> file
    local key=$1
    if [[ $key =~ ^[0-9]+$ ]]; then
        find "$(snap_dir)" -maxdepth 1 -name '*.tar.gz' 2>/dev/null | sort -r | sed -n "${key}p"
    elif [[ -f $(snap_dir)/$key.tar.gz ]]; then printf '%s' "$(snap_dir)/$key.tar.gz"
    elif [[ -f $key ]]; then printf '%s' "$key"; fi
}

# restore files from a snapshot and bring the services back with them
snapshot_restore() { # N|NAME
    local f
    f=$(snapshot_path "${1:-1}")
    [[ -n $f && -f $f ]] || die "$(t snap_not_found "${1:-1}")"
    archive_safe "$f" || die "$(t snap_bad)"
    rm -rf "$TB_DIR/script.rollback"
    [[ -d $TB_DIR/script ]] && mv "$TB_DIR/script" "$TB_DIR/script.rollback"
    if ! tar -xzf "$f" -C "$TB_DIR"; then
        [[ -d $TB_DIR/script.rollback ]] && { rm -rf "$TB_DIR/script"; mv "$TB_DIR/script.rollback" "$TB_DIR/script"; }
        die "$(t snap_bad)"
    fi
    [[ -d $TB_DIR/script ]] || mv "$TB_DIR/script.rollback" "$TB_DIR/script"
    rm -rf "$TB_DIR/script.rollback"
    chmod 600 "$TB_CONF"
    [[ -f $TB_DIR/nft.conf ]] && have nft && { nft -f "$TB_DIR/nft.conf" 2>/dev/null || true; }
    svc_restart "$SVC_CORE" || true
    svc_restart "$SVC_SUB" || true
    ok "$(t snap_restored "$(basename "$f" .tar.gz)")"
}

cmd_snapshot() {
    case ${1:-list} in
        list|ls) snapshot_list ;;
        create|new) ok "$(t snap_created "$(basename "$(snapshot_create "${2:-manual}")" .tar.gz)")" ;;
        restore) confirm "$(t confirm_snap_restore)" n || return 0; snapshot_restore "${2:-1}" ;;
        *) die "usage: tinybox snapshot list | create [LABEL] | restore N" ;;
    esac
}

menu_snapshot() {
    local v
    snapshot_list
    printf '\n  1) %s\n  2) %s\n  0) %s\n' "$(t snap_create)" "$(t snap_restore)" "$(t back)"
    case $(ask "$(t choose)" 0) in
        1) cmd_snapshot create manual ;;
        2) v=$(ask "$(t choose)" 1); ( cmd_snapshot restore "$v" ) || true ;;
    esac
    pause
}

# ---------- self update ----------
# Updates to the latest release (or TB_REF, a branch or tag). The archive is fetched by commit and every
# file is checked against that commit's tree as GitHub reports it (git blob SHA-1), so what runs is
# exactly what the release tag points to. Then the current state is snapshotted, the scripts are
# installed and the new version rebuilds the configuration; on any failure everything returns to the
# snapshot.
gh_api() { fetch "https://api.github.com/repos/${REPO_OWNER}/${REPO_NAME}/$1" 2>/dev/null; }

git_blob_sha() { # FILE -> SHA-1 of the git blob object
    { printf 'blob %d\0' "$(wc -c <"$1")"; cat "$1"; } | sha1sum | awk '{print $1}'
}

# tree_verify DIR COMMIT: files under DIR match the commit; nothing missing, nothing extra in lib/ and templates/
tree_verify() {
    local dir=$1 commit=$2 tree line sha path n=0
    tree=$(gh_api "git/trees/${commit}?recursive=1" | jq -r 'select(.truncated == false) | .tree[] | select(.type == "blob") | "\(.sha) \(.path)"') || return 1
    [[ -n $tree ]] || return 1
    while read -r sha path; do
        [[ -n $path ]] || continue
        [[ -f $dir/$path ]] || return 1
        [[ $(git_blob_sha "$dir/$path") == "$sha" ]] || { err "$(t update_file_mismatch "$path")"; return 1; }
        n=$((n + 1))
    done <<<"$tree"
    while IFS= read -r path; do
        grep -qxF "${path#"$dir"/}" <<<"$(cut -d' ' -f2- <<<"$tree")" || { err "$(t update_file_mismatch "${path#"$dir"/}")"; return 1; }
    done < <(find "$dir/lib" "$dir/templates" "$dir/tinybox.sh" -type f)
    (( n > 0 ))
}

cmd_self_update() { # [--force]
    [[ $REPO_OWNER != "__""OWNER__" ]] || die "$(t repo_unset)"
    local ref=${TB_REF:-} commit tmp src f snap newver
    if [[ -z $ref ]]; then
        ref=$(latest_release "${REPO_OWNER}/${REPO_NAME}") || die "$(t update_no_release)"
    fi
    commit=$(gh_api "commits/${ref}" | jq -r '.sha // empty' 2>/dev/null) || true
    [[ $commit =~ ^[0-9a-f]{40}$ ]] || die "$(t update_no_commit "$ref")"
    tmp=$(mktemp -d)
    fetch "https://github.com/${REPO_OWNER}/${REPO_NAME}/archive/${commit}.tar.gz" "$tmp/src.tgz" || { rm -rf "$tmp"; die "$(t download_fail) $ref"; }
    tar -xzf "$tmp/src.tgz" -C "$tmp" || { rm -rf "$tmp"; die "$(t download_fail) $ref"; }
    src=$(find "$tmp" -maxdepth 1 -mindepth 1 -type d | head -n1)
    [[ -f $src/tinybox.sh ]] || { rm -rf "$tmp"; die "unexpected archive layout"; }
    if tree_verify "$src" "$commit"; then
        ok "$(t update_verified "$ref" "${commit:0:12}")"
    elif [[ ${TB_ALLOW_UNVERIFIED:-0} == 1 ]]; then
        warn "$(t checksum_skip)"
    else
        rm -rf "$tmp"; die "$(t update_unverified "$ref")"
    fi
    for f in "$src/tinybox.sh" "$src"/lib/*.sh; do bash -n "$f" || { rm -rf "$tmp"; die "downloaded script has syntax errors: ${f##*/}"; }; done
    newver=$(bash "$src/tinybox.sh" version 2>/dev/null || echo '?')
    info "TinyBox: $TB_VERSION -> $newver ($ref)"
    if [[ $newver == "$TB_VERSION" && ${1:-} != --force && -z ${TB_REF:-} ]]; then
        rm -rf "$tmp"; ok "TinyBox $TB_VERSION $(t up_to_date)"; return 0
    fi
    snap=$(snapshot_create "pre-update-$TB_VERSION") || { rm -rf "$tmp"; die "$(t snap_fail)"; }
    TB_HOME=$src self_install
    rm -rf "$tmp"
    if "$TB_DIR/script/tinybox.sh" _regen && svc_active "$SVC_CORE"; then
        ok "$(t script_updated "$newver")"
    else
        err "$(t update_failed_rollback)"
        snapshot_restore "$snap"
        # let the restored version rewrite its own service files
        "$TB_DIR/script/tinybox.sh" _regen >/dev/null 2>&1 || true
        return 1
    fi
}

# one-time and repeatable migrations; called by _regen after an update
migrate() {
    local from=${TB_SCHEMA:-1}
    if (( from < 2 )); then
        # 1.0.x -> 1.1: owner user renamed in inbounds (credentials unchanged), new defaults
        [[ -n ${TRAFFIC_ACCT:-} ]] || cfg_set TRAFFIC_ACCT on
        log INFO "migrated config schema $from -> 2"
    fi
    if (( from < 3 )); then
        # 1.1 -> 1.2: new settings keep their old behaviour (aggregated subscription named after the
        # node prefix, Hysteria2 obfuscation on); credentials, ports, names and URLs are untouched
        log INFO "migrated config schema $from -> 3"
    fi
    have nft || pkg_try nftables
    have nft && NFT_STATE=''
    if [[ $(jq --version 2>/dev/null) =~ ^jq-1\.[0-6]([^0-9]|$) ]]; then ( jq_static_install ) || true; fi
    # 1.2.1: re-read merged remotes through the stricter parser; logs and backups become owner-only
    [[ -s $(merge_file) ]] && { merge_refresh quiet || true; }
    chmod 600 /root/tinybox-backup-*.tar.gz 2>/dev/null || true
    cfg_set TB_SCHEMA "$TB_SCHEMA_VERSION"
}

# ---------- uninstall ----------
cmd_uninstall() {
    local purge_log=0 a
    for a in "$@"; do [[ $a == --purge ]] && purge_log=1; done
    # never remove anything but a TinyBox directory, whatever TB_DIR says
    if [[ $TB_DIR != /?*/* && $TB_DIR != /etc/tinybox ]] || [[ ! -f $TB_DIR/tinybox.conf && ! -d $TB_DIR/script ]]; then
        die "$(t uninstall_bad_dir "$TB_DIR")"
    fi
    warn "$(t uninstall_warn)"
    confirm "$(t confirm_uninstall)" n || return 0
    tick_remove
    argo_remove
    svc_remove "$SVC_SUB"
    svc_remove "$SVC_CORE"
    rm -rf "/etc/systemd/system/${SVC_SUB}.service.d"
    nft_remove
    fw_close_all
    if [[ ${OPTIMIZED:-0} == 1 || -f $SYSCTL_FILE || -f $(OPT_STATE) ]]; then opt_revert; fi
    if [[ ${SSH_HARDENED:-0} == 1 ]] && confirm "$(t ask_ssh_revert)" y; then ssh_revert; fi
    if [[ -x $(ACME_HOME)/acme.sh ]]; then
        "$(ACME_HOME)/acme.sh" --uninstall --config-home "$(ACME_HOME)/data" >/dev/null 2>&1 || true
    fi
    cron_remove_all
    local l
    for l in /usr/local/bin/tinybox /usr/local/bin/tb; do
        if [[ -L $l && $(readlink "$l") == "$TB_DIR/script/tinybox.sh" ]]; then rm -f "$l"; fi
    done
    rm -rf "${TB_DIR:?}"
    [[ $purge_log == 1 ]] && rm -f "$TB_LOG"
    printf '%s[+]%s %s\n' "$C_GREEN" "$C_RESET" "$(t uninstall_done)"
}
