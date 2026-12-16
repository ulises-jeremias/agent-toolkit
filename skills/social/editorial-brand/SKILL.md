---
name: editorial-brand
description: Enforce personal brand voice, natural technical conciseness, zero generic AI hype, zero em dashes, artifact-grounded claims, bilingual EN/ES adaptation, and local feedback learning. Use when drafting, reviewing, or linting any personal social copy.
origin:
  type: first-party
triggers:
  - editorial brand
  - brand voice
  - lint social copy
  - check em dash
  - review social draft
---

# Editorial Brand & Anti-Slop Linter

Every personal post must read like a thoughtful engineer sharing real work —
concise, direct, and grounded in verifiable repository artifacts.

## Non-Negotiable Copy Rules

1. **Zero Em Dashes:** Both Unicode `—` and double-hyphen `--` em-dash
   substitutes are forbidden in personal social copy. Use commas, periods,
   colons, or parentheses instead.
2. **Zero Generic AI Hype:** Reject cliché phrases (`delve`, `game-changer`,
   `revolutionize`, `tapestry`, `unlock the power`, `seamless`, `cutting-edge`,
   `testament to`, `next-generation`, `paradigm shift`).
3. **Artifact-Grounded Claims:** Every technical or benchmark claim must cite
   a real, verified public artifact (repository file, commit SHA, PR URL,
   release tag, test output, or benchmark report). Never invent numbers.
4. **Bilingual Adaptation (`en` / `es`):** Use English for international
   developer/OSS audiences and natural Rioplatense/LatAm Spanish (`es-AR`/`es-419`)
   when speaking to Argentina/Latin America communities.
5. **Local Feedback Learning:** Record operator edits and rejections in the
   brand profile's `feedback_log[]` (`schemas/social-brand.schema.json`) so
   future drafts adapt without silent voice drift.

## Deterministic Verification

Run the editorial linter before saving or queuing any draft:

```bash
python3 skills/social/social-studio/scripts/social_studio.py lint-copy \
  --file draft.txt --brand ~/.ai-workspace/brands/ulises.yaml --citation <ref>
```

Pair with `quality/unslop` when reviewing longer-form prose or launch announcements.
