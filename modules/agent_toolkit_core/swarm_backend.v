module agent_toolkit_core

import os
import time

// BackendDoctor is the isolated UI-backend probe (ADR-008). No invented Herdr APIs.
pub struct BackendDoctor {
pub:
	name      string
	available bool
	version   string
	reason    string
}

pub fn swarm_backend_names() []string {
	return ['herdr', 'tmux', 'headless', 'auto']
}

pub fn doctor_backend(name string) BackendDoctor {
	n := if name == 'auto' { 'headless' } else { name }
	return match n {
		'headless' {
			BackendDoctor{
				name: 'headless'
				available: true
				version: 'filesystem'
				reason: 'always available (ADR-008 filesystem SoT)'
			}
		}
		'tmux' {
			probe_unix_bin('tmux', ['tmux', '-V'])
		}
		'herdr' {
			probe_unix_bin('herdr', ['herdr', '--version'])
		}
		else {
			BackendDoctor{
				name: n
				available: false
				reason: 'unknown backend'
			}
		}
	}
}

pub fn resolve_swarm_backend(requested string) string {
	name := if requested.len == 0 { 'auto' } else { requested }
	if name == 'auto' {
		h := doctor_backend('herdr')
		if h.available {
			return 'herdr'
		}
		t := doctor_backend('tmux')
		if t.available {
			return 'tmux'
		}
		return 'headless'
	}
	return name
}

pub fn swarm_runner_names() []string {
	return ['auto', 'skeleton', 'opencode', 'claude', 'codex', 'cursor', 'copilot', 'muse']
}

pub fn resolve_swarm_runner(requested string) string {
	name := if requested.len == 0 { 'opencode' } else { requested }
	if name == 'auto' {
		return 'auto'
	}
	return name
}

pub const runner_caps = {
	'opencode': 'official'
	'claude':   'official'
	'codex':    'custom'
	'cursor':   'custom'
	'copilot':  'official'
	'muse':     'official'
	'skeleton': 'official'
}

pub const runner_herdr = {
	'opencode': 'official'
	'claude':   'official'
	'codex':    'custom'
	'cursor':   'custom'
	'copilot':  'custom'
	'muse':     'official'
	'skeleton': 'official'
}

pub const runner_bins = {
	'opencode': 'opencode'
	'claude':   'claude'
	'codex':    'codex'
	'cursor':   'cursor-agent'
	'copilot':  'copilot'
	'muse':     'muse'
	'skeleton': ''
}

pub fn runner_available(name string) bool {
	bin := match name {
		'opencode' { 'opencode' }
		'claude' { 'claude' }
		'codex' { 'codex' }
		'cursor' { 'cursor-agent' }
		'copilot' { 'copilot' }
		'muse' { 'muse' }
		'skeleton' {
			return true
		}
		else {
			return false
		}
	}
	os.find_abs_path_of_executable(bin) or { return false }
	return true
}

pub fn swarm_model_profiles() map[string]map[string]string {
	return {
		'economy':  {
			'opencode': 'nvidia/z-ai/glm-5.3-flash'
			'claude':   'haiku'
			'codex':    'gpt-5.6-luna'
			'cursor':   'auto'
			'copilot':  'claude-haiku-5.5'
			'muse':     'muse-ember-1.0'
		}
		'balanced': {
			'opencode': 'opencode-go/gpt-6-luna'
			'claude':   'sonnet'
			'codex':    'gpt-6-luna'
			'cursor':   'auto'
			'copilot':  'gpt-6-luna'
			'muse':     'muse-spark-1.3'
		}
		'quality':  {
			'opencode': 'google/gemini-4-neon'
			'claude':   'opus'
			'codex':    'gpt-6.2-sol'
			'cursor':   'auto'
			'copilot':  'claude-sonnet-5.5'
			'muse':     'muse-wonder-full-1.0'
		}
		'private':  {
			'opencode': 'local'
			'claude':   'local'
			'codex':    'local'
			'cursor':   'local'
			'copilot':  'local'
			'muse':     'auto'
		}
	}
}

pub fn herdr_runner_cmd(runner string, role string, task string, worktree string, prompt_file string) string {
	has_task := task.trim_space().len > 0
	q_role := shell_quote(role)
	q_wt := shell_quote(if worktree.len > 0 { worktree } else { '.' })
	q_prompt_file := if prompt_file.len > 0 { shell_quote(prompt_file) } else { '' }
	q_task := shell_quote(task)
	cat_expr := if prompt_file.len > 0 { '"\$(cat ' + q_prompt_file + ')"' } else { '' }
	match runner {
		'opencode' {
			if has_task {
				if prompt_file.len > 0 {
					return 'opencode --agent ' + q_role + ' --prompt ' + cat_expr
				}
				return 'opencode --agent ' + q_role + ' --prompt ' + q_task
			}
			return 'opencode --agent ' + q_role
		}
		'claude' {
			if has_task {
				if prompt_file.len > 0 {
					return 'claude --append-system-prompt-file ' + q_prompt_file + ' ' + cat_expr
				}
				return 'claude ' + q_task
			}
			return 'claude'
		}
		'codex' {
			if has_task {
				if prompt_file.len > 0 {
					return 'codex -C ' + q_wt + ' ' + cat_expr
				}
				return 'codex -C ' + q_wt + ' ' + q_task
			}
			return 'codex -C ' + q_wt
		}
		'cursor' {
			if has_task {
				if prompt_file.len > 0 {
					return 'cursor-agent ' + cat_expr
				}
				return 'cursor-agent ' + q_task
			}
			return 'cursor-agent'
		}
		'copilot' {
			if has_task {
				if prompt_file.len > 0 {
					return 'copilot --name ' + shell_quote('Swarm ' + role) + ' -i ' + cat_expr
				}
				return 'copilot --name ' + shell_quote('Swarm ' + role) + ' -i ' + q_task
			}
			return 'copilot --name ' + shell_quote('Swarm ' + role)
		}
		'muse' {
			if has_task {
				if prompt_file.len > 0 {
					return 'muse chat ' + cat_expr
				}
				return 'muse chat ' + q_task
			}
			return 'muse chat'
		}
		'skeleton', 'auto' {
			return "echo '[skeleton:" + role + "] ready -- no LLM' && exec " + shell_base()
		}
		else {
			if has_task {
				if prompt_file.len > 0 {
					return shell_quote(runner) + ' ' + cat_expr
				}
				return shell_quote(runner) + ' ' + q_task
			}
			return shell_quote(runner)
		}
	}
}

// herdr_runner_cmd_for_model adds only the model switch used by each supported
// interactive runner. The model name is always shell-quoted and comes from the
// validated runner catalog; unknown runner/model pairs fail closed upstream.
pub fn herdr_runner_cmd_for_model(runner string, role string, task string, worktree string, prompt_file string, model string) string {
	base := herdr_runner_cmd(runner, role, task, worktree, prompt_file)
	if model.len == 0 || model == 'auto' || runner in ['muse', 'skeleton'] {
		return base
	}
	flag := match runner {
		'codex' { ' -m ' }
		'opencode', 'claude', 'cursor', 'copilot' { ' --model ' }
		else { return base }
	}
	command := runner_bins[runner] or { return base }
	if !base.starts_with(command) { return base }
	return command + flag + shell_quote(model) + base[command.len..]
}

fn probe_unix_bin(name string, argv []string) BackendDoctor {
	$if windows {
		return BackendDoctor{
			name: name
			available: false
			reason: '${name} is Unix-only; not supported on Windows'
		}
	}
	ps := new_process_service()
	res := ps.run(RunOptions{
		argv: argv
		timeout: 5 * time.second
	}) or {
		return BackendDoctor{
			name: name
			available: false
			reason: err.msg()
		}
	}
	if res.timed_out {
		return BackendDoctor{
			name: name
			available: false
			reason: '${name} probe timed out'
		}
	}
	if res.exit_code != 0 {
		mut msg := res.stderr.trim_space()
		if msg.len == 0 {
			msg = res.stdout.trim_space()
		}
		if msg.len == 0 {
			msg = 'exit ${res.exit_code}'
		}
		return BackendDoctor{
			name: name
			available: false
			reason: msg
		}
	}
	mut ver := res.stdout.trim_space()
	if ver.len == 0 {
		ver = res.stderr.trim_space()
	}
	return BackendDoctor{
		name: name
		available: true
		version: ver
	}
}

fn find_git_root(start string) ?string {
	mut cur := if start.len > 0 { start } else { os.getwd() }
	for {
		git_dir := os.join_path(cur, '.git')
		if os.is_dir(git_dir) || os.is_file(git_dir) {
			return cur
		}
		parent := os.dir(cur)
		if parent == cur || parent.len == 0 {
			break
		}
		cur = parent
	}
	return none
}
