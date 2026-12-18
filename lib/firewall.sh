# shellcheck shell=bash
# TinyBox - firewall integration (ufw / firewalld / iptables). Only acts when a firewall is active.

fw_backend() {
    if have ufw && ufw status 2>/dev/null | grep -ci '^Status: active' >/dev/null; then echo ufw
    elif have firewall-cmd && firewall-cmd --state >/dev/null 2>&1; then echo firewalld
    elif have iptables && iptables -S INPUT 2>/dev/null | grep -Ec '^-P INPUT (DROP|REJECT)|-j (DROP|REJECT)' >/dev/null; then echo iptables
    else echo none; fi
}

fw_record() { # add PORT/PROTO to FW_OPENED
    local entry="$1/$2" list=" ${FW_OPENED:-} "
    [[ $list == *" $entry "* ]] && return 0
    cfg_set FW_OPENED "$(printf '%s %s' "${FW_OPENED:-}" "$entry" | xargs)"
}

fw_unrecord() {
    local entry="$1/$2" out='' e
    for e in ${FW_OPENED:-}; do [[ $e == "$entry" ]] || out+="$e "; done
    cfg_set FW_OPENED "$(printf '%s' "$out" | xargs)"
}

fw_save_iptables() {
    if have netfilter-persistent; then netfilter-persistent save >/dev/null 2>&1 || true
    elif have service && [[ -f /etc/sysconfig/iptables ]]; then service iptables save >/dev/null 2>&1 || true
    elif [[ -d /etc/iptables ]]; then
        iptables-save >/etc/iptables/rules.v4 2>/dev/null || true
        have ip6tables-save && ip6tables-save >/etc/iptables/rules.v6 2>/dev/null || true
    fi
}

fw_open() { # PORT PROTO
    local port=$1 proto=$2 be
    be=$(fw_backend)
    case $be in
        ufw) ufw allow "${port}/${proto}" comment tinybox >/dev/null 2>&1 || ufw allow "${port}/${proto}" >/dev/null 2>&1 ;;
        firewalld)
            firewall-cmd --permanent --add-port="${port}/${proto}" >/dev/null 2>&1
            firewall-cmd --reload >/dev/null 2>&1 ;;
        iptables)
            iptables -C INPUT -p "$proto" --dport "$port" -m comment --comment tinybox -j ACCEPT 2>/dev/null \
                || iptables -I INPUT -p "$proto" --dport "$port" -m comment --comment tinybox -j ACCEPT 2>/dev/null || true
            if have ip6tables; then
                ip6tables -C INPUT -p "$proto" --dport "$port" -m comment --comment tinybox -j ACCEPT 2>/dev/null \
                    || ip6tables -I INPUT -p "$proto" --dport "$port" -m comment --comment tinybox -j ACCEPT 2>/dev/null || true
            fi
            fw_save_iptables ;;
        *) return 0 ;;
    esac
    fw_record "$port" "$proto"
    log INFO "firewall($be) open $port/$proto"
}

fw_close() { # PORT PROTO
    local port=$1 proto=$2 be
    [[ " ${FW_OPENED:-} " == *" $port/$proto "* ]] || return 0
    be=$(fw_backend)
    case $be in
        ufw) ufw delete allow "${port}/${proto}" >/dev/null 2>&1 || true ;;
        firewalld)
            firewall-cmd --permanent --remove-port="${port}/${proto}" >/dev/null 2>&1 || true
            firewall-cmd --reload >/dev/null 2>&1 || true ;;
        iptables)
            iptables -D INPUT -p "$proto" --dport "$port" -m comment --comment tinybox -j ACCEPT 2>/dev/null || true
            have ip6tables && { ip6tables -D INPUT -p "$proto" --dport "$port" -m comment --comment tinybox -j ACCEPT 2>/dev/null || true; }
            fw_save_iptables ;;
    esac
    fw_unrecord "$port" "$proto"
}

fw_close_all() {
    local e
    for e in ${FW_OPENED:-}; do fw_close "${e%/*}" "${e#*/}"; done
}

# open every port the current config needs
fw_sync() {
    local p
    for p in $(proto_list_enabled); do fw_open "$(proto_port "$p")" "$(proto_transport "$p")"; done
    [[ -n ${SUB_PORT:-} ]] && fw_open "$SUB_PORT" tcp
    [[ ${DOMAIN_REDIRECT:-0} == 1 || ${CERT_METHOD:-} == caddy || ${CERT_METHOD:-} == http ]] && [[ -n ${DOMAIN:-} ]] && fw_open 80 tcp
    return 0
}
