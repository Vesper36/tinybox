# VMess + WebSocket, optionally with TLS. Also used for the Argo tunnel (loopback, no TLS):
# cloudflared or Caddy terminate TLS in front of it.
# Inputs: $users (array of {name, uuid}), $tag, $tls ("1" or "0"), $path, $domain, $cert, $key
{
  type: "vmess",
  tag: $tag,
  listen: $listen,
  listen_port: ($port | tonumber),
  users: ($users | map({ name, uuid, alterId: 0 })),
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
