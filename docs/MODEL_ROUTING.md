# Model Routing and Thinking Effort

Agent Toolkit separates model selection from individual skills and workflows so teams can match task complexity to the right capability tier and reasoning budget across supported coding tools.

## Core Policy

1. **Match model tier to task complexity.** Do not spend top frontier orchestrator quota on routine code generation, test scaffolding, or scheduled L1 observation loops.
2. **Set explicit thinking effort.** Pair every tier with an explicit reasoning budget (`low`, `medium`, `high`, or `xhigh`) so default runs stay fast and economical while hard architecture or debugging escalates cleanly.
3. **Review across vendors.** When reviewing high-risk or architecture-level changes, use a different model family than the author (`implementer != reviewer != verifier`).
4. **Respect engagement boundaries.** Client packs and strict provider allowlists (`agent-toolkit devcompanion llm-status`) always take precedence over generic defaults.

## Model Tiers

| Tier | Default Effort | Intended Work | Example Models |
| :--- | :--- | :--- | :--- |
| `economy` | `low` | Triage, log parsing, docs lookup, changelog drafting, L1/L2 sweeps | `claude-haiku-5.5`, `gpt-5.6-luna`, `gemini-3.8-flash`, `nvidia/z-ai/glm-5.3-flash`, `nvidia/nvidia/nemotron-3.5-lightning-30b-a3b`, `mai-code-2-flash`, `muse-ember-1.0` |
| `coder` | `medium` | Daily feature implementation, bug fixes, tests, refactoring, L3 loops | `claude-sonnet-5.5`, `gpt-6-luna`, `gpt-5.3-codex`, `gemini-4-hydrogen`, `opencode-go/gpt-6-luna`, `opencode-go/kimi-k3.1-pro`, `opencode-go/deepseek-v4-pro`, `muse-spark-1.3`, `muse-wonder-1.0` |
| `orchestrator` | `high` (escalate `xhigh` only when stuck) | Architecture, planning, security audits, hard root-cause debugging, cross-vendor final review | `claude-opus-5.5`, `gemini-4-neon`, `gemini-4-carbon`, `gpt-6.2-sol`, `gpt-6.2-astra`, `gpt-6.1-terra`, `muse-wonder-full-1.0` |
| `creative` | `medium` | Visual QA, multimodal frame inspection, UI/UX flows, audiovisual production | `gemini-4-hydrogen`, `gemini-4-neon`, `claude-sonnet-5.5`, plus local GPU tools |

## Thinking Effort Levels

| Level | When to Use |
| :--- | :--- |
| `low` | Read-only triage, summarization, formatting, codebase exploration, and scheduled L1 loops. |
| `medium` | Standard implementation, unit/integration tests, refactors, visual QA, and L2/L3 loops. |
| `high` | System architecture, threat modeling, security reviews, multi-repo planning, and cross-vendor audits. |
| `xhigh` / `max` | Escalation only for deeply entangled bugs, race conditions, or high-stakes migrations after `high` stalls. |

## Per-Runner CLI Flags and Config Keys

| Tool | Model Flag / Config | Effort Flag / Config | Notes |
| :--- | :--- | :--- | :--- |
| Claude Code (`claude`) | `--model sonnet\|opus\|haiku` (`~/.claude/settings.json` `model`) | `--effort low\|medium\|high\|xhigh\|max` (`effortLevel`) | Default to `sonnet` + `medium`; assign `opus` only to `architect`, `planner`, and `security-reviewer`. |
| Codex CLI (`codex`) | `--model <id>` (`~/.codex/config.toml` `model`) | `-c model_reasoning_effort=<level>` (`model_reasoning_effort`) | Default to `gpt-6-luna` + `medium`; use `-p <name>` overlays (`~/.codex/<name>.config.toml`) for `orchestrate`, `deep`, `review`, `fast`. |
| OpenCode (`opencode`) | `--model provider/model#variant` (`~/.config/opencode/opencode.json`) | `#variant` suffix (`low\|medium\|high\|xhigh\|max`) | Route `explore`/`title`/`summary`/`compaction` to free or economy models `#low`, `build` to `#medium`, and `plan`/`architect` to `#high`. |
| GitHub Copilot (`copilot`) | `--model <id>` (`copilot config model`) | `--reasoning-effort <level>` (`effortLevel`, `planEffortLevel`) | Keep `autoTier=balance`, daily `model=gpt-6-luna` (`medium`), and `planModel=claude-sonnet-5.5` (`high`). |
| Muse Code (`muse`) | `--model <id>` (`~/.config/muse/settings.json` `model`) | `--reasoning-effort <level>` (`reasoning_effort`, `model_reasoning_efforts`) | Default `medium`; keep `muse-ember-1.0` at `low`, `muse-spark-1.3` / `muse-wonder-1.0` at `medium`, and `muse-wonder-full-1.0` at `high`. |
| Cursor CLI (`agent`) | `--model <id>` (inline `[effort=<level>]`) | Inline bracket modifier on `--model` | Prefer first-party pool for routine coding; reserve third-party frontier pool for Plan mode and architecture. |
| Antigravity (`agy`) | `--model <name>` (`~/.gemini/antigravity-cli/settings.json`) | `--effort low\|medium\|high\|xhigh\|max` | Run top model at `high` as coordinator and delegate subagent tasks to `flash` / `medium`. |
| Veasel Code (`veasel`) | `veasel config model set --provider <id> --model <id>` | Managed per profile / downstream runner | Shares canonical MCPs, skills, and agents with Agent Toolkit. |

## Loop Routing and Precedence

Loops declare optional `model_tier` (`economy`, `coder`, `orchestrator`, `creative`), `runner`, `model`, and `effort` defaults in `loops/*/loop.yaml` (validated by `schemas/loop.schema.json`) or `WORKFLOW.md` front matter (`schemas/workflow.schema.json`). The V loop runner resolves category tiers programmatically (`modules/agent_toolkit_core/model_routing.v`) honoring workspace `config/model-routing.yaml` and built-in category defaults. Settings follow the canonical precedence contract in [env-precedence.md](compatibility/env-precedence.md):

```text
CLI flags (--runner, --model, --model-tier, --effort)
  > Environment variables (AGENT_TOOLKIT_LOOP_RUNNER, AGENT_TOOLKIT_LOOP_MODEL, AGENT_TOOLKIT_MODEL_TIER, AGENT_TOOLKIT_LOOP_EFFORT)
  > loop.yaml / WORKFLOW.md defaults (runner, model, model_tier, effort)
  > Workspace config/model-routing.yaml (loops.assignments -> tiers.<category> -> loops.tier_defaults)
  > Built-in category defaults (economy/coder/orchestrator/creative -> runner model + effort)
```

Recommended loop effort defaults:

- **L1 observation loops** (`changelog-drafter`, `daily-triage`, `issue-triage`, `oss-daily-briefing`, `oss-triage`): `effort: low`.
- **L2 maintenance and cleanup loops** (`post-merge-cleanup` -> `low`; `ci-sweeper`, `dep-sweeper`, `pr-babysitter` -> `medium`).
- **L3 autonomous loops** (`oss-pr-monitor`): `effort: medium` plus an independent verifier.

## Agent Frontmatter Metadata

Every canonical agent in `agents/*/AGENT.md` declares optional `model_tier` (`economy`, `coder`, `orchestrator`, `creative`) and `effort` (`low`, `medium`, `high`, `xhigh`) fields validated by `schemas/agent-frontmatter.schema.json`. Consumers and workspace overlays map those portable tiers to their active subscriptions without hardcoding vendor lock-in inside agent definitions.

## Cross-Vendor Review Pairings

- **Author on Claude (`sonnet`)**: review with Codex (`gpt-6.1-terra` / `gpt-6.2-sol` at `high`) or Gemini (`gemini-4-neon` at `high`).
- **Author on Codex or OpenCode Go (`gpt-6-luna`, `kimi-k3.1-pro`, `deepseek-v4-pro`)**: review with Claude (`claude-sonnet-5.5` or `claude-opus-5.5` at `high`) or Gemini (`gemini-4-neon` at `high`).
- **Author on Gemini (`gemini-4-hydrogen`)**: review with Claude (`claude-sonnet-5.5` at `high`) or Codex (`gpt-6.1-terra` at `high`).
