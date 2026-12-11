module agent_toolkit_core

import os
import yaml

pub struct WorkflowTrackerConfig {
pub mut:
	kind            string
	repo            string
	active_states   []string
	terminal_states []string
}

pub struct WorkflowPollingConfig {
pub mut:
	interval_ms int
	cadence     string
}

pub struct WorkflowAgentConfig {
pub mut:
	max_concurrent_agents int = 1
	max_turns             int
}

pub struct WorkflowSandboxConfig {
pub mut:
	mode          string
	root          string
	allow_network bool
}

pub struct WorkflowBudgetConfig {
pub mut:
	max_tokens       int
	max_runs_per_day int
	max_wall_seconds int
	max_iterations   int
}

pub struct WorkflowConfig {
pub mut:
	name        string
	description string
	tier        string = 'L1'
	cadence     string = '?'
	goal        string
	runner      string
	model       string
	model_tier  string
	effort      string
	verifier    string
	allowlist   []string
	deny        []string
	tracker     WorkflowTrackerConfig
	polling     WorkflowPollingConfig
	agent       WorkflowAgentConfig
	sandbox     WorkflowSandboxConfig
	workspace   WorkflowSandboxConfig
	budget      WorkflowBudgetConfig
	request     string
}

pub struct WorkflowDefinition {
pub:
	path            string
	has_frontmatter bool
	frontmatter_raw string
	config          WorkflowConfig
	prompt_template string
}

// split_workflow_markdown splits a Symphony-style WORKFLOW.md file into
// (has_frontmatter, frontmatter_yaml, prompt_body).
pub fn split_workflow_markdown(text string) !(bool, string, string) {
	lines := text.split_into_lines()
	if lines.len == 0 {
		return false, '', ''
	}
	if lines[0].trim_space() != '---' {
		return false, '', text.trim_space()
	}
	mut end_idx := -1
	for i := 1; i < lines.len; i++ {
		if lines[i].trim_space() == '---' {
			end_idx = i
			break
		}
	}
	if end_idx < 0 {
		return error('WORKFLOW.md front matter opened with --- but missing closing ---')
	}
	fm := lines[1..end_idx].join('\n')
	body := if end_idx + 1 < lines.len {
		lines[end_idx + 1..].join('\n').trim_space()
	} else {
		''
	}
	return true, fm, body
}

fn validate_frontmatter_is_mapping(fm string) ! {
	trimmed := fm.trim_space()
	if trimmed.len == 0 {
		return
	}
	for raw in trimmed.split_into_lines() {
		t := raw.trim_space()
		if t.len == 0 || t.starts_with('#') {
			continue
		}
		if t.starts_with('- ') || t == '-' {
			return error('WORKFLOW.md front matter must be a YAML mapping/object, not a list')
		}
		if !t.contains(':') {
			return error('WORKFLOW.md front matter must be a YAML mapping/object')
		}
		break
	}
}

fn cadence_from_interval_ms(interval_ms int) string {
	if interval_ms <= 0 {
		return ''
	}
	secs := interval_ms / 1000
	if secs >= 86400 && secs % 86400 == 0 {
		return '${secs / 86400}d'
	}
	if secs >= 3600 && secs % 3600 == 0 {
		return '${secs / 3600}h'
	}
	if secs >= 60 {
		mins := (secs + 59) / 60
		return '${mins}m'
	}
	return '1m'
}

// parse_workflow_md parses a WORKFLOW.md document (YAML front matter + Markdown body).
pub fn parse_workflow_md(text string, default_name string, path string) !WorkflowDefinition {
	has_fm, fm_raw, body := split_workflow_markdown(text)!
	mut cfg := WorkflowConfig{
		name:    default_name
		tier:    'L1'
		cadence: '?'
	}
	if has_fm && fm_raw.trim_space().len > 0 {
		validate_frontmatter_is_mapping(fm_raw)!
		mut decoded := yaml.decode[WorkflowConfig](fm_raw) or {
			return error('invalid WORKFLOW.md YAML front matter: ${err}')
		}
		// Overlay scalar/list fields parsed cleanly by parse_loop_meta_text for
		// backwards compatibility (e.g. null handling, block scalars, inline arrays).
		base_meta := parse_loop_meta_text(fm_raw, default_name)
		if decoded.name.trim_space().len == 0 {
			decoded.name = base_meta.name
		}
		if decoded.tier.trim_space().len == 0 {
			decoded.tier = base_meta.tier
		}
		if decoded.cadence.trim_space().len == 0 || decoded.cadence == '?' {
			if base_meta.cadence.len > 0 && base_meta.cadence != '?' {
				decoded.cadence = base_meta.cadence
			} else if decoded.polling.cadence.trim_space().len > 0 {
				decoded.cadence = decoded.polling.cadence.trim_space()
			} else if decoded.polling.interval_ms > 0 {
				decoded.cadence = cadence_from_interval_ms(decoded.polling.interval_ms)
			} else {
				decoded.cadence = '?'
			}
		}
		if decoded.goal.trim_space().len == 0 {
			decoded.goal = base_meta.goal
		}
		if decoded.runner.trim_space().len == 0 {
			decoded.runner = base_meta.runner
		}
		if decoded.model.trim_space().len == 0 {
			decoded.model = base_meta.model
		}
		if decoded.model_tier.trim_space().len == 0 {
			decoded.model_tier = base_meta.model_tier
		}
		if decoded.effort.trim_space().len == 0 {
			decoded.effort = base_meta.effort
		}
		if decoded.verifier.trim_space().len == 0 {
			decoded.verifier = base_meta.verifier
		}
		if decoded.allowlist.len == 0 && base_meta.allowlist.len > 0 {
			decoded.allowlist = base_meta.allowlist.clone()
		}
		if decoded.deny.len == 0 && base_meta.deny.len > 0 {
			decoded.deny = base_meta.deny.clone()
		}
		if decoded.budget.max_tokens == 0 && base_meta.max_tokens > 0 {
			decoded.budget.max_tokens = base_meta.max_tokens
		}
		if decoded.budget.max_runs_per_day == 0 && base_meta.max_runs_per_day > 0 {
			decoded.budget.max_runs_per_day = base_meta.max_runs_per_day
		}
		if decoded.budget.max_wall_seconds == 0 && base_meta.max_wall_seconds > 0 {
			decoded.budget.max_wall_seconds = base_meta.max_wall_seconds
		}
		if decoded.agent.max_concurrent_agents <= 0 {
			decoded.agent.max_concurrent_agents = 1
		}
		if decoded.sandbox.mode.len == 0 && decoded.workspace.mode.len > 0 {
			decoded.sandbox.mode = decoded.workspace.mode
		}
		if decoded.sandbox.root.len == 0 && decoded.workspace.root.len > 0 {
			decoded.sandbox.root = decoded.workspace.root
		}
		cfg = decoded
	}
	return WorkflowDefinition{
		path:            path
		has_frontmatter: has_fm
		frontmatter_raw: fm_raw
		config:          cfg
		prompt_template: body
	}
}

// load_workflow_md loads and parses a WORKFLOW.md file from disk.
pub fn load_workflow_md(path string, default_name string) !WorkflowDefinition {
	if !os.is_file(path) {
		return error('missing_workflow_file: ${path}')
	}
	text := os.read_file(path) or { return error('cannot read WORKFLOW.md (${path}): ${err}') }
	return parse_workflow_md(text, default_name, path)
}

// workflow_to_loop_meta maps a parsed WORKFLOW.md definition into LoopMeta
// so the loop supervisor can schedule, gate, budget, and execute it directly.
pub fn workflow_to_loop_meta(def WorkflowDefinition) LoopMeta {
	cfg := def.config
	prompt := if def.prompt_template.trim_space().len > 0 {
		def.prompt_template
	} else {
		cfg.request
	}
	mut goal := cfg.goal.trim_space()
	if goal.len == 0 && cfg.description.trim_space().len > 0 {
		goal = cfg.description.trim_space()
	}
	if goal.len == 0 && cfg.tracker.kind.len > 0 {
		goal = 'Execute workflow for ${cfg.tracker.kind} (${cfg.tracker.repo})'
	}
	return LoopMeta{
		name:                  if cfg.name.len > 0 { cfg.name } else { 'workflow' }
		tier:                  if cfg.tier.len > 0 { cfg.tier } else { 'L1' }
		cadence:               if cfg.cadence.len > 0 { cfg.cadence } else { '?' }
		goal:                  goal
		request:               prompt
		verifier:              cfg.verifier
		runner:                cfg.runner
		model:                 cfg.model
		model_tier:            cfg.model_tier
		effort:                cfg.effort
		max_tokens:            cfg.budget.max_tokens
		max_runs_per_day:      if cfg.budget.max_runs_per_day > 0 {
			cfg.budget.max_runs_per_day
		} else {
			10
		}
		max_wall_seconds:      if cfg.budget.max_wall_seconds > 0 {
			cfg.budget.max_wall_seconds
		} else {
			900
		}
		allowlist:             cfg.allowlist.clone()
		deny:                  cfg.deny.clone()
		attribution_enabled:   true
		attribution_template:  ''
		max_concurrent_agents: if cfg.agent.max_concurrent_agents > 0 {
			cfg.agent.max_concurrent_agents
		} else {
			1
		}
		sandbox_mode:          cfg.sandbox.mode
		tracker_kind:          cfg.tracker.kind
	}
}

// workflow_is_terminal_state reports whether a normalized tracker issue state is
// terminal and should preempt active/retrying runs (Symphony reconciliation).
pub fn workflow_is_terminal_state(def WorkflowDefinition, state string) bool {
	norm := state.trim_space().to_lower()
	if norm.len == 0 {
		return false
	}
	mut terminals := []string{}
	if def.config.tracker.terminal_states.len > 0 {
		for s in def.config.tracker.terminal_states {
			t := s.trim_space().to_lower()
			if t.len > 0 {
				terminals << t
			}
		}
	} else {
		terminals = ['closed', 'cancelled', 'canceled', 'done', 'duplicate', 'merged']
	}
	return norm in terminals
}

// workflow_is_active_state reports whether a normalized tracker issue state is eligible for dispatch.
pub fn workflow_is_active_state(def WorkflowDefinition, state string) bool {
	norm := state.trim_space().to_lower()
	if norm.len == 0 || workflow_is_terminal_state(def, norm) {
		return false
	}
	if def.config.tracker.active_states.len == 0 {
		return norm in ['open', 'todo', 'in progress', 'in_progress', 'ready']
	}
	for s in def.config.tracker.active_states {
		if s.trim_space().to_lower() == norm {
			return true
		}
	}
	return false
}
