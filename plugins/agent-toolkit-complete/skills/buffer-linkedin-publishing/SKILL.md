---
name: buffer-linkedin-publishing
description: Coordinate multi-provider social publishing and shadow-mode campaign migration across Buffer GraphQL and remote MCP (https://mcp.buffer.com/mcp), official LinkedIn Posts API (/rest/posts, w_member_social, self-serve $0), X API v2 (xurl Pay-Per-Use), and Upload-Post without double-posting. Use when scheduling cross-platform posts or migrating queues between providers.
origin:
  type: first-party
triggers:
  - buffer mcp
  - buffer publishing
  - linkedin posts api
  - multi-provider publishing
  - campaign migration
  - shadow mode publishing
---

# Multi-Provider Publishing (Buffer, LinkedIn, X, Upload-Post)

Plan, schedule, and migrate OSS campaigns across multiple publishing providers
while preserving single-owner discipline, quota honesty, and zero double-posts.

## Provider Capabilities & Quota Reality

| Provider | Interface | Auth / Tier Notes | Constraints to Surface |
|---|---|---|---|
| **Buffer** | GraphQL API + Official Remote MCP (`https://mcp.buffer.com/mcp`, `mcp/templates/buffer/`) | OAuth or Bearer token (`BUFFER_API_TOKEN` via env/keychain) | Free plan: up to **3 channels**, **10 queued posts per channel**, and **1,000 API requests per 30 days per channel** |
| **LinkedIn** | Official Posts API (`POST /rest/posts`, versioned `Linkedin-Version` header) | Self-serve OAuth 2.0 with `w_member_social` (`$0` API fee) | Token expiry management required; member analytics scopes require separate approval; never claim unavailable metrics as zero |
| **X (Twitter)** | Official X API v2 via `xurl` MCP (`social/x-integration`) | OAuth 2.0 PKCE + Pay-Per-Use prepaid credits | Consumer X Premium does not include API access; URL posts incur higher per-post cost (`estimate-x-cost`) |
| **Upload-Post** | Optional multi-network relay | Operator-configured API token in keychain/env | Treat as an opt-in bridge; enforce single active writer per channel |
| **Draft-Only** | Local JSON/Markdown export packages | Zero credentials required (`$0` spend) | Default fallback whenever credentials, quotas, or approvals are missing |

## Shadow-Mode Ownership Migration (Zero Double-Posting)

When migrating an active channel between providers (for example, moving from
Buffer or Upload-Post to direct LinkedIn `/rest/posts` or `xurl`, or vice
versa):

1. **Export External Schedule First:** Pull or export currently scheduled posts
   from the legacy provider into a local JSON snapshot.
2. **Run Cross-Provider Duplicate Detection:** Check every new candidate post
   against both local campaigns and the imported external schedule using
   `social_studio.py check-duplicate` (canonical normalized SHA-256 plus token
   Jaccard similarity `>= 0.85`).
3. **Operate in Shadow Mode:** Set the target channel mode to `shadow` in the
   brand profile (`schemas/social-brand.schema.json`). Generate drafts, run
   `lint-copy`, compute `approval-hash`, and compare against the active queue
   without dispatching live writes.
4. **Atomic Cutover:** Pause the legacy queue first, verify zero overlapping
   scheduled slots in the overlap window, flip exactly one provider to active
   `review-gated` ownership, and record the cutover timestamp.
5. **Reconcile In-Flight Uncertainty:** Never retry an `uncertain` network
   publish blindly; check the destination channel timeline first and bind every
   dispatch to an `idempotency_key` and `approval_revision_hash`.
