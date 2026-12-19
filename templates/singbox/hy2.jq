# Hysteria2 (UDP), Salamander obfuscation unless $obfs is empty
# Inputs: $users (array of {name, password})
{
  type: "hysteria2",
  tag: "hy2",
  listen: $listen,
  listen_port: ($port | tonumber),
  users: ($users | map({ name, password })),
  tls: {
    enabled: true,
    alpn: [ "h3" ],
    certificate_path: $cert,
    key_path: $key
  }
}
+ (if $obfs != "" then { obfs: { type: "salamander", password: $obfs } } else {} end)
