module agent_toolkit_core

import os

fn test_parse_workflow_md_frontmatter_and_body() {
	raw := '---
name: issue-worker
tier: L2
cadence: 15m
model_tier: coder
effort: medium
runner: opencode
verifier: reviewer
tracker:
  kind: github
  repo: ulises-jeremias/agent-toolkit
  active_states:
    - open
    - ready
  terminal_states:
    - closed
    - done
polling:
  interval_ms: 900000
agent:
  max_concurrent_agents: 2
  max_turns: 25
sandbox:
  mode: workspace-write
  root: .agent-toolkit/workspaces
budget:
  max_tokens: 80000
  max_runs_per_day: 6
  max_wall_seconds: 600
allowlist:
  - comment
  - create_draft_pr
deny:
  - merge
  - force-push
---

# Issue Worker Prompt

Inspect the linked issue, implement tests first, and open a draft PR.
'
	def := parse_workflow_md(raw, 'default-wf', 'WORKFLOW.md') or { panic(err.msg()) }
	assert def.has_frontmatter
	assert def.config.name == 'issue-worker'
	assert def.config.tier == 'L2'
	assert def.config.cadence == '15m'
	assert def.config.model_tier == 'coder'
	assert def.config.effort == 'medium'
	assert def.config.runner == 'opencode'
	assert def.config.verifier == 'reviewer'
	assert def.config.tracker.kind == 'github'
	assert def.config.tracker.repo == 'ulises-jeremias/agent-toolkit'
	assert def.config.agent.max_concurrent_agents == 2
	assert def.config.sandbox.mode == 'workspace-write'
	assert def.config.budget.max_tokens == 80000
	assert def.config.allowlist == ['comment', 'create_draft_pr']
	assert def.config.deny == ['merge', 'force-push']
	assert def.prompt_template.starts_with('# Issue Worker Prompt')

	meta := workflow_to_loop_meta(def)
	assert meta.name == 'issue-worker'
	assert meta.model_tier == 'coder'
	assert meta.max_concurrent_agents == 2
	assert meta.sandbox_mode == 'workspace-write'
	assert meta.tracker_kind == 'github'
	assert meta.request.contains('open a draft PR')

	// Tracker reconciliation helpers
	assert workflow_is_active_state(def, 'Open')
	assert workflow_is_active_state(def, 'ready')
	assert !workflow_is_active_state(def, 'closed')
	assert workflow_is_terminal_state(def, 'CLOSED')
	assert workflow_is_terminal_state(def, 'done')
	assert !workflow_is_terminal_state(def, 'open')
}

fn test_parse_workflow_md_without_frontmatter_and_rejects_invalid() {
	body_only := '# Standalone Workflow\n\nRun checks and summarize.\n'
	def := parse_workflow_md(body_only, 'standalone', 'WORKFLOW.md') or { panic(err.msg()) }
	assert !def.has_frontmatter
	assert def.config.name == 'standalone'
	assert def.config.tier == 'L1'
	assert def.prompt_template == '# Standalone Workflow\n\nRun checks and summarize.'

	if _ := parse_workflow_md('---\n- item1\n- item2\n---\nbody\n', 'bad', 'WORKFLOW.md') {
		assert false, 'list front matter must fail'
	}
	if _ := parse_workflow_md('---\nname: unclosed\nbody\n', 'bad', 'WORKFLOW.md') {
		assert false, 'unclosed front matter must fail'
	}
}

fn test_workflow_md_integrates_with_loop_runner() {
	old_h := os.getenv('HARNESS_DIR')
	old_ws := os.getenv('AGENT_TOOLKIT_WORKSPACE')
	os.unsetenv('HARNESS_DIR')
	os.unsetenv('AGENT_TOOLKIT_WORKSPACE')
	base := os.join_path(os.temp_dir(), 'at-workflow-loop-${os.getpid()}')
	os.mkdir_all(base) or { assert false, err.msg() }
	defer {
		if old_h.len > 0 {
			os.setenv('HARNESS_DIR', old_h, true)
		}
		if old_ws.len > 0 {
			os.setenv('AGENT_TOOLKIT_WORKSPACE', old_ws, true)
		}
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(base, 'AGENTS.md'), '# ws\n') or { assert false, err.msg() }
	wf_dir := os.join_path(base, 'loops', 'repo-sync')
	os.mkdir_all(wf_dir) or { assert false, err.msg() }
	os.write_file(os.join_path(wf_dir, 'WORKFLOW.md'), '---
name: repo-sync
tier: L1
model_tier: economy
polling:
  interval_ms: 3600000
budget:
  max_runs_per_day: 2
  max_wall_seconds: 120
---

Inspect open issues and write report.md.
') or {
		assert false, err.msg()
	}

	lst := run_loop(LoopOptions{
		subcommand:     'list'
		workspace_path: base
	})
	assert lst.ok
	assert lst.message.contains('repo-sync')
	assert lst.message.contains('cadence=1h')

	res := run_loop(LoopOptions{
		subcommand:     'run'
		workspace_path: base
		name:           'repo-sync'
		no_llm:         true
		dry_run:        true
	})
	assert res.ok, res.message
	assert res.data['status'] == 'completed'
	assert res.data['model_tier'] == 'economy'

	// Repo-root WORKFLOW.md discovery via loop run workflow
	os.write_file(os.join_path(base, 'WORKFLOW.md'), '---
name: root-workflow
tier: L1
cadence: 1d
model_tier: coder
---

Root repo-owned workflow prompt.
') or {
		assert false, err.msg()
	}
	res_root := run_loop(LoopOptions{
		subcommand:     'run'
		workspace_path: base
		name:           'workflow'
		no_llm:         true
		dry_run:        true
	})
	assert res_root.ok, res_root.message
	assert res_root.data['model_tier'] == 'coder'
}
