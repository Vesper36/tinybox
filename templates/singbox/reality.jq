# VLESS + REALITY + Vision (TCP)
{
  type: "vless",
  tag: "vless-reality",
  listen: $listen,
  listen_port: ($port | tonumber),
  users: [
    { name: "tinybox", uuid: $uuid, flow: "xtls-rprx-vision" }
  ],
  tls: {
    enabled: true,
    server_name: $sni,
    reality: {
      enabled: true,
      handshake: { server: $sni, server_port: 443 },
      private_key: $private_key,
      short_id: [ $short_id ]
    }
  }
}
