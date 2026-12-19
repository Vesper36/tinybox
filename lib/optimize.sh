# shellcheck shell=bash
# TinyBox - adaptive system optimization (all changes revertible).

SYSCTL_FILE=/etc/sysctl.d/99-tinybox.conf
LIMITS_FILE=/etc/security/limits.d/99-tinybox.conf
JOURNALD_FILE=/etc/systemd/journald.conf.d/99-tinybox.conf
MODULES_FILE=/etc/modules-load.d/tinybox-bbr.conf
SWAP_FILE=/swapfile-tinybox
OPT_STATE() { printf '%s/optimize.list' "$TB_BACKUP_DIR"; }

opt_mark() { mkdir -p "$TB_BACKUP_DIR"; grep -qxF "$1" "$(OPT_STATE)" 2>/dev/null || echo "$1" >>"$(OPT_STATE)"; }
opt_has()  { grep -qxF "$1" "$(OPT_STATE)" 2>/dev/null; }

# buffer ceiling (bytes) scaled by RAM
opt_buf_max() {
    if   (( MEM_MB <= 512 ));  then echo 4194304
    elif (( MEM_MB <= 1024 )); then echo 8388608
    elif (( MEM_MB <= 2048 )); then echo 16777216
    elif (( MEM_MB <= 4096 )); then echo 33554432
    else echo 67108864; fi
}

opt_sysctl_lines() {
    local max; max=$(opt_buf_max)
    if [[ $BBR_OK == 1 ]]; then
        echo "net.core.default_qdisc = fq"
        echo "net.ipv4.tcp_congestion_control = bbr"
    fi
    cat <<EOF
net.core.rmem_max = $max
net.core.wmem_max = $max
net.core.rmem_default = 262144
net.core.wmem_default = 262144
net.ipv4.tcp_rmem = 4096 131072 $max
net.ipv4.tcp_wmem = 4096 65536 $max
net.ipv4.udp_rmem_min = 8192
net.ipv4.udp_wmem_min = 8192
net.core.netdev_max_backlog = 16384
net.core.somaxconn = 4096
net.ipv4.tcp_max_syn_backlog = 8192
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_notsent_lowat = 16384
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_keepalive_time = 600
net.ipv4.ip_local_port_range = 10240 65000
fs.file-max = 1048576
EOF
    if [[ $IN_CONTAINER == 0 ]] && (( MEM_MB < 2048 )); then echo "vm.swappiness = 10"; fi
}

opt_apply_sysctl() {
    local line key val cur applied=0 failed=0 tmp
    mkdir -p "$TB_BACKUP_DIR" /etc/sysctl.d
    if [[ $BBR_OK == 1 && $IN_CONTAINER == 0 ]]; then
        modprobe tcp_bbr 2>/dev/null || true
        [[ -d /etc/modules-load.d ]] && { echo tcp_bbr >"$MODULES_FILE"; chmod 644 "$MODULES_FILE"; opt_mark modules; }
    fi
    tmp=$(mktemp)
    echo "# Managed by TinyBox. Remove with: tinybox optimize --revert" >"$tmp"
    while IFS= read -r line; do
        key=${line%% =*}; val=${line#*= }
        [[ -r /proc/sys/${key//.//} ]] || continue
        cur=$(sysctl -n "$key" 2>/dev/null | tr '\t' ' ') || continue
        grep -q "^${key}=" "$TB_BACKUP_DIR/sysctl.orig" 2>/dev/null || echo "${key}=${cur}" >>"$TB_BACKUP_DIR/sysctl.orig"
        if sysctl -w "${key}=${val}" >/dev/null 2>&1; then
            echo "$line" >>"$tmp"; applied=$((applied + 1))
        else
            failed=$((failed + 1)); log WARN "sysctl not permitted: $key"
        fi
    done < <(opt_sysctl_lines)
    if (( applied > 0 )); then
        mv -f "$tmp" "$SYSCTL_FILE"; chmod 644 "$SYSCTL_FILE"; opt_mark sysctl
        ok "$(t opt_sysctl_done "$applied" "$failed")"
    else
        rm -f "$tmp"; warn "$(t opt_sysctl_skip)"
    fi
}

opt_apply_swap() {
    local size_mb
    [[ $IN_CONTAINER == 1 ]] && { info "$(t opt_swap_container)"; return 0; }
    (( MEM_MB >= 1024 )) && return 0
    if [[ $(awk 'NR>1' /proc/swaps 2>/dev/null | wc -l) -gt 0 ]]; then info "$(t opt_swap_exists)"; return 0; fi
    if (( DISK_MB < 3072 )); then size_mb=256; elif (( DISK_MB < 8192 )); then size_mb=512; else size_mb=1024; fi
    info "$(t opt_swap_create "$size_mb")"
    if ! { fallocate -l "${size_mb}M" "$SWAP_FILE" 2>/dev/null || dd if=/dev/zero of="$SWAP_FILE" bs=1M count="$size_mb" status=none; }; then
        warn "swap file creation failed"; rm -f "$SWAP_FILE"; return 0
    fi
    chmod 600 "$SWAP_FILE"
    if mkswap "$SWAP_FILE" >/dev/null 2>&1 && swapon "$SWAP_FILE" 2>/dev/null; then
        backup_file /etc/fstab >/dev/null
        grep -q "^$SWAP_FILE " /etc/fstab || echo "$SWAP_FILE none swap sw 0 0" >>/etc/fstab
        opt_mark swap; ok "swap ${size_mb}M"
    else
        warn "swapon not permitted; removing swap file"; rm -f "$SWAP_FILE"
    fi
}

opt_apply_journald() {
    [[ $INIT_SYS == systemd && -d /etc/systemd ]] || return 0
    local cap=100M
    (( MEM_MB < 1024 )) && cap=50M
    mkdir -p "$(dirname "$JOURNALD_FILE")"
    printf '# Managed by TinyBox\n[Journal]\nSystemMaxUse=%s\nRuntimeMaxUse=%s\nMaxRetentionSec=1week\n' "$cap" "$cap" >"$JOURNALD_FILE"
    chmod 644 "$JOURNALD_FILE"
    systemctl restart systemd-journald 2>/dev/null || true
    opt_mark journald; ok "journald cap $cap"
}

opt_apply_limits() {
    [[ -d /etc/security ]] || return 0
    mkdir -p /etc/security/limits.d
    printf '# Managed by TinyBox\n* soft nofile 1048576\n* hard nofile 1048576\nroot soft nofile 1048576\nroot hard nofile 1048576\n' >"$LIMITS_FILE"
    chmod 644 "$LIMITS_FILE"
    opt_mark limits; ok "nofile limit 1048576"
}

opt_apply() {
    title "$(t opt_title)"
    info "RAM ${MEM_MB}MB, virt ${VIRT}, kernel ${KERNEL}, BBR $([[ $BBR_OK == 1 ]] && echo yes || echo no)"
    if [[ $IN_CONTAINER == 1 ]]; then warn "$(t opt_container)"; fi
    if [[ $BBR_OK == 0 ]]; then warn "$(t opt_no_bbr)"; fi
    opt_apply_sysctl
    opt_apply_swap
    opt_apply_journald
    opt_apply_limits
    cfg_set OPTIMIZED 1
    if bbr_active; then ok "$(t opt_bbr_on)"; fi
}

opt_revert() {
    title "$(t opt_revert_title)"
    local line key val
    if opt_has sysctl || [[ -f $SYSCTL_FILE ]]; then
        rm -f "$SYSCTL_FILE"
        if [[ -f $TB_BACKUP_DIR/sysctl.orig ]]; then
            while IFS= read -r line; do
                key=${line%%=*}; val=${line#*=}
                sysctl -w "${key}=${val}" >/dev/null 2>&1 || true
            done <"$TB_BACKUP_DIR/sysctl.orig"
            rm -f "$TB_BACKUP_DIR/sysctl.orig"
        fi
        ok "sysctl reverted"
    fi
    rm -f "$MODULES_FILE"
    if opt_has swap || [[ -f $SWAP_FILE ]]; then
        swapoff "$SWAP_FILE" 2>/dev/null || true
        rm -f "$SWAP_FILE"
        if [[ -f /etc/fstab ]]; then
            local tmp; tmp=$(mktemp)
            grep -v "^$SWAP_FILE " /etc/fstab >"$tmp" && cat "$tmp" >/etc/fstab
            rm -f "$tmp"
        fi
        ok "swap removed"
    fi
    if [[ -f $JOURNALD_FILE ]]; then
        rm -f "$JOURNALD_FILE"; systemctl restart systemd-journald 2>/dev/null || true; ok "journald reverted"
    fi
    if [[ -f $LIMITS_FILE ]]; then rm -f "$LIMITS_FILE"; ok "limits reverted"; fi
    rm -f "$(OPT_STATE)"
    cfg_set OPTIMIZED 0
}

opt_status() {
    printf '  %-16s %s\n' "congestion" "$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)"
    printf '  %-16s %s\n' "qdisc" "$(cat /proc/sys/net/core/default_qdisc 2>/dev/null)"
    printf '  %-16s %s\n' "rmem_max" "$(cat /proc/sys/net/core/rmem_max 2>/dev/null)"
    printf '  %-16s %s\n' "swap" "$(awk 'NR>1{s+=$3} END{print int(s/1024)" MB"}' /proc/swaps 2>/dev/null)"
    printf '  %-16s %s\n' "tinybox sysctl" "$([[ -f $SYSCTL_FILE ]] && echo applied || echo -)"
}

# ---------------- SSH hardening (opt-in only) ----------------
SSHD_CONF=/etc/ssh/sshd_config
SSHD_DROPIN=/etc/ssh/sshd_config.d/00-tinybox.conf

ssh_uses_dropin() {
    grep -Eqi '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config\.d/\*\.conf' "$SSHD_CONF" 2>/dev/null
}

ssh_service_name() {
    if [[ $INIT_SYS == systemd ]]; then
        if systemctl list-unit-files 2>/dev/null | grep -c '^ssh\.service' >/dev/null; then echo ssh; else echo sshd; fi
    else
        echo sshd
    fi
}

ssh_reload() {
    local svc; svc=$(ssh_service_name)
    if [[ $INIT_SYS == systemd ]]; then
        # socket-activated ssh (Ubuntu 22.10+) needs the socket restarted for a port change
        if systemctl is-active ssh.socket >/dev/null 2>&1; then
            systemctl daemon-reload; systemctl restart ssh.socket 2>/dev/null || true
        fi
        systemctl restart "$svc"
    else
        rc-service "$svc" restart 8>&-
    fi
}

ssh_set() { # KEY VALUE
    local k=$1 v=$2 tmp
    backup_file "$SSHD_CONF" >/dev/null
    if ssh_uses_dropin; then
        mkdir -p /etc/ssh/sshd_config.d
        touch "$SSHD_DROPIN"
        tmp=$(mktemp); grep -vi "^${k} " "$SSHD_DROPIN" >"$tmp" || true
        echo "$k $v" >>"$tmp"; mv -f "$tmp" "$SSHD_DROPIN"; chmod 600 "$SSHD_DROPIN"
    else
        tmp=$(mktemp)
        { echo "$k $v"; sed -E "s/^[[:space:]]*#?[[:space:]]*(${k})[[:space:]].*/# \\1 (overridden by TinyBox)/I" "$SSHD_CONF"; } >"$tmp"
        cat "$tmp" >"$SSHD_CONF"; rm -f "$tmp"
    fi
}

ssh_validate_or_restore() {
    local sshd; sshd=$(command -v sshd || echo /usr/sbin/sshd)
    mkdir -p /run/sshd 2>/dev/null || true
    if ! "$sshd" -t 2>/dev/null; then
        err "$(t ssh_invalid)"
        rm -f "$SSHD_DROPIN"; restore_file "$SSHD_CONF" || true
        return 1
    fi
}

ssh_change_port() {
    local port=${1:-}
    [[ -f $SSHD_CONF ]] || die "sshd_config not found"
    [[ -n $port ]] || port=$(ask "$(t ssh_new_port)" "$(random_port tcp 20000 40000)")
    is_port "$port" || die "invalid port"
    port_in_use "$port" tcp && die "$(t port_busy "$port")"
    warn "$(t ssh_port_warn "$port")"
    confirm "$(t ssh_confirm_port "$port")" n || return 0
    fw_open "$port" tcp
    if have semanage && have getenforce && [[ $(getenforce) != Disabled ]]; then
        semanage port -a -t ssh_port_t -p tcp "$port" 2>/dev/null || semanage port -m -t ssh_port_t -p tcp "$port" 2>/dev/null || true
    fi
    ssh_set Port "$port"
    ssh_validate_or_restore || return 1
    ssh_reload && ok "$(t ssh_port_done "$port")"
    cfg_set SSH_HARDENED 1
}

ssh_key_only() {
    local has_key=0 f
    for f in /root/.ssh/authorized_keys /home/*/.ssh/authorized_keys; do
        [[ -s $f ]] && has_key=1
    done
    if [[ $has_key == 0 ]]; then err "$(t ssh_no_keys)"; return 1; fi
    warn "$(t ssh_keyonly_warn)"
    confirm "$(t ssh_confirm_keyonly)" n || return 0
    ssh_set PasswordAuthentication no
    ssh_set KbdInteractiveAuthentication no
    ssh_set PermitRootLogin prohibit-password
    ssh_validate_or_restore || return 1
    ssh_reload && ok "$(t ssh_keyonly_done)"
    cfg_set SSH_HARDENED 1
}

ssh_revert() {
    local changed=0
    [[ -f $SSHD_DROPIN ]] && { rm -f "$SSHD_DROPIN"; changed=1; }
    restore_file "$SSHD_CONF" && changed=1
    if [[ $changed == 1 ]]; then
        ssh_validate_or_restore || true
        ssh_reload || true
        ok "$(t ssh_reverted)"
    else
        info "$(t nothing_to_do)"
    fi
    cfg_set SSH_HARDENED 0
}

ssh_menu() {
    while true; do
        title "$(t ssh_title)"
        warn "$(t ssh_menu_warn)"
        printf '  1) %s\n  2) %s\n  3) %s\n  0) %s\n' "$(t ssh_m_port)" "$(t ssh_m_keyonly)" "$(t ssh_m_revert)" "$(t back)"
        case $(ask "$(t choose)" 0) in
            1) ssh_change_port '' || true; pause ;;
            2) ssh_key_only || true; pause ;;
            3) ssh_revert || true; pause ;;
            *) return 0 ;;
        esac
    done
}
