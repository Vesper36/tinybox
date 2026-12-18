# shellcheck shell=bash
# TinyBox - traffic accounting and Hysteria2 port hopping with nftables (no extra daemon).
#
# Accounting: every user leaves the server through its own "direct" outbound carrying a
# routing mark (ACCT_MARK_BASE + user id). A private nftables table copies that mark to the
# connection and counts bytes per user in both directions, plus bytes per node port.
# The 5-minute timer reads and zeroes the kernel counters and adds them to stats.json.
#
# All rules live in "table inet tinybox"; nothing else on the system is touched.

ACCT_MARK_BASE=$(( 0x7b5a0000 ))
ACCT_MARK_MASK=0xffff0000
NFT_TABLE="inet tinybox"
NFT_STATE=''

nft_conf() { printf '%s/nft.conf' "$TB_DIR"; }
stats_file() { printf '%s/stats.json' "$TB_DIR"; }

# nftables present and usable here (not every container allows it)
nft_usable() {
    if [[ -z $NFT_STATE ]]; then
        if have nft && nft list tables >/dev/null 2>&1; then NFT_STATE=ok; else NFT_STATE=unavailable; fi
    fi
    [[ $NFT_STATE == ok ]]
}

acct_enabled() { [[ ${TRAFFIC_ACCT:-on} != off ]] && nft_usable; }

nft_needed() { acct_enabled || { [[ -n ${HY2_HOP:-} ]] && proto_enabled hy2 && nft_usable; }; }

# command run before sing-box starts: restore the table after a reboot without resetting counters
nft_boot_cmd() {
    nft_needed || return 0
    printf '[ -f %s ] && { nft list table %s >/dev/null 2>&1 || nft -f %s; }' "$(nft_conf)" "$NFT_TABLE" "$(nft_conf)"
}

# ---------- sing-box side ----------
acct_outbounds_json() {
    jq -c --argjson base "$ACCT_MARK_BASE" \
        '[{type: "direct", tag: "u-1", routing_mark: ($base + 1)}]
         + [.users[] | {type: "direct", tag: "u-\(.id)", routing_mark: ($base + .id)}]' <<<"$(users_db)"
}

acct_rules_json() {
    local r
    r=$(jq -c '[{auth_user: ["default"], outbound: "u-1"}]
         + [.users[] | select(.enabled) | {auth_user: [.name], outbound: "u-\(.id)"}]' <<<"$(users_db)")
    # Shadowsocks-2022 has no per-user name; it belongs to the owner
    if proto_enabled ss; then r=$(jq -c '. + [{inbound: ["ss"], outbound: "u-1"}]' <<<"$r"); fi
    printf '%s' "$r"
}

# ---------- nftables ruleset ----------
nft_hop_exclusions() { # START END -> comma list of UDP ports in the range used by other programs
    local lo=$1 hi=$2
    local p
    {
        if have ss; then ss -Huln 2>/dev/null | awk '{n = split($4, a, ":"); print a[n]}'; fi
        # our own UDP ports, even before the service has opened them
        for p in $(proto_list_enabled); do
            if [[ " $(proto_transports "$p") " == *" udp "* ]]; then proto_port "$p"; echo; fi
        done
    } | sort -un | awk -v lo="$lo" -v hi="$hi" -v me="${HY2_PORT:-0}" '$1 >= lo && $1 <= hi && $1 != me' | paste -sd, -
}

nft_render() {
    local ids id p tr port lo hi excl
    printf 'table %s\ndelete table %s\n\ntable %s {\n' "$NFT_TABLE" "$NFT_TABLE" "$NFT_TABLE"
    if acct_enabled; then
        ids="1 $(jq -r '.users[].id' <<<"$(users_db)" | xargs)"
        for id in $ids; do printf '\tcounter u%s_up {\n\t}\n\tcounter u%s_down {\n\t}\n' "$id" "$id"; done
        for p in $(proto_list_enabled); do printf '\tcounter n_%s_in {\n\t}\n\tcounter n_%s_out {\n\t}\n' "$p" "$p"; done
        printf '\tchain acct_out {\n\t\ttype filter hook output priority mangle; policy accept;\n'
        printf '\t\tmeta mark & %s == 0x%x ct mark set meta mark\n' "$ACCT_MARK_MASK" "$ACCT_MARK_BASE"
        for id in $ids; do printf '\t\tct mark 0x%x counter name "u%s_up"\n' $(( ACCT_MARK_BASE + id )) "$id"; done
        for p in $(proto_list_enabled); do
            port=$(proto_port "$p")
            for tr in $(proto_transports "$p"); do printf '\t\t%s sport %s counter name "n_%s_out"\n' "$tr" "$port" "$p"; done
        done
        printf '\t}\n\tchain acct_in {\n\t\ttype filter hook input priority mangle; policy accept;\n'
        for id in $ids; do printf '\t\tct mark 0x%x counter name "u%s_down"\n' $(( ACCT_MARK_BASE + id )) "$id"; done
        for p in $(proto_list_enabled); do
            port=$(proto_port "$p")
            for tr in $(proto_transports "$p"); do printf '\t\t%s dport %s counter name "n_%s_in"\n' "$tr" "$port" "$p"; done
        done
        printf '\t}\n'
    fi
    if [[ -n ${HY2_HOP:-} ]] && proto_enabled hy2; then
        lo=${HY2_HOP%-*}; hi=${HY2_HOP#*-}
        excl=$(nft_hop_exclusions "$lo" "$hi")
        printf '\tchain hy2_hop {\n\t\ttype nat hook prerouting priority dstnat; policy accept;\n'
        if [[ -n $excl ]]; then
            printf '\t\tudp dport %s-%s udp dport != { %s } redirect to :%s\n' "$lo" "$hi" "${excl//,/, }" "$HY2_PORT"
        else
            printf '\t\tudp dport %s-%s redirect to :%s\n' "$lo" "$hi" "$HY2_PORT"
        fi
        printf '\t}\n'
    fi
    printf '}\n'
}

nft_table_exists() { nft list table inet tinybox >/dev/null 2>&1; }

# (re)load the table; counters are collected first so no traffic is lost
nft_apply() {
    local f; f=$(nft_conf)
    if ! nft_needed; then
        if nft_usable && nft_table_exists; then stats_collect; nft delete table inet tinybox 2>/dev/null || true; fi
        rm -f "$f"
        return 0
    fi
    stats_collect
    nft_render >"$f.new"
    if nft -c -f "$f.new" 2>"$TB_DIR/.nft.err" && nft -f "$f.new" 2>>"$TB_DIR/.nft.err"; then
        mv -f "$f.new" "$f"; chmod 600 "$f"
    else
        warn "$(t nft_failed "$(head -c 300 "$TB_DIR/.nft.err")")"
        rm -f "$f.new"
        return 1
    fi
}

nft_remove() {
    if have nft && nft_table_exists; then nft delete table inet tinybox 2>/dev/null || true; fi
    rm -f "$(nft_conf)"
}

# ---------- stats.json ----------
# {"users":{NAME:{"up":B,"down":B}}, "nodes":{PROTO:{"in":B,"out":B}}, "resets":{NAME:"YYYY-MM"}, "since":"YYYY-MM-DD"}
stats_db() {
    local f; f=$(stats_file)
    if [[ -s $f ]] && jq -e 'type == "object"' "$f" >/dev/null 2>&1; then cat "$f"
    else printf '{"users":{},"nodes":{},"resets":{},"since":"%s"}' "$(date +%F)"; fi
}

stats_save() {
    local f tmp; f=$(stats_file)
    tmp=$(mktemp "$f.XXXX")
    jq -c . <<<"$1" >"$tmp" || { rm -f "$tmp"; return 1; }
    chmod 600 "$tmp"; mv -f "$tmp" "$f"
}

# read and zero the kernel counters, add them to stats.json
stats_collect() {
    local raw map
    acct_enabled || return 0
    nft_table_exists || return 0
    raw=$(nft -j reset counters table inet tinybox 2>/dev/null) || return 0
    # map accounting ids to user names (ids of deleted users are dropped)
    map=$(jq -c '[{key: "1", value: "default"}] + [.users[] | {key: (.id | tostring), value: .name}] | from_entries' <<<"$(users_db)")
    stats_save "$(jq -c --argjson raw "$raw" --argjson map "$map" '
        reduce ($raw.nftables[] | .counter? // empty | select(.bytes > 0)) as $c (.;
            ([$c.name | capture("^u(?<id>[0-9]+)_(?<dir>up|down)$")] | .[0]) as $u
            | if $u != null then
                ($map[$u.id]) as $n
                | if $n != null then .users[$n][$u.dir] = ((.users[$n][$u.dir] // 0) + $c.bytes) else . end
              else
                ([$c.name | capture("^n_(?<p>[a-z0-9]+)_(?<dir>in|out)$")] | .[0]) as $nd
                | if $nd != null then .nodes[$nd.p][$nd.dir] = ((.nodes[$nd.p][$nd.dir] // 0) + $c.bytes) else . end
              end)' <<<"$(stats_db)")"
}

stats_forget_user() { stats_save "$(jq -c --arg n "$1" 'del(.users[$n])' <<<"$(stats_db)")"; }
stats_last_reset() { jq -r --arg n "$1" '.resets[$n] // ""' <<<"$(stats_db)"; }
stats_mark_reset() { stats_save "$(jq -c --arg n "$1" --arg m "$2" '.resets[$n] = $m' <<<"$(stats_db)")"; }
stats_user_total() { jq -r --arg n "$1" '((.users[$n].up // 0) + (.users[$n].down // 0))' <<<"$(stats_db)"; }

stats_reset_all() {
    stats_collect
    stats_save "$(jq -c --arg d "$(date +%F)" '.users = {} | .nodes = {} | .since = $d' <<<"$(stats_db)")"
}

cmd_traffic() {
    local sub=${1:-show} db p n in out up down
    case $sub in
        on) cfg_set TRAFFIC_ACCT on; nft_usable || warn "$(t acct_unavailable)"; config_build; nft_apply; sb_write_service; core_restart || true ;;
        off) stats_collect; cfg_set TRAFFIC_ACCT off; config_build; nft_apply; sb_write_service; core_restart || true ;;
        reset) confirm "$(t confirm_traffic_reset)" n || return 0; stats_reset_all; ok "$(t traffic_reset_done)" ;;
        show|'')
            stats_collect
            db=$(stats_db)
            title "$(t traffic_title) ($(t since) $(jq -r .since <<<"$db"))"
            if ! acct_enabled; then
                if [[ ${TRAFFIC_ACCT:-on} == off ]]; then warn "$(t acct_off)"; else warn "$(t acct_unavailable)"; fi
                return 0
            fi
            printf '  %s %s %s %s\n' "$(pad "$(t user_name)" 18)" "$(pad "$(t upload)" 14)" "$(pad "$(t download)" 14)" "$(t total)"
            for n in default $(users_names all); do
                read -r up down <<<"$(jq -r --arg n "$n" '"\(.users[$n].up // 0) \(.users[$n].down // 0)"' <<<"$db")"
                printf '  %s %s %s %s\n' "$(pad "$n" 18)" "$(pad "$(hbytes "$up")" 14)" "$(pad "$(hbytes "$down")" 14)" "$(hbytes $(( up + down )))"
            done
            echo
            printf '  %s %s %s %s\n' "$(pad "$(t node)" 18)" "$(pad "$(t inbound_bytes)" 14)" "$(pad "$(t outbound_bytes)" 14)" "$(t total)"
            for p in $(proto_list_enabled); do
                read -r in out <<<"$(jq -r --arg p "$p" '"\(.nodes[$p].in // 0) \(.nodes[$p].out // 0)"' <<<"$db")"
                printf '  %s %s %s %s\n' "$(pad "$(proto_name "$p")" 18)" "$(pad "$(hbytes "$in")" 14)" "$(pad "$(hbytes "$out")" 14)" "$(hbytes $(( in + out )))"
            done ;;
        *) die "usage: tinybox traffic [show|reset|on|off]" ;;
    esac
}

# ---------- Hysteria2 port hopping ----------
hop_set() { # START-END | off
    local r=${1:-} lo hi
    if [[ $r == off ]]; then
        cfg_unset HY2_HOP
        nft_apply; sb_write_service; sub_generate
        ok "$(t hop_off)"
        return 0
    fi
    proto_enabled hy2 || die "$(t proto_not_enabled hy2)"
    nft_usable || die "$(t hop_needs_nft)"
    [[ -n $r ]] || r=${HY2_HOP:-20000-20999}
    [[ $r =~ ^[0-9]+-[0-9]+$ ]] || die "$(t hop_bad_range)"
    lo=${r%-*}; hi=${r#*-}
    if ! is_port "$lo" || ! is_port "$hi" || (( lo >= hi || hi - lo > 20000 )); then die "$(t hop_bad_range)"; fi
    (( HY2_PORT < lo || HY2_PORT > hi )) || die "$(t hop_overlap "$HY2_PORT")"
    cfg_set HY2_HOP "$r"
    nft_apply || { cfg_unset HY2_HOP; die "$(t hop_failed)"; }
    sb_write_service
    sub_generate
    ok "$(t hop_on "$r" "$HY2_PORT")"
    local ex; ex=$(nft_hop_exclusions "$lo" "$hi")
    [[ -n $ex ]] && warn "$(t hop_excluded "$ex")"
    info "$(t hop_client_note)"
}
