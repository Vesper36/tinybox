# AnyTLS (TCP): TLS with padding against traffic fingerprinting; sing-box 1.12+
# Inputs: $users (array of {name, password})
{
  type: "anytls",
  tag: "anytls",
  listen: $listen,
  listen_port: ($port | tonumber),
  users: ($users | map({ name, password })),
  tls: {
    enabled: true,
    certificate_path: $cert,
    key_path: $key
  }
}
