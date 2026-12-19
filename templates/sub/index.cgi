#!/bin/sh
# Managed by TinyBox - picks the subscription format from the client's User-Agent.
# URL: http(s)://HOST:PORT/<token>/[<protocol>/]   optional ?format=clash|singbox|base64|links
ROOT='{{ROOT}}'
INFO='{{INFO}}'

nf() { printf 'HTTP/1.1 404 Not Found\r\nContent-Type: text/plain\r\nContent-Length: 0\r\n\r\n'; exit 0; }

path=${REQUEST_URI#/}
path=${path%%\?*}
tok=${path%%/*}
rest=${path#"$tok"}; rest=${rest#/}; rest=${rest%/}
case $tok in ''|*[!0-9a-f]*) nf ;; esac
case $rest in *[!a-z0-9]*) nf ;; esac
[ "${#tok}" -eq 32 ] || nf
dir=$ROOT/$tok${rest:+/$rest}
[ -f "$dir/sub" ] || nf

fmt=''
case ${QUERY_STRING:-} in
    *format=clash*|*format=mihomo*) fmt=clash ;;
    *format=singbox*|*format=sing-box*) fmt=singbox ;;
    *format=links*) fmt=links ;;
    *format=base64*) fmt=base64 ;;
esac
if [ -z "$fmt" ]; then
    ua=$(printf '%s' "${HTTP_USER_AGENT:-}" | tr 'A-Z' 'a-z')
    case $ua in
        *clash*|*mihomo*|*stash*|*flclash*|*nyanpasu*) fmt=clash ;;
        *sing-box*|*singbox*|sfa/*|sfi/*|sfm/*|sft/*) fmt=singbox ;;
        *) fmt=base64 ;;
    esac
fi
case $fmt in
    clash)   f=clash.yaml;   ct='text/yaml; charset=utf-8' ;;
    singbox) f=singbox.json; ct='application/json; charset=utf-8' ;;
    links)   f=links.txt;    ct='text/plain; charset=utf-8' ;;
    *)       f=sub;          ct='text/plain; charset=utf-8' ;;
esac
name=$(cat "$dir/.name" 2>/dev/null || echo TinyBox)
title=$(cat "$dir/.title" 2>/dev/null || true)

printf 'HTTP/1.1 200 OK\r\n'
printf 'Content-Type: %s\r\n' "$ct"
printf 'Cache-Control: no-store\r\n'
printf 'X-Content-Type-Options: nosniff\r\n'
printf 'Profile-Update-Interval: 12\r\n'
printf "Content-Disposition: attachment; filename*=UTF-8''%s\r\n" "$name"
if [ -n "$title" ]; then printf 'Profile-Title: base64:%s\r\n' "$title"; fi
if [ -s "$INFO/$tok" ]; then printf 'Subscription-Userinfo: %s\r\n' "$(cat "$INFO/$tok")"; fi
printf 'Content-Length: %s\r\n\r\n' "$(wc -c <"$dir/$f" | tr -d ' ')"
cat "$dir/$f"
