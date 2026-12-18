# sing-box client profile (1.12+ format): TUN + fake-ip, IPv4 only, CN direct.
# Inputs: $nodes (array of outbounds) and $tags (array of node tags)
def ruleset($name; $path):
  { type: "remote", tag: $name, format: "binary",
    url: ("https://raw.githubusercontent.com/SagerNet/sing-" + $path + "/rule-set/" + $name + ".srs"),
    download_detour: "proxy" };
{
  log: { level: "warn", timestamp: true },
  dns: {
    servers: [
      { type: "https", tag: "remote", server: "1.1.1.1", detour: "proxy" },
      { type: "https", tag: "local", server: "223.5.5.5" },
      { type: "fakeip", tag: "fakeip", inet4_range: "198.18.0.0/15" }
    ],
    rules: [
      { rule_set: [ "geosite-cn" ], server: "local" },
      { query_type: [ "A" ], server: "fakeip" },
      { query_type: [ "AAAA" ], action: "predefined", rcode: "NOERROR" }
    ],
    final: "remote",
    strategy: "ipv4_only"
  },
  inbounds: [
    { type: "tun", tag: "tun-in", address: [ "172.19.0.1/30" ], mtu: 9000,
      auto_route: true, strict_route: true, stack: "mixed" },
    { type: "mixed", tag: "mixed-in", listen: "127.0.0.1", listen_port: 2080 }
  ],
  outbounds: (
    [ { type: "selector", tag: "proxy", outbounds: ([ "auto" ] + $tags + [ "direct" ]), default: "auto" },
      { type: "urltest", tag: "auto", outbounds: $tags, url: "https://www.gstatic.com/generate_204", interval: "5m" } ]
    + $nodes
    + [ { type: "direct", tag: "direct" } ]
  ),
  route: {
    rules: [
      { action: "sniff" },
      { protocol: "dns", action: "hijack-dns" },
      { ip_is_private: true, outbound: "direct" },
      { rule_set: [ "geosite-cn", "geoip-cn" ], outbound: "direct" }
    ],
    rule_set: [ ruleset("geosite-cn"; "geosite"), ruleset("geoip-cn"; "geoip") ],
    final: "proxy",
    auto_detect_interface: true,
    default_domain_resolver: "local"
  },
  experimental: {
    cache_file: { enabled: true, store_fakeip: true }
  }
}
