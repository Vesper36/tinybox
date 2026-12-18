# shellcheck shell=bash
# TinyBox - multiple users: per-user credentials and subscription, traffic quota, expiry date.
#
# users.json  {"users":[{name,id,uuid,pass,token,quota,expire,reset_day,enabled,reason,created}]}
#   quota      bytes, 0 = unlimited          expire     YYYY-MM-DD (last valid day), "" = never
#   reset_day  1-28, usage is zeroed on that day of each month, 0 = never
#   reason     why the user was disabled: manual | quota | expire
# The owner ("default") is implicit: it keeps the credentials and subscription created at install.

USER_RESERVED="default tinybox owner"

users_file() { printf '%s/users.json' "$TB_DIR"; }

users_db() {
    local f; f=$(users_file)
    if [[ -s $f ]] && jq -e '.users | type == "array"' "$f" >/dev/null 2>&1; then cat "$f"; else echo '{"users":[]}'; fi
}

users_save() { # JSON
    local f tmp; f=$(users_file)
    tmp=$(mktemp "$f.XXXX")
    jq . <<<"$1" >"$tmp" || { rm -f "$tmp"; die "users.json: invalid data"; }
    chmod 600 "$tmp"; mv -f "$tmp" "$f"
}

user_get() { # NAME -> JSON object
    local u
    u=$(jq -c --arg n "$1" '.users[] | select(.name == $n)' <<<"$(users_db)")
    [[ -n $u ]] || return 1
    printf '%s' "$u"
}

user_exists() { user_get "$1" >/dev/null; }

users_names() { # [enabled|served|all]
    case ${1:-all} in
        enabled) jq -r '.users[] | select(.enabled) | .name' <<<"$(users_db)" ;;
        # subscriptions stay reachable after an automatic block so clients can show usage and expiry
        served) jq -r '.users[] | select(.enabled or .reason == "quota" or .reason == "expire") | .name' <<<"$(users_db)" ;;
        *) jq -r '.users[].name' <<<"$(users_db)" ;;
    esac
}

users_count() { jq '.users | length' <<<"$(users_db)"; }

user_valid_name() {
    [[ $1 =~ ^[A-Za-z0-9_-]{1,32}$ ]] || return 1
    [[ " $USER_RESERVED " != *" ${1,,} "* ]]
}

# name of the user that owns accounting id N (1 = owner)
user_name_by_id() {
    [[ $1 == 1 ]] && { echo default; return; }
    jq -r --argjson i "$1" '.users[] | select(.id == $i) | .name' <<<"$(users_db)"
}

# ---------- parsing ----------
valid_reset_day() { [[ $1 =~ ^[0-9]+$ ]] && (( 10#$1 <= 28 )); }

gb_to_bytes() { # "100" | "1.5" | "0" -> bytes
    [[ $1 =~ ^[0-9]+(\.[0-9]+)?$ ]] || die "$(t bad_quota "$1")"
    awk -v g="$1" 'BEGIN{printf "%.0f", g * 1073741824}'
}

# "2027-01-31" | "30d" | "never" -> YYYY-MM-DD or empty
parse_expire() {
    local v=$1 now
    case $v in
        ''|never|none|0) printf '' ;;
        *d)
            [[ ${v%d} =~ ^[0-9]+$ ]] || die "$(t bad_expire "$v")"
            now=$(date +%s)
            date -d "@$(( now + ${v%d} * 86400 ))" +%F ;;
        *)
            [[ $v =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || die "$(t bad_expire "$v")"
            printf '%s' "$v" ;;
    esac
}

hbytes() { # BYTES -> human readable
    awk -v b="${1:-0}" 'BEGIN{
        split("B KB MB GB TB", u, " "); i = 1
        while (b >= 1024 && i < 5) { b /= 1024; i++ }
        if (i == 1) printf "%d %s", b, u[i]; else printf "%.2f %s", b, u[i] }'
}

# ---------- usage (stats.json, written by the traffic collector) ----------
user_used() { # NAME -> bytes up+down
    jq -r --arg n "$1" '((.users[$n].up // 0) + (.users[$n].down // 0))' <<<"$(stats_db)"
}

# ---------- commands ----------
user_add() { # NAME [--quota GB] [--expire DATE|Nd] [--reset-day N]
    local name=${1:-} quota=0 expire='' reset=0 db id
    [[ -n $name ]] || die "usage: tinybox user add NAME [--quota GB] [--expire YYYY-MM-DD|30d] [--reset-day 1-28]"
    shift
    user_valid_name "$name" || die "$(t bad_user_name "$name")"
    user_exists "$name" && die "$(t user_exists "$name")"
    while [[ $# -gt 0 ]]; do
        case $1 in
            --quota) quota=$(gb_to_bytes "${2:-}"); shift ;;
            --expire) expire=$(parse_expire "${2:-}"); shift ;;
            --reset-day) reset=${2:-0}; shift ;;
            --yes|-y) ;;
            *) die "unknown option: $1" ;;
        esac
        shift
    done
    valid_reset_day "$reset" || die "$(t bad_reset_day)"
    db=$(users_db)
    id=$(jq '[.users[].id] + [1] | max + 1' <<<"$db")
    db=$(jq --arg n "$name" --argjson id "$id" --arg uuid "$(gen_uuid)" --arg pass "$(rand_pass 18)" \
        --arg token "$(rand_hex 16)" --argjson quota "$quota" --arg exp "$expire" --argjson reset "$reset" \
        --arg created "$(date +%F)" \
        '.users += [{name: $n, id: $id, uuid: $uuid, pass: $pass, token: $token, quota: $quota, expire: $exp,
                     reset_day: $reset, enabled: true, reason: "", created: $created}]' <<<"$db")
    users_save "$db"
    users_apply
    ok "$(t user_added "$name")"
    user_show "$name"
}

user_del() { # NAME
    local name=${1:-}
    user_exists "$name" || die "$(t user_not_found "$name")"
    confirm "$(t confirm_user_del "$name")" n || return 0
    stats_collect
    users_save "$(jq --arg n "$name" 'del(.users[] | select(.name == $n))' <<<"$(users_db)")"
    stats_forget_user "$name"
    users_apply
    ok "$(t user_deleted "$name")"
}

user_set() { # NAME [--quota GB] [--expire DATE|never] [--reset-day N]
    local name=${1:-} db changed=0
    user_exists "$name" || die "$(t user_not_found "$name")"
    shift
    db=$(users_db)
    while [[ $# -gt 0 ]]; do
        case $1 in
            --quota) db=$(jq --arg n "$name" --argjson q "$(gb_to_bytes "${2:-}")" \
                         '(.users[] | select(.name == $n) | .quota) = $q' <<<"$db"); shift ;;
            --expire) db=$(jq --arg n "$name" --arg e "$(parse_expire "${2:-}")" \
                          '(.users[] | select(.name == $n) | .expire) = $e' <<<"$db"); shift ;;
            --reset-day)
                valid_reset_day "${2:-}" || die "$(t bad_reset_day)"
                db=$(jq --arg n "$name" --argjson r "$2" '(.users[] | select(.name == $n) | .reset_day) = $r' <<<"$db"); shift ;;
            *) die "unknown option: $1" ;;
        esac
        changed=1; shift
    done
    [[ $changed == 1 ]] || die "usage: tinybox user set NAME [--quota GB] [--expire YYYY-MM-DD|30d|never] [--reset-day N]"
    users_save "$db"
    # a raised quota or a later expiry re-enables a user that was disabled automatically
    users_enforce || true
    users_apply
    ok "$(t user_updated "$name")"
}

user_toggle() { # NAME 1|0
    local name=${1:-} on=$2 reason
    user_exists "$name" || die "$(t user_not_found "$name")"
    if [[ $on == 1 ]]; then reason=''; else reason=manual; fi
    users_save "$(jq --arg n "$name" --argjson on "$([[ $on == 1 ]] && echo true || echo false)" --arg r "$reason" \
        '(.users[] | select(.name == $n)) |= (.enabled = $on | .reason = $r)' <<<"$(users_db)")"
    users_apply
    if [[ $on == 1 ]]; then ok "$(t user_enabled "$name")"; else ok "$(t user_disabled "$name")"; fi
}

user_reset_usage() { # NAME
    local name=${1:-}
    user_exists "$name" || die "$(t user_not_found "$name")"
    stats_collect
    stats_forget_user "$name"
    # zeroing usage lifts a quota block
    users_save "$(jq --arg n "$name" \
        '(.users[] | select(.name == $n and .reason == "quota")) |= (.enabled = true | .reason = "")' <<<"$(users_db)")"
    users_apply
    ok "$(t user_usage_reset "$name")"
}

user_rotate() { # NAME
    local name=${1:-}
    user_exists "$name" || die "$(t user_not_found "$name")"
    confirm "$(t confirm_user_rotate "$name")" n || return 0
    users_save "$(jq --arg n "$name" --arg uuid "$(gen_uuid)" --arg pass "$(rand_pass 18)" --arg token "$(rand_hex 16)" \
        '(.users[] | select(.name == $n)) |= (.uuid = $uuid | .pass = $pass | .token = $token)' <<<"$(users_db)")"
    users_apply
    ok "$(t user_rotated "$name")"
    user_show "$name"
}

# rebuild everything that depends on the user list
users_apply() {
    config_build
    nft_apply
    sub_generate
    core_restart || true
}

user_status_str() { # JSON [WIDTH] -> coloured state, padded to WIDTH columns
    local en reason txt c
    en=$(jq -r .enabled <<<"$1"); reason=$(jq -r '.reason // ""' <<<"$1")
    if [[ $en == true ]]; then txt=$(t user_active); c=$C_GREEN
    else txt=$(t "user_off_${reason:-manual}"); c=$C_RED; fi
    [[ -n ${2:-} ]] && txt=$(pad "$txt" "$2")
    printf '%s%s%s' "$c" "$txt" "$C_RESET"
}

users_list() {
    local n u quota used exp
    title "$(t users_title)"
    printf '  %s %s %s %s %s\n' "$(pad "$(t user_name)" 16)" "$(pad "$(t user_state)" 12)" \
        "$(pad "$(t user_used)" 24)" "$(pad "$(t user_expire)" 12)" "$(t user_reset_day)"
    used=$(stats_user_total default)
    printf '  %s %s %s %s %s\n' "$(pad default 16)" "$(pad "$(t user_owner)" 12)" "$(pad "$(hbytes "$used")" 24)" "$(pad - 12)" "-"
    while IFS= read -r n; do
        [[ -n $n ]] || continue
        u=$(user_get "$n"); quota=$(jq -r .quota <<<"$u"); exp=$(jq -r '.expire // ""' <<<"$u")
        used=$(user_used "$n")
        if (( quota > 0 )); then used="$(hbytes "$used") / $(hbytes "$quota")"; else used="$(hbytes "$used") / -"; fi
        printf '  %s %s %s %s %s\n' "$(pad "$n" 16)" "$(user_status_str "$u" 12)" "$(pad "$used" 24)" \
            "$(pad "${exp:--}" 12)" "$(jq -r 'if .reset_day > 0 then .reset_day else "-" end' <<<"$u")"
    done < <(users_names all)
    [[ ${NFT_STATE:-} == unavailable ]] && warn "$(t acct_unavailable)"
    return 0
}

user_show() { # NAME [--qr]
    local name=${1:-} qr=${2:-} u base q p
    u=$(user_get "$name") || die "$(t user_not_found "$name")"
    (
        user_env "$name"
        title "$(t user_title "$name")"
        printf '  %s %s\n' "$(pad "$(t user_state)" 12)" "$(user_status_str "$u")"
        q=$(jq -r .quota <<<"$u")
        if (( q > 0 )); then q=$(hbytes "$q"); else q=-; fi
        printf '  %s %s\n' "$(pad "$(t user_quota)" 12)" "$q"
        printf '  %s %s\n' "$(pad "$(t user_expire)" 12)" "$(jq -r '.expire | if . == "" then "-" else . end' <<<"$u")"
        echo
        for p in $(proto_list_enabled); do
            printf '%s%s%s  %s%s%s\n' "$C_BOLD" "$(proto_name "$p")" "$C_RESET" "$C_DIM" "$(proto_label "$p")" "$C_RESET"
            node_link "$p"
            [[ $qr == --qr ]] && show_qr "$(node_link "$p")"
        done
        base=$(sub_base_url)
        echo
        printf '  %s %s\n' "$(pad "$(t sub_auto)" 22)" "$base/"
        printf '  %s %s\n' "$(pad "$(t sub_universal)" 22)" "$base/sub"
        printf '  %-22s %s\n' "Clash Meta / mihomo" "$base/clash.yaml"
        printf '  %-22s %s\n' "sing-box" "$base/singbox.json"
        [[ $qr == --qr ]] && show_qr "$base/"
        proto_enabled ss && info "$(t user_no_ss)"
        return 0
    )
}

# disable users over quota or past expiry, re-enable those whose block no longer applies,
# and apply monthly resets. Returns 0 when the user list changed.
users_enforce() {
    local db today day month n u changed=1 used quota exp reason en rd last
    db=$(users_db)
    [[ $(jq '.users | length' <<<"$db") -gt 0 ]] || return 1
    today=$(date +%F); day=$((10#$(date +%d))); month=$(date +%Y-%m)
    while IFS= read -r n; do
        [[ -n $n ]] || continue
        u=$(jq -c --arg n "$n" '.users[] | select(.name == $n)' <<<"$db")
        quota=$(jq -r .quota <<<"$u"); exp=$(jq -r '.expire // ""' <<<"$u")
        reason=$(jq -r '.reason // ""' <<<"$u"); en=$(jq -r .enabled <<<"$u"); rd=$(jq -r '.reset_day // 0' <<<"$u")
        # monthly reset
        if (( rd > 0 && day >= rd )); then
            last=$(stats_last_reset "$n")
            if [[ $last != "$month" ]]; then
                stats_forget_user "$n"; stats_mark_reset "$n" "$month"
                log INFO "monthly usage reset for $n"
                if [[ $en == false && $reason == quota ]]; then
                    db=$(jq --arg n "$n" '(.users[] | select(.name == $n)) |= (.enabled = true | .reason = "")' <<<"$db")
                    en=true; reason=''; changed=0
                    notify_event quota "$(t n_user_reenabled "$n")"
                fi
            fi
        fi
        used=$(user_used "$n")
        if [[ $en == true ]]; then
            if [[ -n $exp && $today > $exp ]]; then
                db=$(jq --arg n "$n" '(.users[] | select(.name == $n)) |= (.enabled = false | .reason = "expire")' <<<"$db")
                changed=0; log INFO "user $n expired"
                notify_event expire "$(t n_user_expired "$n" "$exp")"
            elif (( quota > 0 && used >= quota )); then
                db=$(jq --arg n "$n" '(.users[] | select(.name == $n)) |= (.enabled = false | .reason = "quota")' <<<"$db")
                changed=0; log INFO "user $n over quota"
                notify_event quota "$(t n_user_quota "$n" "$(hbytes "$used")" "$(hbytes "$quota")")"
            fi
        elif [[ $reason == expire || $reason == quota ]]; then
            # lift automatic blocks that no longer apply (quota raised, expiry extended, usage reset)
            if ! [[ -n $exp && $today > $exp ]] && ! (( quota > 0 && used >= quota )); then
                db=$(jq --arg n "$n" '(.users[] | select(.name == $n)) |= (.enabled = true | .reason = "")' <<<"$db")
                changed=0
            fi
        fi
    done < <(jq -r '.users[].name' <<<"$db")
    [[ $changed == 0 ]] && users_save "$db"
    return $changed
}

# Subscription-Userinfo values (upload/download/total/expire) for clients that display usage
sub_userinfo_write() {
    local dir=$TB_SUB_DIR/info n u tok up down quota exp ts line
    mkdir -p "$dir"
    find "$dir" -mindepth 1 -maxdepth 1 -type f -delete 2>/dev/null || true
    while IFS= read -r n; do
        [[ -n $n ]] || continue
        u=$(user_get "$n"); tok=$(jq -r .token <<<"$u")
        quota=$(jq -r .quota <<<"$u"); exp=$(jq -r '.expire // ""' <<<"$u")
        [[ $quota != 0 || -n $exp ]] || continue
        read -r up down <<<"$(jq -r --arg n "$n" '"\(.users[$n].up // 0) \(.users[$n].down // 0)"' <<<"$(stats_db)")"
        line="upload=$up; download=$down; total=$quota"
        if [[ -n $exp ]]; then
            ts=$(date -d "$exp 23:59:59" +%s 2>/dev/null || true)
            [[ -n $ts ]] && line+="; expire=$ts"
        fi
        printf '%s' "$line" >"$dir/$tok"
    done < <(users_names served)
    chmod 755 "$dir"
    chmod 644 "$dir"/* 2>/dev/null || true
}

cmd_user() {
    local sub=${1:-list}
    [[ $# -gt 0 ]] && shift
    case $sub in
        list|ls) users_list ;;
        add) user_add "$@" ;;
        del|delete|remove|rm) user_del "${1:-}" ;;
        show|info) user_show "${1:-}" "${2:-}" ;;
        set) user_set "$@" ;;
        enable) user_toggle "${1:-}" 1 ;;
        disable) user_toggle "${1:-}" 0 ;;
        reset) user_reset_usage "${1:-}" ;;
        rotate) user_rotate "${1:-}" ;;
        *) die "usage: tinybox user list|add|del|show|set|enable|disable|reset|rotate" ;;
    esac
}

menu_users() {
    local n q e
    while true; do
        users_list
        printf '\n  1) %s\n  2) %s\n  3) %s\n  4) %s\n  5) %s\n  6) %s\n  7) %s\n  8) %s\n  0) %s\n' \
            "$(t um_add)" "$(t um_show)" "$(t um_set)" "$(t um_disable)" "$(t um_enable)" "$(t um_reset)" \
            "$(t um_rotate)" "$(t um_del)" "$(t back)"
        case $(ask "$(t choose)" 0) in
            1) n=$(ask "$(t ask_user_name)" "")
               [[ -n $n ]] || continue
               q=$(ask "$(t ask_user_quota)" 0)
               e=$(ask "$(t ask_user_expire)" never)
               ( user_add "$n" --quota "$q" --expire "$e" ) || true; pause ;;
            2) n=$(ask "$(t ask_user_name)" ""); [[ -n $n ]] && { ( user_show "$n" "$(confirm "$(t ask_qr)" n && echo --qr)" ) || true; pause; } ;;
            3) n=$(ask "$(t ask_user_name)" ""); [[ -n $n ]] || continue
               q=$(ask "$(t ask_user_quota)" "$(user_get "$n" 2>/dev/null | jq -r '.quota / 1073741824' 2>/dev/null || echo 0)")
               e=$(ask "$(t ask_user_expire)" "$(user_get "$n" 2>/dev/null | jq -r '.expire | if . == "" then "never" else . end' 2>/dev/null || echo never)")
               ( user_set "$n" --quota "$q" --expire "$e" ) || true; pause ;;
            4) n=$(ask "$(t ask_user_name)" ""); [[ -n $n ]] && { ( user_toggle "$n" 0 ) || true; pause; } ;;
            5) n=$(ask "$(t ask_user_name)" ""); [[ -n $n ]] && { ( user_toggle "$n" 1 ) || true; pause; } ;;
            6) n=$(ask "$(t ask_user_name)" ""); [[ -n $n ]] && { ( user_reset_usage "$n" ) || true; pause; } ;;
            7) n=$(ask "$(t ask_user_name)" ""); [[ -n $n ]] && { ( user_rotate "$n" ) || true; pause; } ;;
            8) n=$(ask "$(t ask_user_name)" ""); [[ -n $n ]] && { ( user_del "$n" ) || true; pause; } ;;
            *) return 0 ;;
        esac
    done
}
