# Hysteria2 (UDP) with Salamander obfuscation
# Inputs: $users (array of {name, password})
{
  type: "hysteria2",
  tag: "hy2",
  listen: $listen,
  listen_port: ($port | tonumber),
  users: ($users | map({ name, password })),
  obfs: { type: "salamander", password: $obfs },
  tls: {
    enabled: true,
    alpn: [ "h3" ],
    certificate_path: $cert,
    key_path: $key
  }
}
