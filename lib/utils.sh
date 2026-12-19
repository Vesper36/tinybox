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
    # the log can hold remote subscription URLs: owner-only, created that way
    [[ -e $TB_LOG ]] || { ( umask 077; : >>"$TB_LOG" ) 2>/dev/null || true; }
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

# jq with --arg / --argjson values handed over in the environment instead of argv: the command line of
# every process is world-readable (ps), the environment of a root process is not. The values are bound
# to the same names in front of the filter, so call sites keep the usual jq syntax.
jq() {
    case " $* " in *" --arg "*|*" --argjson "*) ;; *) command jq "$@"; return ;; esac
    local opts=() files=() pre='' prog='' file='' have_prog=0
    local -a envs=()
    while (( $# )); do
        case $1 in
            --arg) envs+=("TBJ_$2" "$3"); pre+="env.TBJ_$2 as \$$2 | "; shift 3 ;;
            --argjson) envs+=("TBJ_$2" "$3"); pre+="(env.TBJ_$2 | fromjson) as \$$2 | "; shift 3 ;;
            -f|--from-file) file=$2; shift 2 ;;
            -*) opts+=("$1"); shift ;;
            *) if [[ -z $file && $have_prog == 0 ]]; then prog=$1; have_prog=1; else files+=("$1"); fi; shift ;;
        esac
    done
    [[ -n $file ]] && prog=$(<"$file")
    (
        while (( ${#envs[@]} )); do export "${envs[0]}=${envs[1]}"; envs=("${envs[@]:2}"); done
        command jq ${opts[@]+"${opts[@]}"} "$pre(
$prog
)" ${files[@]+"${files[@]}"}
    )
}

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

# cfg_valid KEY VALUE -> 0 when VALUE is acceptable for KEY. Every value that reaches a link, a
# YAML / JSON file, the Caddyfile, a service file or a command line passes through here.
RE_HOST='^[A-Za-z0-9]([A-Za-z0-9_-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9_-]*[A-Za-z0-9])?)*$'
RE_IP6='^\[?[0-9A-Fa-f:.]*:[0-9A-Fa-f:.]*\]?$'
RE_PATH='^/[A-Za-z0-9._~-]+(/[A-Za-z0-9._~-]+)*$'
is_host() { [[ $1 =~ $RE_HOST || $1 =~ $RE_IP6 ]] && (( ${#1} <= 253 )); }
is_cidr4() { [[ $1 =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}(/([0-9]|[12][0-9]|3[0-2]))?$ ]]; }
cfg_valid() {
    local k=$1 v=$2 x
    # control characters (newlines in particular) would break the KEY='value' store and every output format
    [[ $v != *[[:cntrl:]]* ]] || return 1
    [[ -z $v ]] && return 0
    case $k in
        DOMAIN|ARGO_DOMAIN|ARGO_HOST|REALITY_SNI|SELF_SNI|SELF_SNI_DONE) [[ $v =~ $RE_HOST ]] ;;
        PUBLIC_HOST|WS_CDN_ADDR|VMESS_CDN_ADDR|ARGO_CDN_ADDR|VMESS_HOST) is_host "$v" ;;
        PUBLIC_V4) [[ $v =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] ;;
        PUBLIC_V6) [[ $v =~ ^[0-9A-Fa-f:]+$ ]] ;;
        WS_PATH|VMESS_PATH|ARGO_PATH) [[ $v =~ $RE_PATH ]] ;;
        SS_METHOD) [[ $v =~ ^2022-blake3-(aes-128-gcm|aes-256-gcm|chacha20-poly1305)$ ]] ;;
        *_PORT) is_port "$v" ;;
        NAT_RANGE|HY2_HOP) [[ $v =~ ^[0-9]{1,5}-[0-9]{1,5}$ ]] ;;
        SUB_ALLOW) for x in ${v//,/ }; do is_cidr4 "$x" || return 1; done ;;
        SUB_TOKEN) [[ $v =~ ^[0-9a-f]{32}$ ]] ;;
        UUID) [[ $v =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] ;;
        ACME_EMAIL) [[ $v =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] ;;
        CF_TOKEN|CF_ACCOUNT_ID) [[ $v =~ ^[A-Za-z0-9_-]+$ ]] ;;
        ARGO_TOKEN) [[ $v =~ ^[A-Za-z0-9+/=_-]+$ ]] ;;
        TG_TOKEN) [[ $v =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]] ;;
        TG_CHAT) [[ $v =~ ^(-?[0-9]+|@[A-Za-z0-9_]{4,64})$ ]] ;;
        SERVER_DNS|UNLOCK_DNS) [[ $v =~ ^(local|system|((https|tls|udp|tcp)://)?[][A-Za-z0-9.:_-]+(/[A-Za-z0-9._~/-]*)?)$ ]] ;;
        WARP_SERVICES|UNLOCK_SERVICES|TG_EVENTS) [[ $v =~ ^[a-z0-9_,+-]+$ ]] ;;
        WARP_DOMAINS) [[ $v =~ ^[A-Za-z0-9.,_-]+$ ]] ;;
        DOMAIN_CERT|DOMAIN_KEY) [[ $v =~ ^/[A-Za-z0-9._/@+-]+$ && $v != *..* ]] ;;
        *) return 0 ;;
    esac
}

cfg_set() {
    local key=$1 val=${2-} tmp esc
    [[ $key =~ ^[A-Z][A-Z0-9_]*$ ]] || die "bad config key: $key"
    cfg_valid "$key" "$val" || die "$(t bad_value "$key" "$(printf '%s' "$val" | tr -d '[:cntrl:]' | cut -c1-80)")"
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

# cfg_try KEY VALUE: like cfg_set, but a bad value only warns (interactive menus keep running)
cfg_try() {
    if cfg_valid "$1" "${2-}"; then cfg_set "$1" "${2-}"; else warn "$(t bad_value "$1" "$(printf '%s' "${2-}" | tr -d '[:cntrl:]' | cut -c1-80)")"; return 1; fi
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

# ---------- lock ----------
# commands that change the system run one at a time (the 5-minute timer skips a run instead of waiting);
# child processes started under the lock (update, certificate hooks) inherit it
tb_lock() { # [nowait]
    [[ ${TB_LOCK_HELD:-0} == 1 ]] && return 0
    have flock || return 0
    mkdir -p "$TB_DIR" 2>/dev/null || return 0
    exec 8>>"$TB_DIR/.lock" || return 0
    if ! flock -n 8; then
        [[ ${1:-} == nowait ]] && return 1
        info "$(t lock_wait)"
        flock -w 300 8 || die "$(t lock_busy)"
    fi
    TB_LOCK_HELD=1
    export TB_LOCK_HELD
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

# Node names: keep letters/digits/CJK, drop control characters and characters that break URIs or YAML.
# The 48-character limit counts characters, not bytes, whatever the locale (jq slices code points),
# so a name never changes between an interactive shell and the timer.
sanitize_name() {
    local s=$1 LC_ALL=C
    s=${s//[[:cntrl:]]/}
    s=${s//[\"\'\\\`#,:\{\}\[\]\&\|\<\>\$\;]/}
    s=${s// /-}
    if (( ${#s} > 48 )); then s=$(printf '%s' "$s" | jq -Rrj '.[0:48]' 2>/dev/null || printf '%s' "${s:0:48}"); fi
    printf '%s' "$s"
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
    local url=$1 out=${2:-} tls=()
    # an HTTPS download never follows a redirect to plain HTTP or another scheme
    [[ $url == https://* ]] && tls=(--proto '=https' --proto-redir '=https')
    if have curl; then
        if [[ -n $out ]]; then curl -fsSL ${tls[@]+"${tls[@]}"} --retry 2 --connect-timeout 10 -m 300 -o "$out" "$url"
        else curl -fsSL ${tls[@]+"${tls[@]}"} --retry 2 --connect-timeout 10 -m 60 "$url"; fi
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

# verify_asset FILE OWNER/REPO TAG ASSET: the SHA256 GitHub publishes for a release asset must match.
# Without a published digest the download is refused unless TB_ALLOW_UNVERIFIED=1.
verify_asset() {
    local file=$1 digest
    digest=$(release_digest "$2" "$3" "$4")
    if [[ -z $digest ]]; then
        if [[ ${TB_ALLOW_UNVERIFIED:-0} == 1 ]]; then warn "$(t checksum_skip)"; return 0; fi
        rm -f "$file"; die "$(t checksum_missing "$4")"
    fi
    if [[ $(sha256_of "$file") != "$digest" ]]; then rm -f "$file"; die "$(t checksum_bad) ($4)"; fi
    ok "$(t checksum_ok) $4 sha256:${digest:0:16}..."
}

# verify_sha256 FILE HEX NAME: for downloads pinned in this repository
verify_sha256() {
    if [[ $(sha256_of "$1") != "$2" ]]; then rm -f "$1"; die "$(t checksum_bad) ($3)"; fi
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
