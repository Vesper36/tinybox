#!/usr/bin/env bash
# Offline test: renders server config, share links and all subscription formats from a
# synthetic state, then validates them with jq (and `sing-box check` / PyYAML when available).
# Usage: tests/render_test.sh [path/to/sing-box]
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
SB_BIN=${1:-$(command -v sing-box || true)}

export TB_DIR=$WORK/etc TB_LOG=$WORK/tinybox.log NO_COLOR=1
TB_CONF=$TB_DIR/tinybox.conf TB_BIN=$TB_DIR/bin TB_SB=$TB_BIN/sing-box TB_SB_CONF=$TB_DIR/config.json
TB_CERT_DIR=$TB_DIR/cert TB_SUB_DIR=$TB_DIR/sub TB_BACKUP_DIR=$TB_DIR/backup TB_HOME=$ROOT TB_VERSION=test
TB_CMD=/bin/true TB_YES=1
for f in utils i18n env firewall optimize singbox protocols subscription argo users traffic watch unlock merge domain settings tui wizard maintain; do
    # shellcheck disable=SC1090
    . "$ROOT/lib/$f.sh"
done
i18n_init
mkdir -p "$TB_BIN"
if [[ -n $SB_BIN ]]; then ln -s "$SB_BIN" "$TB_SB"; fi

pass=0 fail=0
check() { if "$@"; then pass=$((pass + 1)); else echo "FAIL: $*" >&2; fail=$((fail + 1)); fi; }

# --- synthetic state ---
HAS_IPV6=1; MEM_MB=512; INIT_SYS=systemd
port_in_use() { return 1; }          # pretend every port is free
# no services in the test sandbox
svc_restart() { :; }; svc_active() { return 0; }; core_restart() { :; }; nft_apply() { :; }
fails() { ! ( "$@" ) >/dev/null 2>&1; }
cfg_set PUBLIC_V4 203.0.113.10
cfg_set NODE_PREFIX "Test-Node"
cfg_set SERVER_DNS 1.1.1.1
cfg_set REALITY_SNI www.microsoft.com
if [[ -x $TB_SB ]]; then
    kp=$("$TB_SB" generate reality-keypair)
    cfg_set REALITY_PRIVKEY "$(awk -F': *' '/PrivateKey/{print $2}' <<<"$kp")"
    cfg_set REALITY_PUBKEY "$(awk -F': *' '/PublicKey/{print $2}' <<<"$kp")"
else
    cfg_set REALITY_PRIVKEY "uFq7pY8PEnBTgJ0v1tBvBqQyX7VYvQfCw4V2O9GfJ3E"
    cfg_set REALITY_PUBKEY "Vd0tZ1p2mO4b1Wq3h6kQkQdW4X2wZ0dJx9t0jYbq1n0"
fi
ensure_secrets
for p in reality hy2 tuic ss; do proto_add "$p"; done
cfg_set SUB_PORT 34567

check [ "$REALITY_PORT" = 443 ]
check [ "$HY2_PORT" = 443 ]
check [ "$TUIC_PORT" != 443 ]

# --- server config for several DNS variants ---
for dns in local 1.1.1.1 https://1.1.1.1/dns-query https://dns.google/dns-query tls://8.8.8.8; do
    cfg_set SERVER_DNS "$dns"
    config_build
    check jq -e '.inbounds | length == 4' "$TB_SB_CONF" >/dev/null
done
check jq -e '.log.disabled == true' "$TB_SB_CONF" >/dev/null
check jq -e '[.route.rules[] | select(.protocol == "bittorrent")] | length == 1' "$TB_SB_CONF" >/dev/null

# domain + ws inbound with a real-looking cert
cp "$TB_CERT_DIR/self.crt" "$TB_CERT_DIR/example.com.crt"; cp "$TB_CERT_DIR/self.key" "$TB_CERT_DIR/example.com.key"
cfg_set DOMAIN example.com; cfg_set CERT_READY 1
cfg_set DOMAIN_CERT "$TB_CERT_DIR/example.com.crt"; cfg_set DOMAIN_KEY "$TB_CERT_DIR/example.com.key"
proto_add ws
config_build
check jq -e '.inbounds | length == 5' "$TB_SB_CONF" >/dev/null
check jq -e '.inbounds[] | select(.tag == "hy2") | .tls.certificate_path | endswith("example.com.crt")' "$TB_SB_CONF" >/dev/null
check [ "$WS_PORT" = 2053 ]

# --- subscription outputs ---
sub_generate
d=$(sub_dir)
check [ "$(wc -l <"$d/links.txt")" -eq 5 ]
check grep -q '^vless://.*security=reality' "$d/links.txt"
check grep -q '^hysteria2://.*sni=example.com.*insecure=0' "$d/links.txt"
check grep -q '^tuic://' "$d/links.txt"
check grep -q '^ss://2022-blake3-aes-128-gcm:' "$d/links.txt"
check grep -q 'type=ws' "$d/links.txt"
check cmp -s <(base64 -d <"$d/sub") "$d/links.txt"
check jq -e '.outbounds | length == 8' "$d/singbox.json" >/dev/null
if python3 -c 'import yaml' 2>/dev/null; then
    check python3 -c 'import sys,yaml; c=yaml.safe_load(open(sys.argv[1])); assert len(c["proxies"])==5; assert c["dns"]["enhanced-mode"]=="fake-ip"; assert c["ipv6"] is False' "$d/clash.yaml"
fi

# self-signed mode (no domain): pinning fields present
for k in DOMAIN CERT_READY DOMAIN_CERT DOMAIN_KEY; do cfg_unset "$k"; done
proto_remove ws
config_build; sub_generate; d=$(sub_dir)
check grep -q 'insecure=1&pinSHA256=[0-9a-f]\{64\}' "$d/links.txt"
check grep -q "fingerprint: $SELF_FP" "$d/clash.yaml"
check jq -e '[.outbounds[] | select(.type == "hysteria2") | .tls.certificate | length > 0] | all' "$d/singbox.json" >/dev/null

if [[ -x $TB_SB ]]; then
    check "$TB_SB" check -c "$TB_SB_CONF"
    check "$TB_SB" check -c "$d/singbox.json"
else
    echo "sing-box binary not given: skipping 'sing-box check'"
fi

# templates render
render_template "$ROOT/templates/service/systemd.service" DESC=x EXEC=/bin/true ENV= MEMMAX= WORKDIR=/ >"$WORK/unit"
check grep -q '^ExecStart=/bin/true' "$WORK/unit"
SUB_PORT=34567; caddy_write_config
check grep -q 'http://:34567' "$TB_DIR/Caddyfile"

# OpenRC service file
render_template "$ROOT/templates/service/openrc.init" NAME=tinybox DESC=x CMD=/bin/sing-box "ARGS=run -c /x.json" \
    "ENV=export GOMEMLIMIT=64MiB" LOG= WORKDIR=/ >"$WORK/openrc"
check grep -q '^command_args="run -c /x.json"' "$WORK/openrc"
check grep -q '^export GOMEMLIMIT=64MiB' "$WORK/openrc"
check sh -n "$WORK/openrc"

# NAT range: every new port must come from the range
for p in tuic ss; do proto_remove "$p"; done
cfg_set NAT_RANGE 20000-20005
proto_add tuic; proto_add ss
check [ "$TUIC_PORT" -ge 20000 ] && check [ "$TUIC_PORT" -le 20005 ]
check [ "$SS_PORT" -ge 20000 ] && check [ "$SS_PORT" -le 20005 ]
check [ "$(random_port tcp)" -ge 20000 ]
cfg_unset NAT_RANGE

# ---------------------------------------------------------------- 1.1 features
# AnyTLS inbound, client outputs
proto_add anytls
config_build
check jq -e '[.inbounds[] | select(.type == "anytls")] | length == 1' "$TB_SB_CONF" >/dev/null
sub_generate; d=$(sub_dir)
check grep -q '^anytls://.*insecure=1' "$d/links.txt"
check jq -e '[.outbounds[] | select(.type == "anytls") | .tls.certificate | length > 0] | all' "$d/singbox.json" >/dev/null
check grep -q 'type: anytls' "$d/clash.yaml"

# owner keeps the credentials created at install (migration safety): same UUID / passwords in inbounds
# shellcheck disable=SC2016
check jq -e --arg u "$UUID" '.inbounds[] | select(.tag == "vless-reality") | .users[0].uuid == $u' "$TB_SB_CONF" >/dev/null
# shellcheck disable=SC2016
check jq -e --arg p "$HY2_PASS" '.inbounds[] | select(.tag == "hy2") | .users[0].password == $p' "$TB_SB_CONF" >/dev/null
owner_links_before=$(all_links)

# users: add, credentials in every multi-user inbound, own subscription without SS-2022
TB_YES=1
user_add alice --quota 1 --expire 2099-12-31 >/dev/null
user_add bob --expire 30d --reset-day 1 >/dev/null
check [ "$(users_count)" = 2 ]
check jq -e '[.inbounds[] | select(.tag == "vless-reality") | .users[].name] == ["default", "alice", "bob"]' "$TB_SB_CONF" >/dev/null
check jq -e '[.inbounds[] | select(.tag == "hy2" or .tag == "tuic" or .tag == "anytls") | .users | length == 3] | all' "$TB_SB_CONF" >/dev/null
check jq -e '.inbounds[] | select(.tag == "ss") | has("users") | not' "$TB_SB_CONF" >/dev/null
atok=$(user_get alice | jq -r .token)
check [ -s "$(sub_dir "$atok")/clash.yaml" ]
check [ "$(grep -c '^ss://' "$(sub_dir "$atok")/links.txt")" = 0 ]
check grep -q "$(user_get alice | jq -r .uuid)" "$(sub_dir "$atok")/links.txt"
check [ "$(all_links)" = "$owner_links_before" ]
check [ "$(user_get bob | jq -r .expire)" = "$(date -d "@$(( $(date +%s) + 30 * 86400 ))" +%F)" ]
check jq -e . "$(sub_dir "$atok")/singbox.json" >/dev/null
if [[ -x $TB_SB ]]; then check "$TB_SB" check -c "$TB_SB_CONF"; check "$TB_SB" check -c "$(sub_dir "$atok")/singbox.json"; fi
if python3 -c 'import yaml' 2>/dev/null; then
    check python3 -c 'import sys,yaml; c=yaml.safe_load(open(sys.argv[1])); assert len(c["proxies"])==4' "$(sub_dir "$atok")/clash.yaml"
fi
check fails user_add "bad name"
check fails user_valid_name default

# accounting (pretend nftables is usable): marked outbounds, auth_user rules, nft ruleset
nft_usable() { return 0; }
config_build
check jq -e '[.outbounds[] | select(.tag | startswith("u-")) | .routing_mark] | length == 3' "$TB_SB_CONF" >/dev/null
check jq -e '[.route.rules[] | select(.auth_user == ["alice"]) | .outbound] == ["u-2"]' "$TB_SB_CONF" >/dev/null
check jq -e '[.route.rules[] | select(.inbound == ["ss"]) | .outbound] == ["u-1"]' "$TB_SB_CONF" >/dev/null
[[ -x $TB_SB ]] && check "$TB_SB" check -c "$TB_SB_CONF"
nft_render >"$WORK/nft.conf"
check grep -q 'counter name "u2_up"' "$WORK/nft.conf"
check grep -q 'ct mark 0x7b5a0003 counter name "u3_down"' "$WORK/nft.conf"
check grep -q "udp dport $HY2_PORT counter name \"n_hy2_in\"" "$WORK/nft.conf"
check grep -q "^\[ -f .*nft.conf \]" <(nft_boot_cmd; echo)

# stats collection from a synthetic nft JSON reply
nft_table_exists() { return 0; }
# shellcheck disable=SC2329,SC2317
nft() { printf '%s' '{"nftables":[{"metainfo":{}},{"counter":{"name":"u1_up","bytes":100}},{"counter":{"name":"u2_down","bytes":2147483648}},{"counter":{"name":"n_hy2_in","bytes":5}},{"counter":{"name":"u9_up","bytes":7}}]}'; }
stats_collect
check [ "$(stats_user_total default)" = 100 ]
check [ "$(user_used alice)" = 2147483648 ]
check jq -e '.nodes.hy2.in == 5' "$(stats_file)" >/dev/null
unset -f nft

# quota and expiry enforcement, userinfo header, re-enable on raised quota
users_enforce || true
check [ "$(user_get alice | jq -r '.enabled, .reason' | xargs)" = "false quota" ]
check jq -e '[.inbounds[] | select(.tag == "vless-reality") | .users[].name] | index("alice") | not' <(config_build; cat "$TB_SB_CONF") >/dev/null
users_save "$(jq '(.users[] | select(.name == "bob") | .expire) = "2000-01-01"' <<<"$(users_db)")"
users_enforce || true
check [ "$(user_get bob | jq -r .reason)" = expire ]
user_set alice --quota 5 >/dev/null
check [ "$(user_get alice | jq -r .enabled)" = true ]
sub_userinfo_write
check grep -q '^upload=0; download=2147483648; total=5368709120; expire=' "$TB_SUB_DIR/info/$atok"

# auto-format CGI: user agent detection, query override, unknown tokens
cgi() { REQUEST_URI=$1 QUERY_STRING=${3:-} HTTP_USER_AGENT=$2 sh "$TB_SUB_DIR/www/cgi-bin/index.cgi"; }
check grep -q '^proxies:' <(cgi "/$SUB_TOKEN/" 'clash-verge/v2.0')
check grep -q '"outbounds"' <(cgi "/$SUB_TOKEN/" 'SFA/1.12.0')
check grep -q '^Subscription-Userinfo: upload=0' <(cgi "/$atok/" 'Shadowrocket/2000' | tr -d '\r')
check grep -q '^vless://' <(cgi "/$SUB_TOKEN/" 'curl/8' | tail -n1 | base64 -d)
check grep -q '^proxies:' <(cgi "/$SUB_TOKEN/" 'curl/8' 'format=clash')
check grep -q '404' <(cgi "/0123456789abcdef0123456789abcdef/" 'clash')
check grep -q '404' <(cgi "/cgi-bin/index.cgi" 'clash')

# Hysteria2 port hopping in every output and in the nft ruleset
cfg_set HY2_HOP 30000-30999
sub_generate; d=$(sub_dir)
check grep -q 'hysteria2://.*&mport=30000-30999' "$d/links.txt"
check grep -q 'ports: 30000-30999' "$d/clash.yaml"
check jq -e '[.outbounds[] | select(.type == "hysteria2") | .server_ports == ["30000:30999"]] | all' "$d/singbox.json" >/dev/null
nft_render >"$WORK/nft.conf"
check grep -q "udp dport 30000-30999 .*redirect to :$HY2_PORT" "$WORK/nft.conf"
check fails port_usable 30500 tuic
check port_usable 30500 anytls
[[ -x $TB_SB ]] && check "$TB_SB" check -c "$d/singbox.json"
cfg_unset HY2_HOP

# WARP routing: endpoint plus domain rules for the chosen services
cfg_set WARP_ENABLED 1; cfg_set WARP_SERVICES openai,netflix
cfg_set WARP_PRIVKEY "$(rand_b64 32)"; cfg_set WARP_PEER_PUB "bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo="
cfg_set WARP_V4 172.16.0.2; cfg_set WARP_V6 2606:4700:110:8a36::1; cfg_set WARP_RESERVED 1,2,3
config_build
check jq -e '.endpoints[0].type == "wireguard" and .endpoints[0].peers[0].reserved == [1,2,3]' "$TB_SB_CONF" >/dev/null
check jq -e '[.route.rules[] | select(.outbound == "warp") | .domain_suffix | index("chatgpt.com") and index("netflix.com")] | all' "$TB_SB_CONF" >/dev/null
check jq -e '(.route.rules | map(.outbound) | index("warp")) < (.route.rules | map(.outbound) | index("u-1"))' "$TB_SB_CONF" >/dev/null
[[ -x $TB_SB ]] && check "$TB_SB" check -c "$TB_SB_CONF"
cfg_set WARP_ENABLED 0

# the merge and Telegram checks need python3 for local HTTP servers
if have python3; then
# merged subscription from another server (served locally)
REMOTE=$WORK/remote; mkdir -p "$REMOTE/tok"
sed 's/Test-Node/Far/g' "$(sub_dir)/links.txt" >"$REMOTE/tok/links.txt"
jq '(.outbounds[] | select(.tag | startswith("Test-Node")) | .tag) |= sub("Test-Node"; "Far")' "$(sub_dir)/singbox.json" >"$REMOTE/tok/singbox.json"
sed 's/Test-Node/Far/g' "$(sub_dir)/clash.yaml" >"$REMOTE/tok/clash.yaml"
mport=$((40000 + RANDOM % 9999))
( cd "$REMOTE" && exec python3 -m http.server "$mport" --bind 127.0.0.1 >/dev/null 2>&1 ) &
srv=$!
sleep 1
merge_add "http://127.0.0.1:$mport/tok/clash.yaml" --prefix US >/dev/null
d=$(sub_dir)
nlocal=$(proto_list_enabled | wc -w)
check [ "$(grep -c '://' "$d/links.txt")" -eq $(( nlocal * 2 )) ]
check grep -q '#US-Far-Reality' "$d/links.txt"
check jq -e '[.outbounds[] | select(.tag | startswith("US-Far-"))] | length > 0' "$d/singbox.json" >/dev/null
check jq -e '.outbounds[0].outbounds | index("US-Far-Hy2")' "$d/singbox.json" >/dev/null
check grep -q '"US-Far-Reality"' "$d/clash.yaml"
if python3 -c 'import yaml' 2>/dev/null; then
    check python3 -c 'import sys,yaml; c=yaml.safe_load(open(sys.argv[1])); n=[p["name"] for p in c["proxies"]]; assert len(n)==len(set(n)) and "US-Far-Hy2" in c["proxy-groups"][0]["proxies"]' "$d/clash.yaml"
fi
[[ -x $TB_SB ]] && check "$TB_SB" check -c "$d/singbox.json"
check fails merge_add "http://127.0.0.1:$mport/tok/sub"
check [ "$(grep -c '://' "$(sub_dir "$atok")/links.txt")" -eq $(( nlocal - 1 )) ]
merge_remove 1 >/dev/null
check [ "$(grep -c '://' "$(sub_dir)/links.txt")" -eq "$nlocal" ]

# hostile remote: junk lines, YAML anchors and top-level keys, odd outbound types and tags
mkdir -p "$REMOTE/evil"
{ head -n1 "$REMOTE/tok/links.txt"; printf 'javascript:alert(1)\nnot a link\r\nvless://x@1.2.3.4:443 with space\n'; } >"$REMOTE/evil/links.txt"
jq '.outbounds += [{type:"direct", tag:"Evil-Direct"}, {type:"socks", tag:"Evil-Socks", server:"127.0.0.1", server_port:1}]
    | (.outbounds[] | select(.tag == "Far-Reality")) |= (.tag = "Far\"Re\nal" | .detour = "x" | .domain_resolver = "nope")' \
    "$REMOTE/tok/singbox.json" >"$REMOTE/evil/singbox.json"
{ echo 'proxies:'; echo '  - name: "Ev\il"'; echo '    type: ss'; echo '    server: &a 1.2.3.4'; echo 'rules: [MATCH,DIRECT]'; } >"$REMOTE/evil/clash.yaml"
merge_add "http://127.0.0.1:$mport/evil/links.txt" --prefix 'X"Y' >/dev/null
d=$(sub_dir)
check [ "$(grep -c '://' "$d/links.txt")" -eq $(( nlocal + 1 )) ]
check fails grep -q 'javascript:\|not a link\|with space' "$d/links.txt"
check jq -e '[.outbounds[] | select(.tag | test("Evil"))] | length == 0' "$d/singbox.json" >/dev/null
check jq -e '[.outbounds[] | select(.tag == "XY-FarReal")] | length == 1 and (.[0] | has("detour") or has("domain_resolver") | not)' "$d/singbox.json" >/dev/null
[[ -x $TB_SB ]] && check "$TB_SB" check -c "$d/singbox.json"
check fails grep -q 'Ev\\il\|&a\|MATCH,DIRECT' "$d/clash.yaml"
if python3 -c 'import yaml' 2>/dev/null; then
    check python3 -c 'import sys,yaml; c=yaml.safe_load(open(sys.argv[1])); assert "rules" in c and all("Ev" not in p["name"] for p in c["proxies"])' "$d/clash.yaml"
fi
merge_remove 1 >/dev/null
check [ "$(grep -c '://' "$(sub_dir)/links.txt")" -eq "$nlocal" ]
check fails merge_add "http://127.0.0.1:$mport/a b/links.txt"

# Telegram notification against a local mock API that records the request
kill "$srv" 2>/dev/null || true
tport=$((mport + 1))
python3 - "$tport" "$WORK/tg.req" <<'PY' &
import sys, http.server
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0))
        open(sys.argv[2], "w").write(self.path + "?" + self.rfile.read(n).decode())
        self.send_response(200); self.end_headers(); self.wfile.write(b'{"ok":true}')
    def log_message(self, *a): pass
http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), H).handle_request()
PY
srv=$!
sleep 1
TB_TG_API="http://127.0.0.1:$tport"
cfg_set TG_TOKEN "123:abc"; cfg_set TG_CHAT 42
notify_event quota "quota test"
wait "$srv" 2>/dev/null || true
check grep -q '^/bot123:abc/sendMessage?chat_id=42&text=%5BTinyBox+Test-Node%5D+quota+test' "$WORK/tg.req"
cfg_set TG_EVENTS down
check notify_event quota "not sent"
check grep -q 'default' <(report_text)
cfg_unset TG_TOKEN
fi

# snapshots: create, list, restore brings back an earlier users.json
mkdir -p "$TB_DIR/script"; echo v1 >"$TB_DIR/script/marker"
snap=$(snapshot_create test)
check [ -s "$snap" ]
user_del bob >/dev/null
echo v2 >"$TB_DIR/script/marker"
snapshot_restore 1 >/dev/null
check [ "$(cat "$TB_DIR/script/marker")" = v1 ]
check user_exists bob

# the web root keeps its inode across regenerations (the server holds it open)
ino=$(stat -c %i "$TB_SUB_DIR/www"); sub_generate
check [ "$(stat -c %i "$TB_SUB_DIR/www")" = "$ino" ]
check [ ! -e "$TB_SUB_DIR/www.new" ]

# Caddy: user-agent routing block present
caddy_write_config
check grep -q 'rewrite @tbclash {path}clash.yaml' "$TB_DIR/Caddyfile"
check grep -q 'auto_https disable_redirects' "$TB_DIR/Caddyfile"

# systemd unit carries the nft restore hook only when needed
render_template "$ROOT/templates/service/systemd.service" DESC=x EXEC=/bin/true ENV= MEMMAX= WORKDIR=/ "PRE=ExecStartPre=-/bin/sh -c 'true'" >"$WORK/unit2"
check grep -q "^ExecStartPre=-/bin/sh -c 'true'" "$WORK/unit2"
render_template "$ROOT/templates/service/openrc.init" NAME=t DESC=x CMD=/bin/x ARGS=y ENV= LOG= WORKDIR=/ "PRE=start_pre() {
    true
}" >"$WORK/openrc2"
check sh -n "$WORK/openrc2"

# ---------------------------------------------------------------- 1.2 features
# no network, services or downloads in the test sandbox
argo_sync() { :; }; sb_write_service() { :; }; sub_server_setup() { :; }; fw_sync() { :; }
users_save "$(jq '(.users[]) |= (.enabled = true | .reason = "")' <<<"$(users_db)")"

# upgrade safety: a 1.1 configuration (no new keys) keeps names, URLs and the profile name
for k in SUB_MODE SUB_NAME HY2_OBFS_ON; do cfg_unset "$k"; done
sub_generate; d=$(sub_dir)
check [ "$(cat "$d/.name")" = "$(urlencode "$(node_prefix)")" ]
check [ -s "$d/sub" ] && check [ ! -e "$d/hy2" ]

check grep -q 'obfs=salamander' "$d/links.txt"

# VMess-WS without TLS: CDN HTTP port, inbound, link, mihomo, sing-box
proto_add vmess
check [ "$VMESS_PORT" = 8080 ]
config_build
check jq -e '.inbounds[] | select(.tag == "vmess-ws") | (.tls == null) and .transport.type == "ws" and (.users | length == 3)' "$TB_SB_CONF" >/dev/null
vm=$(node_link vmess | sed 's#^vmess://##' | base64 -d)
# shellcheck disable=SC2016
check jq -e --arg p "$VMESS_PORT" '.port == $p and .net == "ws" and .tls == "" and .add == "203.0.113.10" and (.path | endswith("?ed=2048"))' <<<"$vm" >/dev/null
cfg_set VMESS_CDN_ADDR www.visa.com.sg; cfg_set VMESS_HOST cdn.example.com
vm=$(node_link vmess | sed 's#^vmess://##' | base64 -d)
check jq -e '.add == "www.visa.com.sg" and .host == "cdn.example.com"' <<<"$vm" >/dev/null
cfg_unset VMESS_CDN_ADDR; cfg_unset VMESS_HOST

# Argo: loopback inbound, left out of links until the tunnel has a hostname, then TLS on 443
cfg_unset ARGO_HOST
proto_add argo
config_build
check jq -e '.inbounds[] | select(.tag == "vmess-argo") | .listen == "127.0.0.1" and (.tls == null)' "$TB_SB_CONF" >/dev/null
check [ "$(all_links | grep -c '#\|^vmess://')" -eq "$(proto_list_served | wc -w)" ]
check [ "$(proto_list_served | grep -c argo)" = 0 ]
cfg_set ARGO_HOST abc-def.trycloudflare.com
vm=$(node_link argo | sed 's#^vmess://##' | base64 -d)
check jq -e '.add == "abc-def.trycloudflare.com" and .port == "443" and .tls == "tls" and .sni == "abc-def.trycloudflare.com"' <<<"$vm" >/dev/null
cfg_set ARGO_CDN_ADDR www.visa.com.sg
check jq -e '.add == "www.visa.com.sg" and .host == "abc-def.trycloudflare.com"' <(node_link argo | sed 's#^vmess://##' | base64 -d) >/dev/null
cfg_unset ARGO_CDN_ADDR
check [ -z "$(fw_wanted | grep "^$ARGO_PORT/")" ]
# argo hostname from the cloudflared log
printf '2026 INF |  https://new-host-1.trycloudflare.com  |\n' >"$(argo_log)"
check argo_refresh_host 0
check [ "$ARGO_HOST" = new-host-1.trycloudflare.com ]
check fails argo_refresh_host 0
sub_generate; d=$(sub_dir)
check grep -q '^vmess://' "$d/links.txt"
check [ "$(grep -c 'type: vmess' "$d/clash.yaml")" = 2 ]
check jq -e '[.outbounds[] | select(.type == "vmess")] | length == 2' "$d/singbox.json" >/dev/null
if [[ -x $TB_SB ]]; then check "$TB_SB" check -c "$TB_SB_CONF"; check "$TB_SB" check -c "$d/singbox.json"; fi
if python3 -c 'import yaml' 2>/dev/null; then
    check python3 -c 'import sys,yaml; c=yaml.safe_load(open(sys.argv[1])); v=[p for p in c["proxies"] if p["type"]=="vmess"]; assert len(v)==2 and v[1]["tls"] is True and v[1]["ws-opts"]["headers"]["Host"]' "$d/clash.yaml"
fi

# Hysteria2 without obfuscation
cfg_set HY2_OBFS_ON 0
config_build; sub_generate; d=$(sub_dir)
check jq -e '.inbounds[] | select(.tag == "hy2") | has("obfs") | not' "$TB_SB_CONF" >/dev/null
check [ "$(grep -c 'obfs' "$d/links.txt")" = 0 ]
check [ "$(grep -c 'obfs' "$d/clash.yaml")" = 0 ]
check jq -e '[.outbounds[] | select(.type == "hysteria2") | has("obfs")] | any | not' "$d/singbox.json" >/dev/null
cfg_set HY2_OBFS_ON 1

# separate subscriptions with a custom profile name; CGI serves /<token>/<protocol>/
cfg_set SUB_MODE both; cfg_set SUB_NAME "My-Sub"
sub_generate; d=$(sub_dir)
check [ "$(cat "$d/.name")" = My-Sub ]
check [ "$(base64 -d <"$d/hy2/.title")" = "$(proto_name hy2)" ]
check [ "$(wc -l <"$d/hy2/links.txt")" = 1 ]
check grep -q '^hysteria2://' "$d/hy2/links.txt"
check grep -q '^Profile-Title: base64:TXktU3Vi' <(cgi "/$SUB_TOKEN/" 'clash-verge/v2' | tr -d '\r')
check grep -q "^Content-Disposition: attachment; filename\*=UTF-8''My-Sub" <(cgi "/$SUB_TOKEN/" 'clash-verge/v2' | tr -d '\r')
check grep -q '^proxies:' <(cgi "/$SUB_TOKEN/hy2/" 'mihomo/1.19')
check grep -q 'type: hysteria2' <(cgi "/$SUB_TOKEN/hy2/" 'mihomo/1.19')
check grep -q '^hysteria2://' <(cgi "/$SUB_TOKEN/hy2/" 'curl/8' | tail -n1 | base64 -d)
check grep -q '404' <(cgi "/$SUB_TOKEN/../" 'curl/8')
check grep -q '404' <(cgi "/$SUB_TOKEN/nope/" 'curl/8')
check [ -s "$(sub_dir "$atok")/vmess/sub" ]
check [ ! -e "$(sub_dir "$atok")/ss" ]
cfg_set SUB_MODE separate
sub_generate; d=$(sub_dir)
check [ ! -e "$d/sub" ] && check [ -s "$d/reality/sub" ]
check grep -q '404' <(cgi "/$SUB_TOKEN/" 'curl/8')
[[ -x $TB_SB ]] && check "$TB_SB" check -c "$d/vmess/singbox.json"
cfg_set SUB_MODE aggregated
sub_generate

# Caddy names every subscription
SUB_BACKEND=caddy
caddy_write_config
check grep -q "Content-Disposition \"attachment; filename\*=UTF-8''My-Sub\"" "$TB_DIR/Caddyfile"
check grep -q 'Profile-Title "base64:TXktU3Vi"' "$TB_DIR/Caddyfile"
SUB_BACKEND=busybox

# unlock DNS: second resolver and a resolve rule for the chosen services
cfg_set UNLOCK_DNS https://dns.example.net/dns-query; cfg_set UNLOCK_SERVICES netflix,disney
config_build
check jq -e '[.dns.servers[].tag] | index("unlock") and index("bootstrap")' "$TB_SB_CONF" >/dev/null
check jq -e '[.route.rules[] | select(.action == "resolve" and .server == "unlock") | .domain_suffix | index("netflix.com")] | length == 1' "$TB_SB_CONF" >/dev/null
[[ -x $TB_SB ]] && check "$TB_SB" check -c "$TB_SB_CONF"
cfg_unset UNLOCK_DNS

# domain + reverse proxy: WS nodes on loopback behind Caddy, one public port, subscription on it too
cfg_set DOMAIN example.com; cfg_set CERT_READY 1; cfg_set CERT_METHOD http
cfg_set DOMAIN_CERT "$TB_CERT_DIR/example.com.crt"; cfg_set DOMAIN_KEY "$TB_CERT_DIR/example.com.key"
proto_add ws; cfg_set VMESS_TLS 1
cfg_set REVERSE_PROXY 1; cfg_set PROXY_PORT 8443
config_build
check jq -e '.inbounds[] | select(.tag == "vless-ws") | .listen == "127.0.0.1" and (.tls == null)' "$TB_SB_CONF" >/dev/null
check jq -e '.inbounds[] | select(.tag == "vmess-ws") | .listen == "127.0.0.1" and (.tls == null)' "$TB_SB_CONF" >/dev/null
check grep -q '@example.com:8443?.*type=ws' <(node_link ws)
check jq -e '.port == "8443" and .tls == "tls" and .add == "example.com"' <(node_link vmess | sed 's#^vmess://##' | base64 -d) >/dev/null
check [ "$(sub_base_url)" = "https://example.com:8443/$SUB_TOKEN" ]
caddy_write_config
check grep -q "^https://example.com:34567, https://example.com:8443 {" "$TB_DIR/Caddyfile"
check grep -q "reverse_proxy @tbws 127.0.0.1:$WS_PORT" "$TB_DIR/Caddyfile"
check grep -q "reverse_proxy @tbvm 127.0.0.1:$VMESS_PORT" "$TB_DIR/Caddyfile"
check grep -qx '8443/tcp' <(fw_wanted)
check [ -z "$(fw_wanted | grep -x "$WS_PORT/tcp")" ]
check fails port_usable 8443 anytls
[[ -x $TB_SB ]] && check "$TB_SB" check -c "$TB_SB_CONF"
if have caddy; then check caddy validate --config "$TB_DIR/Caddyfile" --adapter caddyfile; fi
cfg_set PROXY_PORT 443
check [ "$(sub_base_url)" = "https://example.com/$SUB_TOKEN" ]
check fails rp_port_check
cfg_set PROXY_PORT 8443
cfg_set REVERSE_PROXY 0; cfg_set VMESS_TLS 0
check jq -e '.inbounds[] | select(.tag == "vless-ws") | .tls.enabled' <(config_build; cat "$TB_SB_CONF") >/dev/null
proto_remove ws
for k in DOMAIN CERT_READY CERT_METHOD DOMAIN_CERT DOMAIN_KEY; do cfg_unset "$k"; done

# options: parse, validate, print back as the same command line
settings_reset
settings_parse --protocols reality,hy2,vmess,argo --port vmess=random --node-name argo=My-Argo --sub-mode both \
    --sub-name 'Tiny Sub' --sub-port random --warp openai,netflix --unlock-dns 1.1.1.1 --hy2-obfs off --log \
    --optimize off --merge US=http://203.0.113.5:1234/abc --argo temp --ws-path ws1
check [ "${OPT[port:vmess]}" = random ] && check [ "${OPT[name:argo]}" = My-Argo ] && check [ "${OPT[log]}" = on ]
check [ "${OPT[ws-path]}" = /ws1 ] && check [ "${OPT[optimize]}" = off ] && check [ "${OPT[merge]}" = $'US=http://203.0.113.5:1234/abc\n' ]
settings_to_args; args=("${OPT_ARGS[@]}")
declare -A before=(); for k in "${!OPT[@]}"; do before[$k]=${OPT[$k]}; done
settings_reset; settings_parse "${args[@]}"
same=1; for k in "${!before[@]}"; do [[ ${OPT[$k]:-} == "${before[$k]}" ]] || same=0; done
check [ "$same" = 1 ] && check [ "${#OPT[@]}" = "${#before[@]}" ]
check grep -qF -- "--tg-token ***" <(settings_reset; settings_parse --tg-token 1:abc --tg-chat 5; settings_cmdline)
for bad in "--sub-mode x" "--port vmess=abc" "--port foo=1" "--hop 1-x" "--warp nope" "--users default" "--argo x" \
           "--domain bad_domain" "--sub-port 70000" "--bogus 1" "--protocols" "--hy2-obfs maybe"; do
    # shellcheck disable=SC2086
    check fails settings_parse $bad
done

# tinybox set: applies, rebuilds and keeps the result; a failing change rolls back to the snapshot
mkdir -p "$TB_DIR/script"
cmd_set --sub-mode separate --sub-name Set-Name --node-name hy2=Fast-Hy2 --port tuic=random --sub-port random \
    --users carol --unlock-dns 9.9.9.9 --hy2-obfs off >/dev/null
check [ "$SUB_MODE" = separate ] && check [ "$SUB_NAME" = Set-Name ] && check [ "$HY2_NAME" = Fast-Hy2 ]
check [ "$SUB_PORT" -ge 50000 ] && check user_exists carol && check [ "$UNLOCK_DNS" = 9.9.9.9 ]
check [ -s "$(sub_dir)/hy2/sub" ] && check [ "$(base64 -d <"$(sub_dir)/hy2/.title")" = Fast-Hy2 ]
check jq -e '.inbounds[] | select(.tag == "hy2") | has("obfs") | not' "$TB_SB_CONF" >/dev/null
sp=$SUB_PORT; tp=$TUIC_PORT
check fails cmd_set --sub-mode aggregated --reality-bogus 1
check fails cmd_set --sub-mode aggregated --protocols ws,vmess --vmess-tls on
cfg_load
check [ "$SUB_MODE" = separate ] && check [ "$SUB_PORT" = "$sp" ] && check [ "$TUIC_PORT" = "$tp" ]
check [ "$(proto_list_enabled | wc -w)" -ge 3 ]
cmd_set --sub-mode aggregated --unlock-dns off --hy2-obfs on >/dev/null

# the wizard through the text dialogs (same screens as dialog / whiptail)
TB_UI=text
wz_out=$(
    # a first installation: no configuration, no users
    for v in $CFG_KEYS; do unset "$v"; done
    # shellcheck disable=SC2317,SC2329
    users_count() { echo 0; }
    TB_YES=0
    settings_reset
    # 1 protocols: tick vmess (7), next | 2 nodes: back, protocols next, nodes: vmess (5) -> name, port, done, next
    # 3 modules: untick optimize (1), next, low-mem menu default | 4 sub: tick separate, name, port, no merge
    # 5 domain: no | 6 summary: yes
    wizard_install >/dev/null 2>"$WORK/wizard.err" <<'IN'
7

b

5
2
My-VM
3
28080
1
1
1


2

Tiny Sub
random

n
y
IN
    printf '%s|' "${OPT[protocols]}" "${OPT[name:vmess]}" "${OPT[port:vmess]}" "${OPT[optimize]}" "${OPT[low-mem]}" \
        "${OPT[sub-mode]}" "${OPT[sub-name]}" "${OPT[sub-port]}" "${OPT[domain]}"
) || { cp "$WORK/wizard.err" /tmp/wizard.err; tail -n 5 "$WORK/wizard.err"; }
check [ "$wz_out" = "reality,hy2,vmess|My-VM|28080|off|auto|both|Tiny-Sub|random|off|" ] || echo "wizard: $wz_out"
unset TB_UI

# i18n: every key used in the code exists in both languages
# shellcheck disable=SC2016
missing=$(grep -ohE '\$\(t [a-z0-9_]+' "$ROOT"/tinybox.sh "$ROOT"/lib/*.sh | sed 's/^\$(t //' | sort -u | while read -r k; do
    [[ -n ${MSG_ZH[$k]:-} && -n ${MSG_EN[$k]:-} ]] || echo "$k"; done)
check [ -z "$missing" ] || echo "missing i18n keys: $missing"

echo "passed: $pass  failed: $fail"
[[ $fail -eq 0 ]]
