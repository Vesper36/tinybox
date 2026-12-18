# Shadowsocks 2022 (TCP + UDP), suited to NAT VPS and relays
{
  type: "shadowsocks",
  tag: "ss",
  listen: $listen,
  listen_port: ($port | tonumber),
  method: $method,
  password: $password
}
