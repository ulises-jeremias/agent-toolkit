---
name: openspec
description: Author brownfield delta specifications (ADDED/MODIFIED/REMOVED requirements with Given/When/Then scenarios) under openspec/changes/ and run read-only /analyze spec-vs-code drift checks before merge or archive.
origin:
  type: first-party
metadata:
  author: ulises-jeremias
  version: "1.0.0"
  domain: delivery
  tags:
    - specs
    - brownfield
    - delta-spec
    - drift-check
    - analyze
    - openspec
  inspired_by:
    - repository: Fission-AI/OpenSpec
      path: src/core/templates
      ref: main
      note: Brownfield delta specs separating ADDED/MODIFIED/REMOVED requirements from canonical specs
    - repository: github/spec-kit
      path: templates/commands/analyze.md
      ref: main
      note: Read-only cross-artifact consistency and spec-vs-code drift /analyze gate
tools:
  - universal
  - claude-code
  - cursor
  - opencode
  - copilot-cli
  - windsurf
  - pi
triggers:
  - openspec
  - brownfield delta spec
  - ADDED MODIFIED REMOVED spec
  - /analyze spec drift
  - spec-vs-code drift check
requires: []
produces:
  - openspec/changes/<change-id>/proposal.md
  - openspec/changes/<change-id>/specs/<capability>/spec.md
  - openspec/changes/<change-id>/tasks.md
  - drift-analysis-report
compatibility: Portable Markdown workflow; works in any repo without requiring external openspec CLI binaries.
---

# OpenSpec — Brownfield Delta Specs & `/analyze` Drift Check

Use this skill for brownfield changes on existing codebases where writing a greenfield specification from scratch hides what changed. Separate canonical truth (`openspec/specs/`) from proposed changes (`openspec/changes/<change-id>/`), and run `/analyze` to detect spec-vs-code drift before shipping.

## Directory contract

```text
openspec/
├── specs/<capability>/spec.md          # Canonical current behavior
└── changes/<change-id>/
    ├── proposal.md                     # Why, scope, out-of-scope, risks
    ├── tasks.md                        # Checkable implementation & test tasks
    └── specs/<capability>/spec.md      # Brownfield delta: ADDED / MODIFIED / REMOVED
```

## Step 1: Author the brownfield delta spec

Before modifying existing modules:

1. Inspect existing code and any canonical `openspec/specs/<capability>/spec.md` file first. Never assume greenfield contracts.
2. Create `openspec/changes/<change-id>/proposal.md` stating the change boundary, impacted modules, and explicit non-goals.
3. Author `openspec/changes/<change-id>/specs/<capability>/spec.md` using explicit delta sections:
   - `## ADDED Requirements`: new capabilities with `### Requirement:` headings and concrete `#### Scenario:` (`GIVEN` / `WHEN` / `THEN`) assertions.
   - `## MODIFIED Requirements`: copy the full updated requirement text from canonical spec, noting exactly what behavior changed.
   - `## REMOVED Requirements`: retired behaviors with deprecation reason and migration path.
4. Keep `tasks.md` tightly bound to requirements: every task links to at least one requirement ID or scenario, and every requirement has at least one verification task.

## Step 2: Run `/analyze` drift check (read-only gate)

Run `/analyze` after drafting plans/tasks and again after implementation before marking work complete:

1. **Do not mutate files during `/analyze`.** Inspect `proposal.md`, delta `spec.md`, `tasks.md`, and all repository changes relative to the target branch merge-base: committed branch diffs (`git diff --name-only "$(git merge-base HEAD <base>)"..HEAD`), staged changes (`git diff --cached --name-only`), unstaged edits (`git diff --name-only`), and untracked files (`git ls-files --others --exclude-standard`).
2. **Check four drift classes:**
   - **Coverage gap**: requirement or scenario in `ADDED`/`MODIFIED` with no corresponding task, code change, or automated test.
   - **Undocumented scope (gold-plating)**: modified files or public functions absent from `proposal.md` or delta `spec.md`.
   - **Removed behavior left behind**: requirement listed under `REMOVED` whose code path or stale flag still executes.
   - **Contract contradiction**: mismatch across `spec.md`, `tasks.md`, schemas, or CLI/API behavior.
3. **Classify findings strictly by severity (`CRITICAL`, `HIGH`, `MEDIUM`, `LOW`)** with exact `file:line` and requirement citations.
4. **Block completion on `CRITICAL` or `HIGH` drift** until either the implementation is fixed or the delta spec/proposal is updated cleanly.

## Step 3: Archive merged deltas

Once verified and merged:
1. Fold `ADDED` and `MODIFIED` requirements into canonical `openspec/specs/<capability>/spec.md` and prune `REMOVED` entries.
2. Move `openspec/changes/<change-id>/` to `openspec/changes/archive/<YYYY-MM-DD>-<change-id>/` so active changes stay uncluttered.

## Contraindications

- Do not use for business-only product discovery (`delivery/prd`) or lightweight single-file bug notes (`delivery/bug`).
- Do not allow `/analyze` to silently rewrite code or specs during a read-only audit; surface drift findings explicitly first.
