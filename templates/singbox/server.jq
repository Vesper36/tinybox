# Server configuration skeleton.
# Inputs: $log $dns $inbounds $rules $outbounds $endpoints (JSON) and $strategy (string)
{
  log: $log,
  dns: $dns,
  inbounds: $inbounds,
  outbounds: ([ { type: "direct", tag: "direct" } ] + $outbounds)
}
+ (if ($endpoints | length) > 0 then { endpoints: $endpoints } else {} end)
+ {
  route: {
    rules: $rules,
    final: "direct",
    default_domain_resolver: (
      { server: "dns" } + (if $strategy != "" then { strategy: $strategy } else {} end)
    )
  }
}
