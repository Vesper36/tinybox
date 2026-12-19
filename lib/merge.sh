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

# fetch one remote into DIR; returns 1 when nothing usable came back
merge_fetch() { # BASE PREFIX DIR
    local base=$1 prefix=$2 dir=$3 tmp links json clash
    tmp=$(mktemp -d)
    if fetch "$base/links.txt" "$tmp/links" 2>/dev/null && grep -q '://' "$tmp/links"; then :
    elif fetch "$base/sub" "$tmp/sub" 2>/dev/null && base64 -d <"$tmp/sub" >"$tmp/links" 2>/dev/null && grep -q '://' "$tmp/links"; then :
    else rm -rf "$tmp"; return 1; fi
    links=$(grep '://' "$tmp/links")
    if [[ -n $prefix ]]; then
        links=$(while IFS= read -r l; do
            if [[ $l == *'#'* ]]; then printf '%s#%s-%s\n' "${l%%#*}" "$(urlencode "$prefix")" "${l#*#}"; else printf '%s\n' "$l"; fi
        done <<<"$links")
    fi
    json='[]'
    if fetch "$base/singbox.json" "$tmp/sb" 2>/dev/null; then
        json=$(jq -c --arg p "${prefix:+$prefix-}" '[.outbounds[]? | select(.type as $t
            | ["selector", "urltest", "direct", "block", "dns"] | index($t) | not) | .tag = $p + .tag]' "$tmp/sb" 2>/dev/null) || json='[]'
    fi
    clash=''
    if fetch "$base/clash.yaml" "$tmp/clash" 2>/dev/null; then
        clash=$(awk '/^proxies:/{on=1; next} on && /^[^[:space:]#-]/{exit} on' "$tmp/clash" | sed '/^[[:space:]]*$/d')
        if [[ -n $prefix ]]; then
            clash=$(sed -E "s/^(  - name: )\"?([^\"]*)\"?\$/\\1\"${prefix//\//\\/}-\\2\"/" <<<"$clash")
        fi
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
    [[ $url =~ ^https?:// ]] || die "usage: tinybox merge add URL [--prefix NAME]"
    shift
    while [[ $# -gt 0 ]]; do
        case $1 in --prefix) prefix=$(sanitize_name "${2:-}"); shift ;; *) die "unknown option: $1" ;; esac
        shift
    done
    base=$(merge_base "$url")
    grep -q "^${base} " "$(merge_file)" 2>/dev/null && die "$(t merge_exists)"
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
