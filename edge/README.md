# Edge controls

Nginx is the only published service. The API and local database have no host ports in Compose. The edge filters methods and paths, caps the body at 8 KiB, denies internal routes and returns 429 for bursts. The API also applies per-account limits. A signed, single-use delay ticket slows repeated catalog requests. It does not prove a human is present.

## Cloudflare rollout

Use a dedicated test hostname with a matching origin certificate. Replace studio.example.com in cloudflare.json. Review each rule against the plan available on that zone. The JSON groups individual rule bodies by Rulesets API phase. It is not a zone replacement payload.

1. Export existing phase entry points and rule IDs. Use the dashboard or GET /zones/{zone_id}/rulesets/phases/{phase}/entrypoint. Never overwrite unrelated rules.
2. In Security rules, add each custom expression with its listed action. For API automation, append each individual object with POST /zones/{zone_id}/rulesets/{ruleset_id}/rules. If no entry point exists, create a zone ruleset for that phase with its corresponding rules array. Use a scoped token outside the repository.
3. Add the catalog rate rule only if the plan permits these fields and threshold. Keep the application limit active. Use proxied DNS and Full (strict) TLS. Restrict the ALB to reviewed Cloudflare source ranges. Reject the wrong Host header at the origin before trusting forwarded identity.
4. Check the test hostname, health, sign-in, generation and catalog. Review events. Verify direct origin access is closed. Preserve sanitized rule IDs, not API headers. Roll back only the new rule IDs and DNS changes.
5. With multiple proxies, Nginx sees its immediate peer. Configure trusted real-IP ranges for the actual topology before enabling public traffic. Otherwise unrelated users can share limits. Never trust a client-supplied forwarding header by default.

A challenge on the HTML route avoids sending a challenge page to JSON clients. User-agent matches miss many bots and can inconvenience legitimate clients. Authentication, scoped reads, small responses and per-account quotas remain required.

References: https://developers.cloudflare.com/waf/custom-rules/create-api/ and https://developers.cloudflare.com/waf/rate-limiting-rules/
