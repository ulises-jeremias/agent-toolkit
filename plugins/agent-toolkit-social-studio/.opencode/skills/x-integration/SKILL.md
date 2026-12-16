---
name: x-integration
description: Guided X (Twitter) API v2 and xurl MCP integration with Pay-Per-Use cost estimation, OS keychain credential handling, strict account verification, and Draft-Only fallback. Use when configuring X access, estimating X API costs, or preparing X posts and threads.
origin:
  type: first-party
requires:
  - xurl
triggers:
  - x integration
  - twitter integration
  - xurl
  - x api cost
  - connect x account
---

# X Integration (`xurl` + Draft-Only Fallback)

Integrate with X cleanly through the official `xdevplatform/xurl` CLI and stdio
MCP bridge (`mcp/templates/x/`), while keeping users informed about X Developer
billing and providing full Draft-Only operation when API credits are absent.

## Pricing & Subscription Reality (Must Communicate Clearly)

- X retired legacy monthly **Free**, **Basic ($200/mo)**, and **Pro ($5,000/mo)**
  developer tiers for new signups, moving to **Pay-Per-Use prepaid credits** in
  the X Developer Console (capped at 3M post reads/month before Enterprise).
- **Consumer X subscriptions (X Basic, X Premium, X Premium+) do NOT include X
  Developer API v2 access.** Consumer perks only cover in-app posting, longer
  posts, and in-app analytics/Grok consumer limits.
- Typical Pay-Per-Use estimates: post read `~$0.005`, user read `~$0.010`, owned
  read `~$0.001`, create post `~$0.015`, create post with URL `~$0.200`,
  summoned reply `~$0.010`. Always run `social_studio.py estimate-x-cost`
  before batch reads or URL posts.

## Account Identity & Auth Rules

1. **Never guess X account identity:** Populate `@handle`, `user_id`, and
   verification state strictly from live `/2/users/me` (`xurl`) or explicit
   operator entry labeled `Unverified / Draft-Only`.
2. **OS Keychain / Token Hygiene:** Store OAuth 2.0 PKCE `CLIENT_ID`,
   `CLIENT_SECRET`, and tokens in the OS keychain or `~/.xurl/auth.yml` — never
   in `project.json`, `brands/*.yaml`, renderer JS, or LLM prompt context.
3. **Optional Read-Only Intelligence:** xAI `x_search` (when explicitly
   configured by the user) is read-only search synthesis, never a publishing
   or exact-metrics API.

## Automation & Authenticity Rules

- Zero non-API browser or cookie scraping.
- Automated unsolicited AI replies are **hard-disabled** (`auto_reply_enabled: false`)
  and blocked unless explicit platform authorization and rate limits are active.
- If API credentials or prepaid credits are missing, switch cleanly to
  `draft-only` mode and emit copy-ready Markdown/JSON packages with `$0` spend.
