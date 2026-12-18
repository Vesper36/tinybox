# VLESS + REALITY + Vision (TCP)
# Inputs: $users (array of {name, uuid}) plus the scalar arguments below
{
  type: "vless",
  tag: "vless-reality",
  listen: $listen,
  listen_port: ($port | tonumber),
  users: ($users | map({ name, uuid, flow: "xtls-rprx-vision" })),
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
