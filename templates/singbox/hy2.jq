# Hysteria2 (UDP) with Salamander obfuscation
{
  type: "hysteria2",
  tag: "hy2",
  listen: $listen,
  listen_port: ($port | tonumber),
  users: [
    { name: "tinybox", password: $password }
  ],
  obfs: { type: "salamander", password: $obfs },
  tls: {
    enabled: true,
    alpn: [ "h3" ],
    certificate_path: $cert,
    key_path: $key
  }
}
