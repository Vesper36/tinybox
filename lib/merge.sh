# shellcheck shell=bash
# TinyBox - aggregated subscription: pull the nodes of other TinyBox servers (or any server that
# publishes the same links.txt / clash.yaml / singbox.json set) into this server's owner subscription,
# so one URL serves every server. Remote copies are cached and refreshed hourly by the timer;
# a remote that is unreachable keeps its last good copy.

merge_file() { printf '%s/merge.list' "$TB_DIR"; }
merge_cache() { printf '%s/merge' "$TB_DIR"; }

# accept any of the remote's subscription URLs and return its base (…/<token>)
merge_base() {
    local u=${1%/}
    case $u in
        */sub|*/clash.yaml|*/singbox.json|*/links.txt) u=${u%/*} ;;
    esac
    printf '%s' "$u"
}

merge_entries() { if [[ -s $(merge_file) ]]; then grep -v '^[[:space:]]*$' "$(merge_file)" || true; fi; }

# A remote subscription is untrusted input: it is size-limited, and only share links, proxy entries of known
# types and plain YAML lines get through. Names are cleaned like local node names.
MERGE_MAX_BYTES=1048576
MERGE_MAX_NODES=200
MERGE_SB_TYPES='["vless","vmess","trojan","shadowsocks","hysteria","hysteria2","tuic","anytls","shadowtls","naive"]'

# merge_get URL OUT -> HTTP(S) only, no other schemes on redirect, size-capped
merge_get() {
    if have curl; then
        curl -fsSL --proto '=http,https' --proto-redir '=http,https' --max-redirs 3 --max-filesize "$MERGE_MAX_BYTES" \
            --connect-timeout 10 -m 30 -o "$2" "$1" 2>/dev/null || return 1
    else
        fetch "$1" "$2" 2>/dev/null || return 1
    fi
    (( $(wc -c <"$2") <= MERGE_MAX_BYTES ))
}

merge_name() { sanitize_name "$1"; }

# clash proxies block -> cleaned block on stdout; fails on anything that is not a plain proxy list
# (anchors, aliases, tags, block scalars, top-level keys)
merge_clean_clash() { # PREFIX < proxies-lines
    local prefix=$1 line n=0 name
    local re_item='^  - name: *"?([^"]*)"? *$' re_kv='^    ( *)[A-Za-z0-9_-]+: *(.*)$' re_li='^      +- +(.*)$'
    while IFS= read -r line; do
        line=${line%$'\r'}
        [[ -z ${line//[[:space:]]/} ]] && continue
        [[ $line != *[[:cntrl:]]* ]] || return 1
        if [[ $line =~ $re_item ]]; then
            n=$((n + 1)); (( n <= MERGE_MAX_NODES )) || return 1
            name=$(merge_name "${prefix:+$prefix-}${BASH_REMATCH[1]}")
            [[ -n $name ]] || return 1
            printf '  - name: %s\n' "$(yq_str "$name")"
        elif [[ $line =~ $re_kv || $line =~ $re_li ]]; then
            [[ ${BASH_REMATCH[2]:-${BASH_REMATCH[1]}} =~ ^[\&\*\!\|\>] ]] && return 1
            printf '%s\n' "$line"
        else
            return 1
        fi
    done
    (( n > 0 ))
}

# fetch one remote into DIR; returns 1 when nothing usable came back
merge_fetch() { # BASE PREFIX DIR
    local base=$1 prefix=$2 dir=$3 tmp links json clash l
    tmp=$(mktemp -d)
    if merge_get "$base/links.txt" "$tmp/links" && grep -q '://' "$tmp/links"; then :
    elif merge_get "$base/sub" "$tmp/sub" && base64 -d <"$tmp/sub" >"$tmp/links" 2>/dev/null && grep -q '://' "$tmp/links"; then :
    else rm -rf "$tmp"; return 1; fi
    # one share link per line, nothing else
    links=$(tr -d '\r' <"$tmp/links" | LC_ALL=C grep -E '^[a-z][a-z0-9+.-]{1,15}://[^[:space:][:cntrl:]]+$' | head -n "$MERGE_MAX_NODES") || true
    [[ -n $links ]] || { rm -rf "$tmp"; return 1; }
    if [[ -n $prefix ]]; then
        links=$(while IFS= read -r l; do
            if [[ $l == *'#'* ]]; then printf '%s#%s-%s\n' "${l%%#*}" "$(urlencode "$prefix")" "${l#*#}"; else printf '%s\n' "$l"; fi
        done <<<"$links")
    fi
    json='[]'
    if merge_get "$base/singbox.json" "$tmp/sb"; then
        json=$(jq -c --arg p "${prefix:+$prefix-}" --argjson types "$MERGE_SB_TYPES" --argjson max "$MERGE_MAX_NODES" '
            [.outbounds[]? | select(type == "object" and (.type | type) == "string" and (.tag | type) == "string")
             | select(.type as $t | $types | index($t))
             | del(.detour, .bind_interface, .inet4_bind_address, .inet6_bind_address, .routing_mark, .reuse_addr,
                   .netns, .domain_resolver, .domain_strategy, .tls.certificate_path, .tls.key_path)
             | .tag = ($p + .tag | gsub("[[:cntrl:]\"\u0027\\\\`#,:{}\\[\\]&|<>$;]"; "") | gsub(" "; "-") | .[0:48])
             | select(.tag != "")] | .[0:$max]' "$tmp/sb" 2>/dev/null) || json='[]'
    fi
    clash=''
    if merge_get "$base/clash.yaml" "$tmp/clash"; then
        clash=$(awk '/^proxies:/{on=1; next} on && /^[^[:space:]#-]/{exit} on' "$tmp/clash" | merge_clean_clash "$prefix") || {
            clash=''; log WARN "merge: $base clash.yaml rejected (unexpected content)"; }
    fi
    mkdir -p "$dir"
    printf '%s\n' "$links" >"$dir/links"
    printf '%s\n' "$json" >"$dir/singbox.json"
    printf '%s\n' "$clash" >"$dir/clash"
    rm -rf "$tmp"
}

# refresh every remote; returns 0 when any cache changed
merge_refresh() { # [quiet]
    local quiet=${1:-} i=0 url prefix dir before after changed=1
    mkdir -p "$(merge_cache)"
    while read -r url prefix; do
        [[ -n $url ]] || continue
        i=$((i + 1)); dir="$(merge_cache)/$i"
        before=$(cat "$dir"/* 2>/dev/null | sha256sum)
        if merge_fetch "$url" "${prefix#-}" "$dir.new"; then
            rm -rf "$dir"; mv "$dir.new" "$dir"
        else
            rm -rf "$dir.new"
            [[ -n $quiet ]] || warn "$(t merge_fetch_fail "$url")"
            log WARN "merge: $url unreachable, keeping cached copy"
        fi
        after=$(cat "$dir"/* 2>/dev/null | sha256sum)
        [[ $before != "$after" ]] && changed=0
    done < <(merge_entries)
    # drop caches of removed entries
    find "$(merge_cache)" -mindepth 1 -maxdepth 1 -type d -name '[0-9]*' 2>/dev/null | while read -r dir; do
        (( ${dir##*/} > i )) && rm -rf "$dir"
    done
    return $changed
}

merge_dirs() {
    local i=0 url prefix
    while read -r url prefix; do
        [[ -n $url ]] || continue
        i=$((i + 1))
        [[ -d $(merge_cache)/$i ]] && printf '%s\n' "$(merge_cache)/$i"
    done < <(merge_entries)
    return 0
}

merge_links() { local d; for d in $(merge_dirs); do cat "$d/links" 2>/dev/null; done; return 0; }
merge_clash_proxies() { local d; for d in $(merge_dirs); do grep -v '^$' "$d/clash" 2>/dev/null; done; return 0; }
merge_names() {
    merge_clash_proxies | sed -nE 's/^  - name: "?([^"]*)"?$/\1/p'
}
merge_sb_outbounds() {
    local d files=()
    for d in $(merge_dirs); do [[ -s $d/singbox.json ]] && files+=("$d/singbox.json"); done
    [[ ${#files[@]} -gt 0 ]] || { echo '[]'; return 0; }
    # drop tags that collide with local nodes or an earlier remote
    jq -cs --argjson local "$(local_tags_json)" \
        'add | reduce .[] as $o ({seen: $local, out: []};
            if (.seen | index($o.tag)) then . else .seen += [$o.tag] | .out += [$o] end) | .out' "${files[@]}"
}

local_tags_json() {
    local p
    for p in $(proto_list_served); do proto_name "$p"; echo; done | jq -Rsc 'split("\n") | map(select(length > 0))'
}

merge_add() { # URL [--prefix P]
    local url=${1:-} prefix='' base n tags dup
    local re_url="^https?://[][A-Za-z0-9._~%:@!\$&'()*+,;=/-]+\$"
    [[ $url =~ $re_url ]] || die "usage: tinybox merge add URL [--prefix NAME]"
    shift
    while [[ $# -gt 0 ]]; do
        case $1 in --prefix) prefix=$(sanitize_name "${2:-}"); shift ;; *) die "unknown option: $1" ;; esac
        shift
    done
    base=$(merge_base "$url")
    awk -v b="$base" '$1 == b {f = 1} END {exit !f}' "$(merge_file)" 2>/dev/null && die "$(t merge_exists)"
    [[ $base == http://* ]] && warn "$(t merge_http)"
    local tmp; tmp=$(mktemp -d)
    merge_fetch "$base" "$prefix" "$tmp/x" || { rm -rf "$tmp"; die "$(t merge_fetch_fail "$base")"; }
    n=$(wc -l <"$tmp/x/links")
    # names must stay unique across all nodes of the combined subscription
    tags=$(jq -c '[.[].tag]' "$tmp/x/singbox.json")
    dup=$(jq -r --argjson a "$tags" --argjson b "$(jq -c --argjson l "$(local_tags_json)" '$l + [.[].tag]' <<<"$(merge_sb_outbounds)")" \
        '$a - ($a - $b) | join(", ")' <<<'null')
    rm -rf "$tmp"
    [[ -z $dup ]] || die "$(t merge_dup "$dup")"
    touch "$(merge_file)"; chmod 600 "$(merge_file)"
    printf '%s %s\n' "$base" "${prefix:--}" >>"$(merge_file)"
    merge_refresh quiet || true
    sub_generate
    ok "$(t merge_added "$n" "$base")"
}

merge_remove() { # INDEX|URL
    local key=${1:-} i=0 url prefix out=''
    [[ -n $key ]] || die "usage: tinybox merge remove N|URL"
    while read -r url prefix; do
        [[ -n $url ]] || continue
        i=$((i + 1))
        [[ $key == "$i" || $(merge_base "$key") == "$url" ]] && continue
        out+="$url $prefix"$'\n'
    done < <(merge_entries)
    printf '%s' "$out" >"$(merge_file)"
    rm -rf "$(merge_cache)"
    merge_refresh quiet || true
    sub_generate
    ok "$(t merge_removed)"
}

merge_list() {
    local i=0 url prefix n
    title "$(t merge_title)"
    while read -r url prefix; do
        [[ -n $url ]] || continue
        i=$((i + 1))
        n=$(grep -c '://' "$(merge_cache)/$i/links" 2>/dev/null || echo 0)
        printf '  %d) %s  [%s: %s, %s: %s]\n' "$i" "$url" "$(t prefix)" "${prefix#-}" "$(t nodes_title)" "$n"
    done < <(merge_entries)
    [[ $i -gt 0 ]] || info "$(t merge_empty)"
    return 0
}

cmd_merge() {
    local sub=${1:-list}
    [[ $# -gt 0 ]] && shift
    case $sub in
        add) merge_add "$@" ;;
        remove|del|rm) merge_remove "${1:-}" ;;
        list|ls) merge_list ;;
        refresh) merge_refresh || true; sub_generate; merge_list ;;
        *) die "usage: tinybox merge add URL [--prefix NAME] | remove N | list | refresh" ;;
    esac
}

menu_merge() {
    local v
    merge_list
    printf '\n  1) %s\n  2) %s\n  3) %s\n  0) %s\n' "$(t mg_add)" "$(t mg_remove)" "$(t mg_refresh)" "$(t back)"
    case $(ask "$(t choose)" 0) in
        1) v=$(ask "$(t ask_merge_url)" "")
           [[ -n $v ]] && { ( merge_add "$v" --prefix "$(ask "$(t prefix)" "")" ) || true; } ;;
        2) v=$(ask "$(t choose)" ""); [[ -n $v ]] && { ( merge_remove "$v" ) || true; } ;;
        3) ( cmd_merge refresh ) || true ;;
    esac
    pause
}
