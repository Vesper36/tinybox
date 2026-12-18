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
for f in utils i18n env firewall optimize singbox protocols subscription domain maintain; do
    # shellcheck disable=SC1090
    . "$ROOT/lib/$f.sh"
done
i18n_init
mkdir -p "$TB_BIN"
if [[ -n $SB_BIN ]]; then ln -s "$SB_BIN" "$TB_SB"; fi

pass=0 fail=0
check() { if "$@"; then pass=$((pass + 1)); else echo "FAIL: $*"; fail=$((fail + 1)); fi; }

# --- synthetic state ---
HAS_IPV6=1; MEM_MB=512; INIT_SYS=systemd
port_in_use() { return 1; }          # pretend every port is free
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

# i18n: every key used in the code exists in both languages
# shellcheck disable=SC2016
missing=$(grep -ohE '\$\(t [a-z0-9_]+' "$ROOT"/tinybox.sh "$ROOT"/lib/*.sh | sed 's/^\$(t //' | sort -u | while read -r k; do
    [[ -n ${MSG_ZH[$k]:-} && -n ${MSG_EN[$k]:-} ]] || echo "$k"; done)
check [ -z "$missing" ] || echo "missing i18n keys: $missing"

echo "passed: $pass  failed: $fail"
[[ $fail -eq 0 ]]
