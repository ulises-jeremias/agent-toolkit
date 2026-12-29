# Retired Loop Runners: Migration Record

**Status:** historical, not a current design contract. This note records the
Python loop runner and the subsequent in-process V loop runner that were both
retired as Agent Toolkit converged on a pure portable capability library and
stateless multi-tool CLI. Their runner names, environment variables, internal
source paths, and execution details must not be used as guidance for current
behavior.

## Current architecture

Agent Toolkit owns portable loop contracts, schemas, templates, and validation.
Runtime loop execution, scheduling, persistent state, approval gates, and eval
scoring belong to **Veasel** ([veasel-labs/veasel](https://github.com/veasel-labs/veasel))
or external CI schedulers (such as GitHub Actions).

The maintained references in this repository are:

- [Architecture](ARCHITECTURE.md): ownership boundary between Agent Toolkit and Veasel.
- [Loop Engineering](LOOPS.md): portable loop contract, tier semantics, and template catalog.
- [Create a loop](HOW_TO_CREATE_LOOP.md): authoring workflow for `loops/<name>/loop.yaml`.
- `schemas/loop.schema.json`: JSON Schema for `loop.yaml` manifests.
- `schemas/workflow.schema.json`: JSON Schema for repo-owned `WORKFLOW.md` contracts.
- `catalogs/loop-catalog.yaml`: generated catalog of portable loop templates.
- `scripts/validate-loops.vsh`: schema and structural validation for `loops/*/loop.yaml`.
- `examples/remote-loops/`: sanitized GitHub Actions workflow example for scheduled runs.

The former in-process V loop runner modules, the `agent-toolkit loop` CLI
subcommand, and the legacy Electron Desktop client have all been retired. Run
`agent-toolkit --help` to inspect the supported stateless CLI commands, and use
Veasel automations (with `veasel eval score` for reliability gating) for local
loop execution.

## Why this record remains

The historical design informed the V port and the subsequent Agent Toolkit /
Veasel ownership split, and is referenced by
[ADR-008](adrs/ADR-008-swarm-orchestration.md) and
[ADR-020](adrs/ADR-020-v-concurrency.md). The retired implementation details
remain in Git history; this page is intentionally short so obsolete internals
do not appear to be current instructions.
