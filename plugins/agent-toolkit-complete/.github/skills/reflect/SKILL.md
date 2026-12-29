---
name: reflect
description: "Post-task reflection skill that distills verified engineering lessons, pitfalls, and invariants into a strict ## Structured Findings wrapper with file and SHA citations, zero fabricated claims, and zero secrets, ready for Veasel project_memories or AGENTS.md sync."
origin:
  type: first-party
metadata:
  author: ulises-jeremias
  version: 1.0.0
  domain: core
  tags: reflection, learning-loop, structured-findings, project-memories, agents-md
tools:
- universal
- claude-code
- cursor
- opencode
- copilot-cli
- windsurf
- pi
triggers:
- reflect
- post-task reflection
- structured findings
- capture lessons
- session retrospective
- record pitfalls
- learning loop
requires: []
produces:
- structured-findings markdown
- project memory candidates
- skill improvement proposals
compatibility: Portable across Claude Code, Codex, Cursor, OpenCode, Gemini CLI, GitHub Copilot, Windsurf, Pi, and Veasel. Feeds core/workspace-knowledge-sync and core/meditate.
inspired_by:
- repository: poteto/noodle
  path: skills/reflect
  ref: main
  note: Active learning loop with strict ## Structured Findings output wrapper feeding downstream memory curation
---

# Reflect

Distill verified engineering lessons, pitfalls, and invariants from a completed task into a deterministic `## Structured Findings` section. Outputs feed Veasel `project_memories`, `AGENTS.md` learned sections (via `core/workspace-knowledge-sync`), and periodic curation (via `core/meditate`).

## When to use

- After finishing a non-trivial bug fix, feature, refactor, incident RCA, or PR review.
- After discovering a subtle repository invariant, build ordering requirement, or recurring failure mode.
- After an eval run or cross-vendor review surfaces a gap in an existing skill or instruction.

Skip reflection for trivial one-line edits that produced no reusable insight.

## Evidence and safety contract

1. **Cite concrete evidence for every finding.** Each entry must reference at least one verifiable artifact: repo-relative `file:line`, commit SHA (7 to 40 hex chars), issue or PR number, or exact command plus exit code observed in the session.
2. **Zero fabricated claims.** Never extrapolate, invent root causes, or claim a check passed unless you directly read the file or ran the command. Keep unverified hypotheses out of `## Structured Findings`.
3. **Zero secrets or private payloads.** Never record API keys, tokens, credentials, cookies, private URLs, or personal data.
4. **High signal only.** Omit routine git commands, obvious language facts, and one-off typos. Record only durable lessons that prevent future bugs, wasted cycles, or policy drift.
5. **No silent skill or rule mutations.** During `reflect`, capture skill improvement ideas as proposals (`target: skill-proposal`) rather than editing `SKILL.md` files or human-authored `AGENTS.md` sections directly. Route curation and eval-gated skill edits through `core/meditate`.

## Mandatory output format

Always emit the exact level-2 heading `## Structured Findings` so downstream parsers (Veasel `project_memories` ingestion, `core/meditate`, or CI scripts) can extract entries reliably.

When durable findings exist, list each item with the canonical fields below:

```markdown
## Structured Findings

- id: <kebab-case-slug>
  category: invariant | pitfall | workflow | architecture | tooling | skill-gap
  scope: <repo-relative path, glob, or skill id>
  severity: high | medium | low
  evidence: <file:line, commit SHA, PR/issue ref, or command + exit code>
  lesson: <1 to 2 concise sentences stating the rule or pitfall and how to handle it>
  target: project_memories | AGENTS.md | skill-proposal | none
```

When a session produced no durable, evidence-backed findings, emit:

```markdown
## Structured Findings

No durable findings.
```

Never pad an empty reflection with generic advice.

## Procedure

1. **Inspect session evidence.** Review `git status`, `git diff`, recent commits (`git log --oneline -n 5`), executed test or validator logs, and review comments from the session.
2. **Extract candidate lessons.** Identify invariants, sharp edges, ordering constraints, or missing skill guidance that would have saved time or prevented an error if known beforehand.
3. **Verify each citation.** Confirm every referenced file path, symbol, flag, and SHA actually exists in the workspace or git history. Drop any item that cannot be cited.
4. **Scrub for secrets and noise.** Remove tokens, hostnames, transient branch names, and single-use details.
5. **Emit `## Structured Findings`.** Keep each lesson crisp and self-contained.
6. **Route accepted targets:**
   - `project_memories`: leave in the `## Structured Findings` block for Veasel `project_memories` ingestion or store via the active memory tool.
   - `AGENTS.md`: delegate durable user preferences and stable workspace facts to `core/workspace-knowledge-sync` (plain bullets only, max 12 bullets per learned section).
   - `skill-proposal`: hand off to `core/meditate` for `base_hash` verification and eval-gated promotion via `veasel eval score`.

## Example

```markdown
## Structured Findings

- id: embedded-bundle-tracks-git-index
  category: pitfall
  scope: scripts/generate-embedded-data.vsh
  severity: high
  evidence: scripts/generate-embedded-data.vsh:11-15
  lesson: generate-embedded-data.vsh enumerates assets with `git ls-files`, so newly created skills or plugins must be staged with `git add` before regenerating embedded_data.bundle.gz.
  target: project_memories

- id: frontmatter-schema-forbids-unknown-keys
  category: invariant
  scope: schemas/skill-md-frontmatter.schema.json
  severity: medium
  evidence: schemas/skill-md-frontmatter.schema.json:8-10
  lesson: SKILL.md frontmatter enforces `additionalProperties: false`, so top-level keys outside the schema fail validation; keep extra string pairs under `metadata`.
  target: AGENTS.md
```

## Hard rules

- Never emit a finding without verifiable session evidence.
- Never include secrets, tokens, or unredacted sensitive data.
- Never pad `## Structured Findings` when there are no reusable lessons.
- Never silently rewrite human-authored rules or `SKILL.md` files during reflection; escalate edits to `core/meditate`.
