# Agent Evals Platform

Agent Toolkit and Veasel Code share one portable evaluation standard so prompts, skills, loops, and coding runtimes are measured with reproducible evidence rather than intuition.

## Architecture and ownership

| Layer | Owner | Responsibility |
| --- | --- | --- |
| Portable contract | `ulises-jeremias/agent-toolkit` (`schemas/eval-suite.schema.json`) | Declarative schema for `capability`, `regression`, and `trigger` suites plus deterministic, trajectory, and cross-vendor rubric graders |
| Portable workflow and runner | `ulises-jeremias/agent-toolkit` (`skills/quality/evals/SKILL.md`, `scripts/eval-runner.py`, `scripts/run-blinded-eval.py`) | Harness-neutral skill, schema validation, ATIF/JSONL trajectory grading, skill trigger precision/recall evals, unbiased `pass@k`/`pass^k` scoring, baseline regression comparison, and blinded A/B judging |
| Native runtime CLI | `veasel-labs/veasel` (`veasel eval`) | Zero-dependency V CLI that inspects, grades, and scores `ATIF-v1.8` trajectories emitted by `veasel run` using the same portable contract |
| Public honesty dashboard | `veasel-labs/website` (`/evals`) | Publishes verified traces, methodology, and real matched-pair outcomes without inventing scores |

## Suite types and lifecycle

1. **Capability evals (`suite_type: capability`)**: Hard tasks starting at low pass rates. Measure progress with `pass@k` while iterating. Once a case consistently clears `promote_pass_pow_k` (for example `pass^3 >= 0.90`), graduate it into a regression suite.
2. **Regression evals (`suite_type: regression`)**: Fast CI gates targeting near-100% reliability (`pass^k`). Block prompt, tool, or model-routing changes that break previously solved tasks.
3. **Trigger evals (`suite_type: trigger`)**: Measure precision, recall, and F1 of progressive-disclosure skill discovery from `skills/**/SKILL.md` metadata, catching overlapping or confusing descriptions before shipping new skills.

## Metrics: `pass@k` vs `pass^k`

Given `n` independent trials with `c` passing trials (`n >= k >= 1`):

- **Unbiased `pass@k`**: `1 - C(n - c, k) / C(n, k)` measures the probability that at least one of `k` attempts succeeds. Use for interactive developer assistance.
- **Consistency `pass^k`**: `(c / n)^k` measures the probability that all `k` consecutive attempts succeed. Use for unattended autonomous loops and background PR fleets.

## Three-layer graders

1. **Deterministic code and file graders (`command`, `file`)**: Run unit tests, compilers, linters, or file assertions. Zero LLM cost and fully reproducible.
2. **Trajectory graders (`trajectory`)**: Parse Veasel `ATIF-v1.8` JSON or Claude/Codex/OpenCode JSONL transcripts to verify tool ordering (`ordered_tools`), required/forbidden tools, step and token budgets, tool error limits, anti-thrashing (`max_repeat_tool_calls`), and verified test claims (`require_verified_claims`).
3. **Cross-vendor LLM rubric (`llm_rubric`)**: Enforces `judge_vendor != candidate_vendor` and pairs with [`docs/BLINDED_EVALS.md`](BLINDED_EVALS.md) for leak-checked blinded reviews and human transcript calibration.

## Quick start

```sh
# 1. Validate a portable eval suite
python3 scripts/eval-runner.py validate --suite evals/skill-triggers.yaml

# 2. Run progressive-disclosure skill trigger evals across skills/
python3 scripts/eval-runner.py trigger-eval --suite evals/skill-triggers.yaml --skills-dir skills

# 3. Grade an ATIF-v1.8 or JSONL execution trace against a regression case
python3 scripts/eval-runner.py grade-trace \
  --suite evals/trajectory-regression.yaml \
  --case safe-read-edit-test \
  --trace path/to/trace.atif.json

# 4. Score multi-trial pass@k and pass^k and check promotion gates
python3 scripts/eval-runner.py score \
  --suite evals/trajectory-regression.yaml \
  --results path/to/results.json \
  --k 3

# 5. Compare candidate scorecard against baseline for regressions
python3 scripts/eval-runner.py compare \
  --baseline baseline-score.json \
  --candidate candidate-score.json
```

See [`docs/BLINDED_EVALS.md`](BLINDED_EVALS.md) for blinded cross-vendor A/B comparisons and Goal v1 candidate-SHA-bound evidence receipts.
