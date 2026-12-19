# VLESS + WebSocket + TLS, intended to sit behind a CDN (e.g. Cloudflare).
# With the reverse proxy on, Caddy terminates TLS and this inbound listens on loopback ($tls = "0").
# Inputs: $users (array of {name, uuid})
{
  type: "vless",
  tag: "vless-ws",
  listen: $listen,
  listen_port: ($port | tonumber),
  users: ($users | map({ name, uuid })),
  transport: {
    type: "ws",
    path: $path,
    max_early_data: 2048,
    early_data_header_name: "Sec-WebSocket-Protocol"
  }
}
+ (if $tls == "1" then
    { tls: { enabled: true, server_name: $domain, certificate_path: $cert, key_path: $key } }
  else {} end)
