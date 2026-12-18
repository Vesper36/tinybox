# TUIC v5 (UDP)
{
  type: "tuic",
  tag: "tuic",
  listen: $listen,
  listen_port: ($port | tonumber),
  users: [
    { name: "tinybox", uuid: $uuid, password: $password }
  ],
  congestion_control: "bbr",
  tls: {
    enabled: true,
    alpn: [ "h3" ],
    certificate_path: $cert,
    key_path: $key
  }
}
