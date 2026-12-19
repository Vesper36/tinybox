# shellcheck shell=bash
# TinyBox - common helpers: output, logging, config store, downloads, packages.

# ---------- colors ----------
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'
    C_BLUE=$'\033[34m'; C_CYAN=$'\033[36m'; C_BOLD=$'\033[1m'
    C_DIM=$'\033[2m'; C_RESET=$'\033[0m'
else
    C_RED=''; C_GREEN=''; C_YELLOW=''; C_BLUE=''; C_CYAN=''; C_BOLD=''; C_DIM=''; C_RESET=''
fi
export C_RED C_GREEN C_YELLOW C_BLUE C_CYAN C_BOLD C_DIM C_RESET

# ---------- logging ----------
log() {
    local ts
    ts=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo '-')
    { printf '%s [%s] %s\n' "$ts" "${1:-INFO}" "${*:2}" >>"$TB_LOG"; } 2>/dev/null || true
}

info()  { printf '%s[*]%s %s\n' "$C_BLUE" "$C_RESET" "$*"; log INFO "$*"; }
ok()    { printf '%s[+]%s %s\n' "$C_GREEN" "$C_RESET" "$*"; log OK "$*"; }
warn()  { printf '%s[!]%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; log WARN "$*"; }
err()   { printf '%s[x]%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; log ERROR "$*"; }
die()   { err "$*"; exit 1; }
title() { printf '\n%s%s== %s ==%s\n' "$C_BOLD" "$C_CYAN" "$*" "$C_RESET"; }
hr()    { printf '%s%s%s\n' "$C_DIM" "------------------------------------------------------------" "$C_RESET"; }

have() { command -v "$1" >/dev/null 2>&1; }

require_root() {
    [[ ${EUID:-$(id -u)} -eq 0 ]] || die "$(t need_root)"
}

# ---------- interaction ----------
# confirm "question" [default y|n]; honours TB_YES=1
confirm() {
    local q=$1 def=${2:-n} ans hint
    if [[ ${TB_YES:-0} == 1 ]]; then return 0; fi
    [[ -t 0 ]] || { [[ $def == y ]]; return; }
    if [[ $def == y ]]; then hint='[Y/n]'; else hint='[y/N]'; fi
    read -r -p "$(printf '%s?%s %s %s ' "$C_YELLOW" "$C_RESET" "$q" "$hint")" ans || ans=''
    ans=${ans:-$def}
    [[ $ans =~ ^[Yy] ]]
}

# ask "prompt" [default] -> echoes answer
ask() {
    local q=$1 def=${2:-} ans
    if [[ ${TB_YES:-0} == 1 || ! -t 0 ]]; then printf '%s' "$def"; return 0; fi
    if [[ -n $def ]]; then
        read -r -p "$(printf '%s?%s %s [%s]: ' "$C_YELLOW" "$C_RESET" "$q" "$def")" ans || ans=''
    else
        read -r -p "$(printf '%s?%s %s: ' "$C_YELLOW" "$C_RESET" "$q")" ans || ans=''
    fi
    printf '%s' "${ans:-$def}"
}

pause() {
    [[ -t 0 && ${TB_YES:-0} != 1 ]] || return 0
    read -r -p "$(t press_enter)" _ || true
}

# ---------- config store (KEY='value' lines, sourced) ----------
# (re)load the store; keys removed since the last load (for example by a subshell) are dropped too
CFG_KEYS=''
cfg_load() {
    local k
    for k in $CFG_KEYS; do unset "$k"; done
    CFG_KEYS=''
    if [[ -f $TB_CONF ]]; then
        # shellcheck disable=SC1090
        . "$TB_CONF"
        CFG_KEYS=$(sed -n 's/^\([A-Z][A-Z0-9_]*\)=.*/\1/p' "$TB_CONF" | xargs)
    fi
}

cfg_set() {
    local key=$1 val=${2-} tmp esc
    [[ $key =~ ^[A-Z][A-Z0-9_]*$ ]] || die "bad config key: $key"
    mkdir -p "$(dirname "$TB_CONF")"
    touch "$TB_CONF"; chmod 600 "$TB_CONF"
    esc=${val//\'/\'\\\'\'}
    tmp=$(mktemp "${TB_CONF}.XXXX")
    grep -v "^${key}=" "$TB_CONF" >"$tmp" || true
    printf "%s='%s'\n" "$key" "$esc" >>"$tmp"
    chmod 600 "$tmp"; mv -f "$tmp" "$TB_CONF"
    printf -v "$key" '%s' "$val"
    [[ " $CFG_KEYS " == *" $key "* ]] || CFG_KEYS+=" $key"
}

cfg_get() {
    local key=$1 def=${2-}
    local v=${!key-}
    printf '%s' "${v:-$def}"
}

cfg_unset() {
    local key=$1 tmp
    [[ -f $TB_CONF ]] || return 0
    tmp=$(mktemp "${TB_CONF}.XXXX")
    grep -v "^${key}=" "$TB_CONF" >"$tmp" || true
    chmod 600 "$tmp"; mv -f "$tmp" "$TB_CONF"
    unset "$key"
}

# ---------- random / encoding ----------
rand_hex() { # bytes
    local n=${1:-16}
    if have openssl; then openssl rand -hex "$n"
    else head -c "$n" /dev/urandom | od -An -tx1 | tr -d ' \n'; fi
}

rand_b64() { # bytes
    local n=${1:-16}
    if have openssl; then openssl rand -base64 "$n" | tr -d '\n'
    else head -c "$n" /dev/urandom | base64 | tr -d '\n'; fi
}

rand_pass() { # url-safe password
    rand_b64 "${1:-18}" | tr '+/' '-_' | tr -d '='
}

gen_uuid() {
    if [[ -r /proc/sys/kernel/random/uuid ]]; then cat /proc/sys/kernel/random/uuid
    elif [[ -x ${TB_SB:-} ]]; then "$TB_SB" generate uuid
    else
        local h; h=$(rand_hex 16)
        printf '%s-%s-4%s-%x%s-%s\n' "${h:0:8}" "${h:8:4}" "${h:13:3}" $(( (16#${h:16:1} & 3) | 8 )) "${h:17:3}" "${h:20:12}"
    fi
}

b64_encode() { base64 | tr -d '\n'; }

urlencode() {
    local s=$1 out='' c i
    local LC_ALL=C
    for (( i = 0; i < ${#s}; i++ )); do
        c=${s:i:1}
        case $c in
            [a-zA-Z0-9.~_-]) out+=$c ;;
            *) printf -v c '%%%02X' "'$c"; out+=$c ;;
        esac
    done
    printf '%s' "$out"
}

# Node names: keep letters/digits/CJK, drop characters that break URIs or YAML.
sanitize_name() {
    local s=$1
    s=${s//[\"\'\\\`#,:\{\}\[\]\&\|\<\>\$\;]/}
    s=${s// /-}
    printf '%s' "${s:0:48}"
}

is_port() { [[ $1 =~ ^[0-9]+$ ]] && (( $1 >= 1 && $1 <= 65535 )); }

# ---------- ports ----------
# port_in_use PORT tcp|udp
port_in_use() {
    local port=$1 proto=${2:-tcp} flag
    [[ $proto == udp ]] && flag=u || flag=t
    if have ss; then
        ss -l"${flag}"n 2>/dev/null | awk 'NR>1{print $4}' | grep -Ec "[:.]${port}\$" >/dev/null
    elif have netstat; then
        netstat -l"${flag}"n 2>/dev/null | awk 'NR>2{print $4}' | grep -Ec "[:.]${port}\$" >/dev/null
    else
        return 1
    fi
}

# random_port PROTO [min max]; honours NAT range when set
random_port() {
    local proto=${1:-tcp} lo=${2:-20000} hi=${3:-60000} p i
    if [[ -n ${NAT_RANGE:-} && $# -lt 2 ]]; then
        lo=${NAT_RANGE%-*}; hi=${NAT_RANGE#*-}
    fi
    for (( i = 0; i < 200; i++ )); do
        p=$(( lo + ( (RANDOM << 15 | RANDOM) % (hi - lo + 1) ) ))
        if ! port_in_use "$p" "$proto" && ! port_taken_by_config "$p" "$proto"; then
            printf '%s' "$p"; return 0
        fi
    done
    return 1
}

port_taken_by_config() {
    local port=$1 proto=$2 p
    for p in $(proto_list_enabled 2>/dev/null); do
        [[ $(proto_port "$p") == "$port" && $(proto_transport "$p") == "$proto" ]] && return 0
    done
    [[ $proto == tcp && ${SUB_PORT:-} == "$port" ]] && return 0
    return 1
}

# ---------- downloads ----------
fetch() { # URL [OUT]
    local url=$1 out=${2:-}
    if have curl; then
        if [[ -n $out ]]; then curl -fsSL --retry 2 --connect-timeout 10 -m 300 -o "$out" "$url"
        else curl -fsSL --retry 2 --connect-timeout 10 -m 60 "$url"; fi
    elif have wget; then
        if [[ -n $out ]]; then wget -q -T 30 -O "$out" "$url"
        else wget -q -T 30 -O - "$url"; fi
    else
        die "curl or wget is required"
    fi
}

sha256_of() { sha256sum "$1" 2>/dev/null | awk '{print $1}'; }

# latest_release OWNER/REPO -> tag (vX.Y.Z); API first, then redirect fallback
latest_release() {
    local repo=$1 tag=''
    tag=$(fetch "https://api.github.com/repos/${repo}/releases/latest" 2>/dev/null \
          | grep -m1 '"tag_name"' | sed -E 's/.*"tag_name": *"([^"]+)".*/\1/') || true
    if [[ -z $tag ]] && have curl; then
        tag=$(curl -fsSI -m 20 "https://github.com/${repo}/releases/latest" 2>/dev/null \
              | tr -d '\r' | awk -F/ 'tolower($0) ~ /^location:/ {print $NF}') || true
    fi
    [[ -n $tag ]] && printf '%s' "$tag"
}

# release_digest OWNER/REPO TAG ASSET -> sha256 hex (empty if unknown)
release_digest() {
    local repo=$1 tag=$2 asset=$3 d=''
    d=$(fetch "https://api.github.com/repos/${repo}/releases/tags/${tag}" 2>/dev/null \
        | tr -d '\n' | grep -o "\"name\": *\"${asset}\"[^}]*\"digest\": *\"sha256:[0-9a-f]\{64\}\"" \
        | grep -o '[0-9a-f]\{64\}' | head -n1) || true
    if [[ -z $d ]]; then
        d=$(fetch "https://github.com/${repo}/releases/expanded_assets/${tag}" 2>/dev/null \
            | grep -o "digest for ${asset}\" type=\"button\" value=\"sha256:[0-9a-f]\{64\}\"" \
            | grep -o '[0-9a-f]\{64\}' | head -n1) || true
    fi
    printf '%s' "$d"
}

# ---------- packages ----------
pkg_update_done=0
pkg_install() {
    local pkgs=("$@")
    [[ ${#pkgs[@]} -gt 0 ]] || return 0
    log INFO "pkg install: ${pkgs[*]}"
    case ${PKG_MGR:-} in
        apt)
            if [[ $pkg_update_done == 0 ]]; then
                DEBIAN_FRONTEND=noninteractive apt-get update -qq >/dev/null 2>&1 || true
                pkg_update_done=1
            fi
            DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${pkgs[@]}" >/dev/null 2>&1 ;;
        dnf) dnf install -y -q "${pkgs[@]}" >/dev/null 2>&1 ;;
        yum) yum install -y -q "${pkgs[@]}" >/dev/null 2>&1 ;;
        apk) apk add --no-cache -q "${pkgs[@]}" >/dev/null 2>&1 ;;
        pacman) pacman -Sy --noconfirm --needed "${pkgs[@]}" >/dev/null 2>&1 ;;
        zypper) zypper -n -q install "${pkgs[@]}" >/dev/null 2>&1 ;;
        *) return 1 ;;
    esac
}

# install packages one by one, ignoring the ones the distro does not ship
pkg_try() {
    local p
    for p in "$@"; do pkg_install "$p" || log WARN "package not available: $p"; done
}

# ---------- templates ----------
# render_template FILE KEY=VALUE ... ; replaces {{KEY}}; drops lines that end up empty
# when they only contained a placeholder marked {{?KEY}}
render_template() {
    local file=$1; shift
    local content kv k v
    content=$(<"$file")
    for kv in "$@"; do
        k=${kv%%=*}; v=${kv#*=}
        content=${content//"{{?${k}}}"/"$v"}
        content=${content//"{{${k}}}"/"$v"}
    done
    printf '%s\n' "$content" | awk 'NF || !blank {print} {blank = !NF}'
}

# ---------- backups ----------
backup_file() { # PATH -> copy into backup dir once (first original wins)
    local f=$1 dst
    [[ -e $f ]] || return 0
    mkdir -p "$TB_BACKUP_DIR"
    dst="$TB_BACKUP_DIR/$(printf '%s' "$f" | tr '/' '_').orig"
    [[ -e $dst ]] || cp -a "$f" "$dst"
    printf '%s' "$dst"
}

restore_file() { # PATH
    local f=$1 src
    src="$TB_BACKUP_DIR/$(printf '%s' "$f" | tr '/' '_').orig"
    if [[ -e $src ]]; then cp -a "$src" "$f" && rm -f "$src"; return 0; fi
    return 1
}

# ---------- crontab ----------
cron_add() { # LINE (tagged with "# tinybox")
    have crontab || { warn "crontab not found; schedule skipped"; return 1; }
    local line="$1 # tinybox"
    { crontab -l 2>/dev/null | grep -vF "$line" || true; printf '%s\n' "$line"; } | crontab -
}

cron_remove_all() {
    have crontab || return 0
    crontab -l 2>/dev/null | grep -c '# tinybox$' >/dev/null || return 0
    crontab -l 2>/dev/null | grep -v '# tinybox$' | crontab - || true
}

# pad TEXT WIDTH -> TEXT padded to WIDTH terminal columns (CJK counts as two columns)
pad() {
    local s=$1 w=$2 bytes n2 n3 cols
    bytes=$(LC_ALL=C; printf '%s' "$s" | wc -c)
    n2=$(printf '%s' "$s" | LC_ALL=C tr -dc '\300-\337' | wc -c)
    n3=$(printf '%s' "$s" | LC_ALL=C tr -dc '\340-\357' | wc -c)
    cols=$(( bytes - n2 - n3 ))
    printf '%s' "$s"
    (( cols < w )) && printf '%*s' $(( w - cols )) ''
    return 0
}
