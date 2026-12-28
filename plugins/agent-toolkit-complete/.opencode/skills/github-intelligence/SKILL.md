---
name: github-intelligence
description: Discover publishable OSS milestones from allowlisted public GitHub repositories including releases, merged PRs, commits, benchmarks, and contributor activity with fail-closed source filtering and strict URL and commit SHA provenance. Use when scanning public repos for release notes, technical highlights, or growth opportunities.
origin:
  type: first-party
requires:
  - gh
triggers:
  - github intelligence
  - oss release discovery
  - collect github events
  - public repo highlights
  - scan repo milestones
---

# GitHub Intelligence (Fail-Closed Public Discovery)

Discover verifiable OSS milestones across explicitly allowlisted public GitHub
repositories without ever touching private, client, or unlisted repositories.

## Fail-Closed Source Boundary

1. **Allowlist First, Network Second:** Every candidate `<owner>/<repo>` must
   pass `social_studio.py filter-sources` against `public_source_allowlist`
   before any `gh api` call is constructed or executed.
2. **Hard-Denied Patterns:** Repositories matching `.audit-private`,
   `private/`, `client/`, or any brand-configured `blocked_patterns` are
   rejected unconditionally, even if passed explicitly on the CLI.
3. **Unlisted Repositories Denied:** Any repository not listed in
   `public_source_allowlist.repositories` is rejected fail-closed.

## Event Collection Workflow

Run the deterministic collector (supports `--fixture-json` for offline tests or
read-only `gh api` calls for live public repos):

```bash
python3 skills/social/social-studio/scripts/social_studio.py collect-github-events \
  --brand <path-to-brand.yaml> \
  --repos owner/repo-a,owner/repo-b \
  --json
```

For each discovered event (release tag, merged pull request, notable commit,
benchmark update, or contributor milestone):

1. Capture canonical `growth-opportunity` JSON conforming to
   `schemas/growth-opportunity.schema.json`.
2. Attach verifiable evidence items (`url`, `commit_sha`, `artifact_ref`,
   `verified_at`) directly from GitHub API responses or fixture records. Never
   invent commit SHAs, PR numbers, or benchmark deltas.
3. Run `social_studio.py validate-opportunity` against the active brand profile
   before passing any opportunity to drafting or the Review Inbox.

## Evidence Provenance Rules

- Quantitative claims (latency, throughput, speedup multipliers, binary size,
  star counts) require an explicit citation URL, 7 to 40 character commit SHA,
  PR number, or repo-relative benchmark artifact reference.
- If a repository has no new public events in the requested window, report an
  empty opportunity list honestly instead of padding with generic commentary.
