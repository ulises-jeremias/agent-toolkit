---
name: growth-analytics
description: Track social growth metrics and controlled experiments while strictly separating direct platform API measurements from estimates and never fabricating statistical significance. Use for post-campaign reviews, A/B variant logs, and audience feedback analysis.
origin:
  type: first-party
triggers:
  - growth analytics
  - social metrics
  - ab experiment
  - campaign report
---

# Growth Analytics & Controlled Experiments

Measure what happened truthfully without conflating platform telemetry with
estimates.

## Metric Provenance Rules

1. **Direct vs Estimated Separation:**
   - Label verified platform telemetry as `source: "direct_api"`, `reported: true`
     (impressions, likes, reposts, replies, link clicks, follower deltas).
   - Label any inferred/interpolated value or Draft-Only projection as
     `source: "estimate"`, `reported: false`. Never present estimates as
     reported metrics.
2. **Controlled Experiments:** Record structured A/B experiments with:
   - `hypothesis`: explicit falsifiable statement
   - `variant_a` and `variant_b`: exact copy/media/format difference
   - `metric_window`: fixed observation window
   - `sample_size`: measured denominator
   - `outcome`: observed numbers + honest conclusion (`inconclusive` when sample
     size is small — never fabricate statistical significance).
3. **Privacy:** Never ingest or correlate private repository or client metrics
   into public social growth reports.
