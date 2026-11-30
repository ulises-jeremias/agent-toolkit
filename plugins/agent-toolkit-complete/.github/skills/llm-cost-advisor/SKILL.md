---
name: llm-cost-advisor
description: WHAT - Recommend the most cost-effective LLM tier, provider, and thinking effort for a task type. Pairs available subscriptions and local models with agent-toolkit devcompanion llm-status.
origin:
  type: first-party
metadata:
  author: ulises-jeremias
  version: '2.0'
  tags:
  - llm
  - cost
  - provider
  - optimization
  - routing
---
# LLM Cost Advisor (WHAT)

Recommend the right model tier, provider, and thinking effort for the task at hand, balancing quality, subscription quota preservation, and privacy.

## When to use

- User asks "which model or thinking effort should I use for X?"
- Before scheduling recurring loops (`oss-daily-briefing`, `pr-babysitter`, `ci-sweeper`)
- When frontier subscription quota is draining too quickly on routine coding
- When choosing between local or free models and paid subscriptions for sensitive or high-volume work

## Out of scope

- Does NOT configure credentials or API keys (managed via local tool auth and env files)
- Does NOT run LLM calls directly (it advises; the runner executes)

## Workflow

**Step 1: Check available providers and active LLM policy:**

```bash
agent-toolkit devcompanion llm-status
```

**Step 2: Classify the task into a portable tier and thinking effort:**

| Task type | Tier | Thinking effort | Recommended options | Why |
|-----------|------|-----------------|---------------------|-----|
| Docs lookup, log parsing, labeling, L1 loops | `economy` | `low` | `nvidia/z-ai/glm-5.3-flash`, `claude-haiku-5.5`, `gpt-5.6-luna`, `gemini-3.8-flash`, `muse-ember-1.0` | High volume, low stakes, preserves frontier quota |
| Daily coding, bug fixes, tests, refactoring, L2/L3 loops | `coder` | `medium` | `claude-sonnet-5.5`, `gpt-6-luna`, `opencode-go/gpt-6-luna`, `opencode-go/kimi-k3.1-pro`, `gemini-4-hydrogen`, `muse-spark-1.3` | Strong coding throughput without spending orchestrator quota |
| Architecture, planning, security review, hard debugging, cross-vendor final review | `orchestrator` | `high` (`xhigh` only on escalation) | `claude-opus-5.5`, `gemini-4-neon`, `gpt-6.2-sol`, `gpt-6.1-terra`, `muse-wonder-full-1.0` | High-stakes reasoning where mistakes compound |
| Visual QA, multimodal inspection, UI/UX flows | `creative` | `medium` | `gemini-4-hydrogen`, `gemini-4-neon`, `claude-sonnet-5.5`, plus local GPU tools | Multimodal accuracy without frontier waste |
| Confidential or air-gapped repositories | `private` | `medium` | Local Ollama (`qwen3:8b` or larger) or client-approved provider only | Zero third-party data egress |

**Step 3: Apply cross-vendor review and quota rules:**

- Never spend `claude-opus-5.5`, `gemini-4-neon`, or `gpt-6.2-sol` on routine code generation or L1 observation sweeps.
- Pair `coder` authors with an independent cross-vendor `orchestrator` reviewer (for example, Claude author -> Codex or Gemini reviewer; Codex or OpenCode Go author -> Claude or Gemini reviewer).
- Prefer free or subscription-pooled runners (`nvidia/*`, `opencode-go/*`, `muse-spark-1.3`) for scheduled background loops.
- Reference `docs/MODEL_ROUTING.md` for full per-CLI effort flags (`--effort`, `-c model_reasoning_effort=...`, `#variant`, `--reasoning-effort`).

**Step 4: Recommend with concrete commands:**

Example:

```bash
# L1 observation loop (low effort, free/economy model)
agent-toolkit loop run oss-daily-briefing --runner opencode --model nvidia/z-ai/glm-5.3-flash --effort low

# L3 autonomous maintenance loop (medium effort, pooled coder model)
agent-toolkit loop run oss-pr-monitor --runner opencode --model opencode-go/gpt-6-luna --effort medium
```

## Budget gate reminder

For scheduled loops and background jobs, keep hard limits enabled in `loop.yaml` (`budget.max_tokens`, `budget.max_runs_per_day`, `budget.max_wall_seconds`) and job specs:

```json
"limits": {
  "timeout_sec": 300,
  "max_cost_usd": 0.50
}
```

## Anti-patterns

- Do not recommend cloud providers outside the allowlist for confidential client repos
- Do not spend top orchestrator models at `high` or `xhigh` effort on routine code edits or L1 loops
- Do not use `economy` / `low` models for unattended L3 merges without an independent verifier
- Do not skip `agent-toolkit devcompanion llm-status` before recommending a provider
