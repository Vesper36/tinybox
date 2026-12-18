# Server configuration skeleton.
# Inputs: $log $dns $inbounds $rules (JSON) and $strategy (string)
{
  log: $log,
  dns: $dns,
  inbounds: $inbounds,
  outbounds: [
    { type: "direct", tag: "direct" }
  ],
  route: {
    rules: $rules,
    final: "direct",
    default_domain_resolver: (
      { server: "dns" } + (if $strategy != "" then { strategy: $strategy } else {} end)
    )
  }
}
