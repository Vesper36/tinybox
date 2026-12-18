# TUIC v5 (UDP)
# Inputs: $users (array of {name, uuid, password})
{
  type: "tuic",
  tag: "tuic",
  listen: $listen,
  listen_port: ($port | tonumber),
  users: ($users | map({ name, uuid, password })),
  congestion_control: "bbr",
  tls: {
    enabled: true,
    alpn: [ "h3" ],
    certificate_path: $cert,
    key_path: $key
  }
}
