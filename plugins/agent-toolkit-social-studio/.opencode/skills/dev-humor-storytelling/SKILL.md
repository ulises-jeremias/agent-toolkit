---
name: dev-humor-storytelling
description: Craft original developer humor, dry technical observations, and evidence-backed engineering storytelling with conversational lowercase options, honest benchmark caveats, scope-creep absurdity, zero punching down, zero fabricated experiences, zero AI hype, and zero em dashes. Use when writing engaging OSS builder stories or witty developer posts.
origin:
  type: first-party
triggers:
  - dev humor
  - technical storytelling
  - builder story
  - developer shitpost
  - oss narrative
---

# Developer Humor & Technical Storytelling

Write developer posts that sound like a real engineer talking to peers: sharp,
self-aware, technically accurate, and completely free of corporate marketing
slop or manufactured drama.

## Developer Humor Guardrails

1. **Ground Every Joke in Real Engineering Friction:** Good targets include
   scope creep, CI flakiness, yak-shaving, off-by-one regressions, dependency
   hell, and honest benchmark caveats (for example, showing a real speedup right
   next to the hardware caveat or edge case that still breaks).
2. **Conversational Lowercase Option:** When enabled in the active brand profile
   (`voice.lowercase_casual_allowed: true`), short casual observations and dry
   one-liners may use lowercase naturally without forced memes or hashtag spam.
3. **Zero Punching Down:** Never mock junior developers, contributors, user bug
   reports, or specific maintainers. Direct self-deprecating humor at your own
   bugs, abstractions, or over-engineered scripts.
4. **Zero Fabricated Experiences:** Never invent fake outages, fake customer
   quotes, fake production incidents, or fictional benchmark numbers for comedy.

## Evidence-Backed Technical Storytelling

When turning a real commit, PR, or release into a short story or thread:

1. **Start with the Concrete Symptom:** Show the exact failure mode, profiler
   line, or diff that triggered the work.
2. **Explain the Tradeoff Honestly:** Share what was tried, what failed, and
   what still has rough edges instead of pretending everything worked on the
   first commit.
3. **Cite the Artifact:** Link or reference the real public commit SHA, PR, file
   path, or benchmark JSON (`schemas/growth-opportunity.schema.json`).

## Mandatory Editorial Gates

Before queuing any humor or storytelling draft:

1. Run `social_studio.py lint-copy --brand <path-to-brand.yaml>` to enforce
   zero Unicode em-dashes, zero `--` substitutes, zero generic AI hype, and
   grounded quantitative claims.
2. Run `social_studio.py check-duplicate` against local and external scheduled
   queues so the same joke or release story is never double-posted.
3. Submit through Review Inbox (`schemas/attention.schema.json`) for final human
   approval.
