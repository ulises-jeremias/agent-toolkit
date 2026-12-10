---
name: evals
description: Design, author, run, and grade AI agent evaluations using declarative eval suites, pass@k and pass^k reliability metrics, three-layer graders (code, trajectory, cross-vendor judge), and skill trigger-routing tests.
origin:
  type: first-party
metadata:
  author: ulises-jeremias
  version: "1.0.0"
  domain: quality
  tags:
    - evals
    - benchmarks
    - trajectory
    - pass-at-k
    - pass-pow-k
    - atif
    - trigger-eval
    - verification
tools:
  - universal
  - claude-code
  - cursor
  - opencode
  - copilot-cli
  - windsurf
  - pi
triggers:
  - evals
  - agent eval
  - create eval suite
  - evaluation-driven development
  - pass@k
  - pass^k
  - trajectory grading
  - skill trigger eval
  - regression eval
  - capability eval
requires:
  - python3
produces:
  - eval-suite manifest
  - trajectory grade report
  - pass@k and pass^k scorecard
  - skill trigger precision/recall report
compatibility: Portable across Claude Code, Codex, Cursor, OpenCode, Gemini CLI, GitHub Copilot, Muse Code, and Veasel. Shares schemas/eval-suite.schema.json with native veasel eval and scripts/eval-runner.py.
---

# Agent Evals (Evaluation-Driven Development)

Design, execute, and gate AI agent evaluations with reproducible metrics instead of intuition or one-off spot checks.

## When to use

- You are adding or changing a skill, agent prompt, loop, tool schema, or model-routing rule and need proof it improved behavior without regressions.
- You want to measure autonomous reliability across multiple trials (`pass^k`) before promoting a workflow to unattended execution.
- You need to verify that progressive-disclosure skill descriptions route cleanly without trigger confusion across overlapping skills.
- You want deterministic CI gates over Veasel ATIF-v1.8 traces or Claude, Codex, and OpenCode JSONL transcripts.

## Core concepts

### 1. Three suite types

Every eval suite declares `suite_type` in `schemas/eval-suite.schema.json`:

| Suite type | Purpose | Target pass rate | CI role |
| --- | --- | --- | --- |
| `capability` | Frontier tasks measuring what an agent can newly solve | Low to rising | Exploration and roadmap tracking; promote to `regression` once saturated |
| `regression` | Proven behaviors that must not break when prompts, tools, or models change | Near 100% | Blocking CI gate |
| `trigger` | Progressive-disclosure routing accuracy across skill metadata | Precision/Recall >= 0.85 | Guards against trigger confusion and dead skills |

### 2. Non-determinism metrics: `pass@k` vs `pass^k`

Single-run pass rates hide flakiness. Run `n` independent trials (`n >= k`) per case and track both:

- **`pass@k`** (`1 - C(n - c, k) / C(n, k)`): probability that at least 1 of `k` trials succeeds. Best for interactive coding where a human inspects or retries.
- **`pass^k`** (`(c / n)^k`): probability that all `k` consecutive trials succeed. Mandatory for unattended autonomous loops and PR pipelines, where a 75% per-trial pass rate drops to 42% at `pass^3` and 24% at `pass^5`.

Promote a `capability` case into the `regression` suite only when it clears `promote_pass_pow_k` (default `0.90` at `k >= 3`) on real or hermetic runs.

### 3. Three-layer grader stack

Grade both **outcomes** and **trajectories** using the cheapest reliable layer first:

1. **Deterministic code and file graders (`command`, `file`)**: unit tests, build or typecheck exit codes, file existence, and exact content or regex checks. Fast, objective, zero token cost.
2. **Trajectory and tool-call graders (`trajectory`)**: inspect `ATIF-v1.8` traces (Veasel) or JSONL transcripts (Claude, Codex, OpenCode) for required tool sequences (`ordered_tools`), forbidden tools, tool error counts, anti-thrashing (`max_repeat_tool_calls`), step or token ceilings, and verified test claims (`require_verified_claims`).
3. **Cross-vendor LLM-as-a-Judge (`llm_rubric`) + human calibration**: score nuanced criteria (architecture, readability, non-slop) using a judge from a different vendor (`judge_vendor != candidate_vendor`) via `scripts/run-blinded-eval.py`. Spot-check raw transcripts regularly to calibrate the judge and catch false negatives.

## Workflow

### Step 1: Author a declarative eval suite

Create a YAML or JSON suite conforming to `schemas/eval-suite.schema.json`:

```yaml
schema_version: agent-toolkit/eval-suite@1
suite_id: my-feature-regression
name: Feature regression suite
suite_type: regression
trials: 3
evidence_mode: hermetic
thresholds:
  pass_at_k_min: 1.0
  pass_pow_k_min: 0.9
cases:
  - id: fix-parser-edge-case
    prompt: Fix empty-input panic in parser and add a unit test.
    graders:
      - type: trajectory
        require_completed: true
        ordered_tools: [read_file, edit_file, run_command]
        max_tool_errors: 0
        max_repeat_tool_calls: 2
        require_verified_claims: true
      - type: command
        command: pytest tests/test_parser.py
        expected_exit_code: 0
```

Validate the schema before running:

```sh
python3 scripts/eval-runner.py validate --suite evals/my-feature-regression.yaml
```

### Step 2: Grade transcripts or Veasel ATIF traces

Portable runner (works on Veasel `ATIF-v1.8` JSON and Claude/Codex/OpenCode JSONL):

```sh
python3 scripts/eval-runner.py grade-trace \
  --suite evals/trajectory-regression.yaml \
  --case safe-read-edit-test \
  --trace runs/trial-1.atif.json \
  --output out/trial-1.grade.json
```

Native Veasel CLI (zero Python required for ATIF-v1.8 traces):

```sh
veasel eval inspect runs/trial-1.atif.json
veasel eval grade runs/trial-1.atif.json --suite evals/trajectory-regression.json --case safe-read-edit-test
```

### Step 3: Score multi-trial `pass@k` and `pass^k` and compare baselines

```sh
# Aggregate trial results and enforce suite thresholds
python3 scripts/eval-runner.py score \
  --suite evals/trajectory-regression.yaml \
  --results out/trial-results.json \
  --k 3 \
  --output out/score.json

# Or natively inside Veasel over a directory of ATIF traces
veasel eval score runs/ --suite evals/trajectory-regression.json --k 3 --min-pass-pow-k 0.9

# Detect regressions against a prior baseline
python3 scripts/eval-runner.py compare \
  --baseline out/baseline-score.json \
  --candidate out/candidate-score.json
```

### Step 4: Run skill trigger evals

Whenever you add or edit `SKILL.md` descriptions or triggers, verify routing precision and recall:

```sh
python3 scripts/eval-runner.py trigger-eval \
  --suite evals/skill-triggers.yaml \
  --skills-dir skills
```

Fix any reported confusion pairs (where a forbidden skill outranks an expected skill) by sharpening `description` and `triggers` in frontmatter rather than stuffing generic keywords.

## Anti-gaming and evidence rules

- Never self-judge with the same vendor or model family that produced the candidate. Use `scripts/run-blinded-eval.py` for blinded A/B comparisons.
- Never upgrade `fixture` evidence to `hermetic` or `real`. Keep synthetic fixture suites explicitly tagged `evidence_mode: fixture`.
- Bind merge-gating receipts to the exact `candidate_sha` using `schemas/goal-evidence-v1.schema.json`. Any edit after grading invalidates prior pass results.
- Inspect raw transcripts for failed and borderline cases before relaxing any grader threshold.
