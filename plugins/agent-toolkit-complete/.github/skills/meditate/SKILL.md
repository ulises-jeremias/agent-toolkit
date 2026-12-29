---
name: meditate
description: "Periodic Curator Gate skill that audits accumulated memory notes, AGENTS.md learned facts, and SKILL.md files for drift, staleness, contradictions, or bloat. Requires a base_hash precondition before proposing edits, gates skill promotions on veasel eval score (pass@k and pass^k), and never silently overwrites human-authored rules."
origin:
  type: first-party
metadata:
  author: ulises-jeremias
  version: 1.0.0
  domain: core
  tags: curate, meditate, curator-gate, base-hash, memory-audit, eval-gated, skill-refinement
tools:
- universal
- claude-code
- cursor
- opencode
- copilot-cli
- windsurf
- pi
triggers:
- meditate
- curator gate
- audit memories
- prune stale rules
- consolidate learnings
- refine skill
- memory hygiene
requires: []
produces:
- curation audit report
- base_hash-guarded patch proposal
- eval comparison scorecard
compatibility: Portable across Claude Code, Codex, Cursor, OpenCode, Gemini CLI, GitHub Copilot, Windsurf, Pi, and Veasel. Pairs with core/reflect, core/workspace-knowledge-sync, and quality/evals.
inspired_by:
- repository: poteto/noodle
  path: skills/meditate
  ref: main
  note: Periodic Curator Gate over accumulated learnings and skills with base_hash optimistic concurrency and eval-gated promotion
---

# Meditate (Curator Gate)

Audit accumulated memory notes, `AGENTS.md` learned sections, and `SKILL.md` files for drift, staleness, contradictions, and bloat. Enforce a strict Curator Gate: every proposed write carries a verified `base_hash` precondition, every `SKILL.md` promotion is gated on `veasel eval score` (`pass@k` and `pass^k`), and human-authored rules are never silently overwritten.

## When to use

- Periodically after a batch of `core/reflect` sessions (`## Structured Findings`) accumulate.
- After major refactors, CLI surface changes, or file removals that may invalidate stored memories or skill instructions.
- When `AGENTS.md` learned sections approach the 12-bullet cap or skills show trigger overlap, contradictions, or token bloat.
- Before promoting any `target: skill-proposal` finding into a `SKILL.md` file.

## Curator Gate invariants

1. **Live-repo verification first.** Check every memory entry and skill instruction against the current repository files, schemas, and commands. Do not trust old notes when the code disagrees.
2. **Mandatory `base_hash` precondition.** Before proposing or applying any edit to a memory file, `AGENTS.md`, or `SKILL.md`, compute and record the exact SHA-256 `base_hash` of the current file or memory snapshot. Re-verify the hash immediately before applying any change; if it changed concurrently, abort and re-audit.
3. **Human-rule sanctity.** Never silently overwrite, delete, or reword human-authored sections of `AGENTS.md`, ADRs, or repository policies. Only consolidate explicitly learned stores (Veasel `project_memories`, `## Learned User Preferences`, `## Learned Workspace Facts`, or `knowledge/`). Surface any conflict with human-authored rules as `escalate-human`.
4. **Eval-gated skill promotion.** Never promote a `SKILL.md` edit on intuition alone. Benchmark baseline vs candidate with `veasel eval score` (or `python3 scripts/eval-runner.py score` and `compare`) and require non-regression on `pass@k` and `pass^k`, plus trigger precision/recall when frontmatter changes.
5. **Secret scrubbing.** If an audit discovers leaked tokens, credentials, or private URLs in any memory store, flag for immediate removal and never copy them into reports.

## Workflow

### Step 1: Inventory and snapshot `base_hash`

Collect the targets in scope:
- Recent `## Structured Findings` entries from `core/reflect`
- Veasel `project_memories` entries (when running inside Veasel)
- `AGENTS.md` learned sections and `knowledge/` notes
- Candidate `SKILL.md` files referenced by `skill-proposal` findings or affected by recent refactors

Record exact SHA-256 preconditions before proposing any edit:

```sh
sha256sum AGENTS.md skills/<domain>/<skill>/SKILL.md
```

For database-backed stores such as Veasel `project_memories`, record the content digest or row version returned by the memory read API as `base_hash`.

### Step 2: Audit for four failure modes

Inspect every item against live code and classify findings:

| Failure mode | Detection signal | Required action |
| --- | --- | --- |
| `stale` | References deleted files, removed CLI flags, or obsolete architecture | `prune` (learned store) or `propose-skill-update` |
| `contradicted` | Conflicts with current code, schema, or another rule | Cite both sources; `escalate-human` if a human rule is involved |
| `duplicate` | Semantically repeats an existing rule or memory | `merge` into one concise entry preserving strongest citation |
| `bloated` | Exceeds `AGENTS.md` 12-bullet learned cap or `SKILL.md` line/token budget | `merge` or trim low-signal prose without losing invariants |

### Step 3: Draft `base_hash`-guarded proposals

For every proposed mutation, emit an explicit proposal record:

```yaml
target: skills/core/work/SKILL.md
base_hash: sha256:<64-hex-chars>
action: propose-skill-update # keep | merge | prune | propose-skill-update | escalate-human
reason: "<concise evidence-backed justification>"
evidence:
  - "<file:line or commit SHA>"
human_approval_required: true
eval_gate: required # required | not-applicable | unverified-eval
```

Verify `base_hash` matches the target on disk right before applying any approved edit. If the digest differs, stop and re-run Step 1.

### Step 4: Run the eval gate before promoting skill edits

Before promoting any `SKILL.md` edit, run the relevant eval suite (`schemas/eval-suite.schema.json`) on both baseline and candidate versions using `quality/evals`:

```sh
# Native Veasel scoring over ATIF-v1.8 trace directories
veasel eval score runs/baseline/ --suite evals/<suite>.json --k 3 --min-pass-pow-k 0.9
veasel eval score runs/candidate/ --suite evals/<suite>.json --k 3 --min-pass-pow-k 0.9

# Portable comparison when running outside Veasel
python3 scripts/eval-runner.py compare \
  --baseline out/baseline-score.json \
  --candidate out/candidate-score.json
```

If frontmatter `name`, `description`, or `triggers` changed, also run trigger-routing evaluation (`python3 scripts/eval-runner.py trigger-eval ...`).

Promotion rules:
- **Promote** only when `candidate.pass_at_k >= baseline.pass_at_k`, `candidate.pass_pow_k >= baseline.pass_pow_k`, and no regression cases fail.
- **Block** promotion if either metric regresses or if no eval suite was run (mark status `unverified-eval` and present as a human-reviewed draft only).

### Step 5: Emit the Curation Report

Summarize all audited items in a compact table so a human reviewer can inspect every decision:

| Target | `base_hash` (prefix) | Status | Action | Evidence | Eval Gate | Human Approval |
| --- | --- | --- | --- | --- | --- | --- |
| `AGENTS.md` (learned) | `a1b2c3d4...` | duplicate | `merge` | `AGENTS.md:84-91` | n/a | optional (learned section) |
| `skills/core/work/SKILL.md` | `9f8e7d6c...` | stale | `propose-skill-update` | `docs/ARCHITECTURE.md:1-12` | `pass@3=1.0, pass^3=1.0` | required |

## Hard rules

- Never apply or propose an edit without recording and verifying `base_hash`.
- Never silently overwrite, delete, or reword human-authored rules in `AGENTS.md`, ADRs, or repo docs.
- Never promote a `SKILL.md` refinement without passing `veasel eval score` (or `scripts/eval-runner.py compare`) evidence showing no regression on `pass@k` and `pass^k`.
- Never fabricate file citations, hashes, or eval scores; mark unrun evals explicitly as `unverified-eval`.
- Never leave discovered secrets in memory stores or copy them into curation reports.
