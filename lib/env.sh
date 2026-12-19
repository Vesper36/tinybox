# shellcheck shell=bash
# TinyBox - environment detection.

OS_ID='' OS_LIKE='' OS_VER='' OS_NAME='' PKG_MGR='' INIT_SYS='' ARCH='' ARCH_RAW=''
VIRT='' MEM_MB=0 DISK_MB=0 KERNEL='' BBR_OK=0 IN_CONTAINER=0 HAS_IPV6=0

detect_os() {
    if [[ -r /etc/os-release ]]; then
        # shellcheck disable=SC1091
        OS_ID=$(. /etc/os-release && printf '%s' "${ID:-}")
        OS_LIKE=$(. /etc/os-release && printf '%s' "${ID_LIKE:-}")
        OS_VER=$(. /etc/os-release && printf '%s' "${VERSION_ID:-}")
        OS_NAME=$(. /etc/os-release && printf '%s' "${PRETTY_NAME:-$ID}")
    elif [[ -r /etc/redhat-release ]]; then
        OS_ID=centos; OS_LIKE=rhel; OS_NAME=$(cat /etc/redhat-release)
        OS_VER=$(grep -oE '[0-9]+' /etc/redhat-release | head -n1)
    else
        OS_ID=unknown; OS_NAME=$(uname -s)
    fi
    if have apt-get; then PKG_MGR=apt
    elif have dnf; then PKG_MGR=dnf
    elif have yum; then PKG_MGR=yum
    elif have apk; then PKG_MGR=apk
    elif have pacman; then PKG_MGR=pacman
    elif have zypper; then PKG_MGR=zypper
    else PKG_MGR=none; fi
}

detect_init() {
    if [[ -d /run/systemd/system ]] && have systemctl; then INIT_SYS=systemd
    elif have openrc-run || [[ -x /sbin/openrc-run ]]; then INIT_SYS=openrc
    else INIT_SYS=none; fi
}

detect_arch() {
    ARCH_RAW=$(uname -m)
    case $ARCH_RAW in
        x86_64|amd64) ARCH=amd64 ;;
        aarch64|arm64) ARCH=arm64 ;;
        armv7*|armv8l) ARCH=armv7 ;;
        armv6*) ARCH=armv6 ;;
        s390x) ARCH=s390x ;;
        i386|i686) ARCH=386 ;;
        riscv64) ARCH=riscv64 ;;
        *) ARCH='' ;;
    esac
}

detect_virt() {
    VIRT=''
    if have systemd-detect-virt; then
        VIRT=$(systemd-detect-virt 2>/dev/null || true)
    fi
    if [[ -z $VIRT || $VIRT == none ]]; then
        if [[ -e /proc/user_beancounters && ! -e /proc/bc ]]; then VIRT=openvz
        elif [[ -e /dev/incus || -d /dev/.incus ]]; then VIRT=incus
        elif [[ -e /dev/lxd || -d /dev/.lxd-mounts ]]; then VIRT=lxc
        elif [[ -f /.dockerenv ]]; then VIRT=docker
        elif [[ -f /run/.containerenv ]]; then VIRT=podman
        elif [[ -r /proc/1/environ ]] && tr '\0' '\n' </proc/1/environ | grep -c '^container=' >/dev/null; then
            VIRT=$(tr '\0' '\n' </proc/1/environ | sed -n 's/^container=//p' | head -n1)
        elif grep -qa 'lxc' /proc/1/cgroup 2>/dev/null; then VIRT=lxc
        elif [[ -r /sys/class/dmi/id/product_name ]]; then
            case $(tr '[:upper:]' '[:lower:]' </sys/class/dmi/id/product_name) in
                *kvm*|*qemu*|*standard\ pc*) VIRT=kvm ;;
                *vmware*) VIRT=vmware ;;
                *virtualbox*) VIRT=oracle ;;
                *hvm*|*xen*) VIRT=xen ;;
                *) grep -q hypervisor /proc/cpuinfo 2>/dev/null && VIRT=vm || VIRT=none ;;
            esac
        else
            VIRT=none
        fi
    fi
    case $VIRT in
        openvz|lxc|lxc-libvirt|incus|docker|podman|systemd-nspawn|rkt|wsl|proot|container-other) IN_CONTAINER=1 ;;
        *) IN_CONTAINER=0 ;;
    esac
}

detect_resources() {
    local kb limit
    kb=$(awk '/^MemTotal:/{print $2}' /proc/meminfo 2>/dev/null || echo 0)
    MEM_MB=$(( ${kb:-0} / 1024 ))
    # cgroup limit inside containers
    limit=''
    if [[ -r /sys/fs/cgroup/memory.max ]]; then limit=$(cat /sys/fs/cgroup/memory.max)
    elif [[ -r /sys/fs/cgroup/memory/memory.limit_in_bytes ]]; then limit=$(cat /sys/fs/cgroup/memory/memory.limit_in_bytes); fi
    if [[ $limit =~ ^[0-9]+$ ]] && (( limit / 1048576 > 0 && limit / 1048576 < MEM_MB )); then
        MEM_MB=$(( limit / 1048576 ))
    fi
    DISK_MB=$(df -Pm / 2>/dev/null | awk 'NR==2{print $4}')
    DISK_MB=${DISK_MB:-0}
    KERNEL=$(uname -r)
    [[ -e /proc/net/if_inet6 ]] && HAS_IPV6=1 || HAS_IPV6=0
}

kernel_ge() { # MAJOR MINOR
    local maj min
    maj=$(printf '%s' "$KERNEL" | cut -d. -f1); min=$(printf '%s' "$KERNEL" | cut -d. -f2 | grep -oE '^[0-9]+')
    (( maj > $1 || (maj == $1 && ${min:-0} >= $2) ))
}

detect_bbr() {
    BBR_OK=0
    if grep -qw bbr /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null; then
        BBR_OK=1
    elif kernel_ge 4 9 && [[ $IN_CONTAINER == 0 ]]; then
        if modprobe -n tcp_bbr >/dev/null 2>&1 || modinfo tcp_bbr >/dev/null 2>&1; then BBR_OK=1; fi
    fi
}

bbr_active() {
    [[ $(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null) == bbr ]]
}

# ---------- network ----------
public_ip() { # 4|6
    local v=$1 u ip
    for u in https://api.ipify.org https://ifconfig.co/ip https://ip.sb https://icanhazip.com; do
        [[ $v == 6 ]] && u=${u/api.ipify.org/api6.ipify.org}
        ip=$(curl -"$v" -fsS --connect-timeout 4 -m 6 "$u" 2>/dev/null | tr -d '[:space:]') || true
        if [[ $v == 4 && $ip =~ ^[0-9]+(\.[0-9]+){3}$ ]]; then printf '%s' "$ip"; return 0; fi
        if [[ $v == 6 && $ip == *:* && $ip =~ ^[0-9a-fA-F:]+$ ]]; then printf '%s' "$ip"; return 0; fi
    done
    return 1
}

local_has_ip() {
    if have ip; then ip -o addr show 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | grep -cxF "$1" >/dev/null
    else hostname -I 2>/dev/null | tr ' ' '\n' | grep -cxF "$1" >/dev/null; fi
}

# Refresh and cache public addresses; sets PUBLIC_V4 PUBLIC_V6 IS_NAT
detect_network() {
    local v4 v6
    v4=$(public_ip 4 || true)
    v6=''
    [[ $HAS_IPV6 == 1 ]] && v6=$(public_ip 6 || true)
    PUBLIC_V4=$v4; PUBLIC_V6=$v6
    IS_NAT=0
    if [[ -n $v4 ]] && ! local_has_ip "$v4"; then IS_NAT=1; fi
    if [[ -z $v4 && -n $v6 ]] && ! local_has_ip "$v6"; then IS_NAT=1; fi
}

# Host used in share links
link_host() {
    if [[ -n ${PUBLIC_HOST:-} ]]; then printf '%s' "$PUBLIC_HOST"
    elif [[ -n ${PUBLIC_V4:-} ]]; then printf '%s' "$PUBLIC_V4"
    elif [[ -n ${PUBLIC_V6:-} ]]; then printf '[%s]' "$PUBLIC_V6"
    else printf '%s' '127.0.0.1'; fi
}

# a host for links: IPv6 literals in brackets
link_host_norm() { local h=${1#[}; h=${h%]}; if [[ $h == *:* ]]; then printf '[%s]' "$h"; else printf '%s' "$h"; fi; }
host_bare() { local h=${1#[}; printf '%s' "${h%]}"; }

# Host for client configs (no brackets)
plain_host() { link_host | tr -d '[]'; }

existing_proxies() {
    local names='xray|v2ray|sing-box|hysteria|tuic-server|trojan|ss-server|ssserver|naive|x-ui|3x-ui|gost|brook'
    # shellcheck disable=SC2009
    ps -eo comm= 2>/dev/null | grep -E "^(${names})" | grep -v '^$' | sort -u | tr '\n' ' ' || true
}

listening_ports() {
    if have ss; then
        ss -tuln 2>/dev/null | awk 'NR>1{split($5,a,":"); p=a[length(a)]; print $1"/"p}' | sort -u -t/ -k2n | tr '\n' ' '
    fi
}

detect_all() {
    detect_os; detect_init; detect_arch; detect_virt; detect_resources; detect_bbr
}

env_report() {
    title "$(t env_title)"
    printf '  %-14s %s\n' "OS" "$OS_NAME ($OS_ID $OS_VER)"
    printf '  %-14s %s\n' "Kernel" "$KERNEL"
    printf '  %-14s %s / %s\n' "Arch" "$ARCH_RAW" "${ARCH:-unsupported}"
    printf '  %-14s %s\n' "Init" "$INIT_SYS"
    printf '  %-14s %s\n' "Package" "$PKG_MGR"
    printf '  %-14s %s%s\n' "Virt" "$VIRT" "$([[ $IN_CONTAINER == 1 ]] && printf ' (container)')"
    printf '  %-14s %s MB\n' "RAM" "$MEM_MB"
    printf '  %-14s %s MB free\n' "Disk" "$DISK_MB"
    printf '  %-14s %s\n' "IPv4" "${PUBLIC_V4:--}"
    printf '  %-14s %s\n' "IPv6" "${PUBLIC_V6:--}"
    printf '  %-14s %s\n' "NAT" "$([[ ${IS_NAT:-0} == 1 ]] && echo yes || echo no)"
    printf '  %-14s %s (active: %s)\n' "BBR" "$([[ $BBR_OK == 1 ]] && echo supported || echo no)" \
        "$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null || echo '?')"
    printf '  %-14s %s\n' "Proxies" "$(existing_proxies)"
    printf '  %-14s %s\n' "Listening" "$(listening_ports | cut -c1-200)"
}
