module agent_toolkit_core

import os
import time
import x.json2

// LLM runner adapters for `agent-toolkit loop run --runner`.
// Runner adapters replace the Python-era implementation recorded in
// docs/LOOP_RUNNER_DESIGN.md; use this table as the current source of truth.
//
// Each runner is an argv adapter over an existing PATH binary plus stdout
// capture to the run dir. Availability is a PATH probe; unknown or missing
// runners fail closed to skeleton with a clear message (ADR-020).

// Implemented LLM runners. `cursor`, `copilot`, and `muse` share the swarm
// vocabulary; `pi` is loop-only (no swarm backend yet).
pub const loop_llm_runners = ['claude', 'opencode', 'codex', 'cursor', 'copilot', 'muse', 'pi']

// Supported thinking/reasoning effort levels across loop runners.
pub const loop_effort_levels = ['none', 'minimal', 'low', 'medium', 'high', 'xhigh', 'max']

// loop_runner_alias maps a Python-era alias name to its canonical runner
// (RUNNER_ALIASES parity; '' when not an alias). harness/queue aliases are
// intentionally absent: those runners were retired (harness stays external,
// queue is devcompanion direct), so their old names fail closed to skeleton
// like any unknown name. A match (not map lookup) is used deliberately.
fn loop_runner_alias(name string) string {
	return match name {
		'cursor-agent' { 'cursor' }
		'github-copilot' { 'copilot' }
		'openai-codex' { 'codex' }
		'muse-code' { 'muse' }
		else { '' }
	}
}

// resolve_loop_runner maps the --runner flag (or AGENT_TOOLKIT_LOOP_RUNNER)
// to a concrete runner name. Returns '' when the name is not recognized;
// callers fail closed to skeleton in that case.
pub fn resolve_loop_runner(explicit string) string {
	mut name := explicit.trim_space().to_lower().split('_').join('-')
	if name == '' {
		name = os.getenv('AGENT_TOOLKIT_LOOP_RUNNER').trim_space().to_lower().split('_').join('-')
	}
	if name == '' || name == 'auto' {
		return 'auto'
	}
	alias := loop_runner_alias(name)
	if alias != '' {
		return alias
	}
	if name in loop_llm_runners || name == 'skeleton' {
		return name
	}
	return ''
}

// runner_bin_chain maps a runner name to its PATH binaries in probe order.
// Cursor follows the Python-era chain (cursor-agent → agent → cursor).
pub fn runner_bin_chain(name string) []string {
	return match name {
		'claude' { ['claude'] }
		'opencode' { ['opencode'] }
		'codex' { ['codex'] }
		'cursor' { ['cursor-agent', 'agent', 'cursor'] }
		'copilot' { ['copilot'] }
		'muse' { ['muse'] }
		'pi' { ['pi'] }
		else { [] }
	}
}

// runner_binary maps a runner name to its primary PATH binary.
// Empty for non-binaries.
pub fn runner_binary(name string) string {
	chain := runner_bin_chain(name)
	if chain.len == 0 {
		return ''
	}
	return chain[0]
}

// resolve_runner_bin returns the first chain binary found on PATH, or ''.
fn resolve_runner_bin(name string) string {
	for bin in runner_bin_chain(name) {
		found := os.find_abs_path_of_executable(bin) or { '' }
		if found != '' {
			return bin
		}
	}
	return ''
}

// runner_is_available probes PATH for the runner binaries (no subprocess).
pub fn runner_is_available(name string) bool {
	return resolve_runner_bin(name) != ''
}

// auto_select_runner probes loop_llm_runners in order, then skeleton.
// (Python-era order had harness first; the harness stays external, so V
// auto covers LLM CLIs and ends at skeleton.)
pub fn auto_select_runner() string {
	for name in loop_llm_runners {
		if runner_is_available(name) {
			return name
		}
	}
	return 'skeleton'
}

// select_loop_runner fully resolves selection: returns (runner, note).
// note is '' on a clean pick, else the reason skeleton was chosen.
pub fn select_loop_runner(explicit string) (string, string) {
	return select_loop_runner_with_default(explicit, '')
}

// select_loop_runner_with_default resolves runner precedence:
// explicit --runner > AGENT_TOOLKIT_LOOP_RUNNER > loop.yaml runner > auto.
pub fn select_loop_runner_with_default(explicit string, meta_runner string) (string, string) {
	raw := if explicit.trim_space() != '' {
		explicit
	} else if os.getenv('AGENT_TOOLKIT_LOOP_RUNNER').trim_space() != '' {
		''
	} else {
		meta_runner
	}
	name := resolve_loop_runner(raw)
	if name == '' {
		shown := if raw.trim_space() != '' {
			raw.trim_space()
		} else {
			os.getenv('AGENT_TOOLKIT_LOOP_RUNNER').trim_space()
		}
		return 'skeleton', "unknown runner '${shown}' — failing closed to skeleton (use auto|skeleton|claude|opencode|codex|cursor|copilot|muse|pi)"
	}
	if name == 'skeleton' {
		return 'skeleton', ''
	}
	if name == 'auto' {
		picked := auto_select_runner()
		if picked == 'skeleton' {
			return 'skeleton', 'auto: no LLM runner on PATH — failing closed to skeleton'
		}
		return picked, ''
	}
	if !runner_is_available(name) {
		return 'skeleton', "runner '${name}' not on PATH — failing closed to skeleton"
	}
	return name, ''
}

// loop_run_prompt returns the full run prompt: loops/<name>/request.md when
// present (legacy sidecar, kept for backward compatibility), else the
// loop.yaml request: field (canonical home of full runbook prompts).
pub fn loop_run_prompt(loop_dir string, meta_request string) string {
	req_path := os.join_path(loop_dir, 'request.md')
	if os.is_file(req_path) {
		content := os.read_file(req_path) or { '' }
		if content.trim_space() != '' {
			return content
		}
	}
	return meta_request
}

// loop_runner_sysprompt mirrors bin/loop-run-llm: report + STATE discipline.
pub fn loop_runner_sysprompt(loop_name string, run_id string, tier string, run_dir string, loop_dir string, verifier string) string {
	who := if verifier != '' { verifier } else { '(none — treat all mutating actions as escalations)' }
	proposals := if verifier != '' {
		" For receipt-gated actions (merge, close) do NOT call gh merge/close directly — the gate will deny it. Instead append one JSON line per intended action to ${run_dir}/proposals.jsonl: {\"action\":\"merge\",\"repo\":\"owner/name\",\"number\":\"123\",\"rationale\":\"why\"}. The supervisor runs the verifier separately and executes approved actions itself."
	} else {
		''
	}
	return "You are executing loop '${loop_name}' (run ${run_id}, tier ${tier}). Verifier for mutating actions: ${who}.${proposals} When finished, write your full report to ${run_dir}/report.md and refresh ${loop_dir}/report.md with the same content. Keep STATE.md checkpointing as instructed in the prompt."
}

// sh_quote renders one argv element safe for POSIX sh -c.
pub fn sh_quote(s string) string {
	if s == '' {
		return "''"
	}
	for c in s {
		if c.is_alnum() {
			continue
		}
		if c in [`_`, `@`, `%`, `+`, `=`, `:`, `,`, `.`, `/`, `-`] {
			continue
		}
		return "'" + s.replace("'", "'\\''") + "'"
	}
	return s
}

// resolve_loop_model returns the explicit --model flag trimmed, else
// AGENT_TOOLKIT_LOOP_MODEL ('' when neither is set).
pub fn resolve_loop_model(explicit string) string {
	return resolve_loop_model_with_default(explicit, '')
}

// resolve_loop_model_with_default resolves model precedence:
// explicit --model > AGENT_TOOLKIT_LOOP_MODEL > loop.yaml model > ''.
pub fn resolve_loop_model_with_default(explicit string, meta_model string) string {
	if explicit.trim_space() != '' {
		return explicit.trim_space()
	}
	env_model := os.getenv('AGENT_TOOLKIT_LOOP_MODEL').trim_space()
	if env_model != '' {
		return env_model
	}
	return meta_model.trim_space()
}

// resolve_loop_effort resolves thinking/reasoning effort precedence:
// explicit --effort > AGENT_TOOLKIT_LOOP_EFFORT > loop.yaml effort > ''.
// Unknown values return '' (fail-safe omission).
pub fn resolve_loop_effort(explicit string, meta_effort string) string {
	mut raw := explicit.trim_space().to_lower()
	if raw == '' {
		raw = os.getenv('AGENT_TOOLKIT_LOOP_EFFORT').trim_space().to_lower()
	}
	if raw == '' {
		raw = meta_effort.trim_space().to_lower()
	}
	if raw in loop_effort_levels {
		return raw
	}
	return ''
}

// runner_argv builds the child argv for a runner over prompt text.
// prompt travels as a single argv element (ARG_MAX-safe for runbooks).
pub fn runner_argv(name string, prompt string, sysprompt string, model string) []string {
	return runner_argv_with_effort(name, prompt, sysprompt, model, '')
}

// runner_argv_with_effort builds the child argv for a runner over prompt text,
// forwarding supported thinking/reasoning effort flags when effort is set.
pub fn runner_argv_with_effort(name string, prompt string, sysprompt string, model string, effort string) []string {
	full := if sysprompt != '' { sysprompt + '\n\n---\n\n' + prompt } else { prompt }
	eff := if effort.trim_space().to_lower() in loop_effort_levels {
		effort.trim_space().to_lower()
	} else {
		''
	}
	return match name {
		'claude' {
			mut argv := ['claude', '--print', '--allowedTools', 'Bash(gh *) Bash(git *) Edit Read Write Glob Grep',
				'--append-system-prompt', sysprompt]
			if model != '' {
				argv << '--model'
				argv << model
			}
			if eff != '' {
				argv << '--effort'
				argv << eff
			}
			argv << prompt
			argv
		}
		'opencode' {
			mut argv := ['opencode', 'run']
			if model != '' {
				effective_model := if eff != '' && !model.contains('#') {
					'${model}#${eff}'
				} else {
					model
				}
				argv << '--model'
				argv << effective_model
			}
			argv << full
			argv
		}
		'codex' {
			mut argv := ['codex', 'exec']
			if model != '' {
				argv << '--model'
				argv << model
			}
			if eff != '' {
				argv << '-c'
				argv << 'model_reasoning_effort=${eff}'
			}
			argv << full
			argv
		}
		'cursor' {
			// Python-era form: <bin> --print --force --trust
			// --output-format text <prompt> (#228); --model verified
			// against the installed cursor-agent CLI.
			bin := resolve_runner_bin('cursor')
			if bin == '' {
				[]string{}
			} else {
				mut argv := [bin, '--print', '--force', '--trust', '--output-format', 'text']
				if model != '' {
					argv << '--model'
					argv << model
				}
				argv << prompt
				argv
			}
		}
		'copilot' {
			// Python-era form: copilot -p <prompt> -s --no-ask-user
			// --allow-all (#229); gh mutations still go through the gate.
			mut argv := ['copilot', '-p', prompt, '-s', '--no-ask-user', '--allow-all']
			if model != '' {
				argv << '--model'
				argv << model
			}
			if eff != '' {
				argv << '--reasoning-effort'
				argv << eff
			}
			argv
		}
		'muse' {
			// muse exec runs one prompt headless; --approval-mode never
			// keeps runs unattended without disabling the sandbox.
			mut argv := ['muse', 'exec', '--approval-mode', 'never']
			if model != '' {
				argv << '--model'
				argv << model
			}
			if eff != '' {
				argv << '--reasoning-effort'
				argv << eff
			}
			argv << prompt
			argv
		}
		'pi' {
			// pi -p is non-interactive; the loop sysprompt travels as
			// --append-system-prompt instead of fused into the prompt.
			mut argv := ['pi']
			if sysprompt != '' {
				argv << '--append-system-prompt'
				argv << sysprompt
			}
			if model != '' {
				argv << '--model'
				argv << model
			}
			argv << '-p'
			argv << prompt
			argv
		}
		else {
			[]string{}
		}
	}
}

pub struct RunnerResult {
pub:
	ok          bool
	timed_out   bool
	exit_code   int
	transcript  string // transcript.log path (always set)
	runner      string
	elapsed_sec i64
}

// execute_loop_runner runs the adapter with wall-clock enforcement and
// streams child output straight to transcript.log (no pipe deadlock).
// Returns ok=false only on spawn failure; timeouts and non-zero exits are
// reported in the result (caller records them, run still counts).
pub fn execute_loop_runner(name string, prompt string, sysprompt string, workdir string, run_dir string, wall_seconds int, gate GatePolicy, model string) RunnerResult {
	return execute_loop_runner_with_effort(name, prompt, sysprompt, workdir, run_dir, wall_seconds, gate, model, '')
}

// execute_loop_runner_with_effort executes the loop runner with optional effort forwarding.
pub fn execute_loop_runner_with_effort(name string, prompt string, sysprompt string, workdir string, run_dir string, wall_seconds int, gate GatePolicy, model string, effort string) RunnerResult {
	transcript := os.join_path(run_dir, 'transcript.log')
	// Gate enforcement: per-run gate-bin/gh shim first on PATH, policy via env.
	mut env_prefix := ''
	if gate.tier != '' {
		gate_bin := os.join_path(run_dir, 'gate-bin')
		toolkit_bin := os.executable()
		real_gh := os.find_abs_path_of_executable('gh') or { '' }
		if real_gh != '' {
			gate_write_shim(gate_bin, toolkit_bin, real_gh) or {}
			env_prefix = 'ATK_GATE_TIER=' + sh_quote(gate.tier) + ' ATK_GATE_ALLOW=' + sh_quote(gate.allowlist.join(',')) + ' ATK_GATE_DENY=' + sh_quote(gate.deny.join(',')) + ' ATK_GATE_RUNDIR=' + sh_quote(run_dir) + ' ATK_GATE_RUNID=' + sh_quote(gate.run_id) + ' PATH=' + sh_quote(gate_bin + ':' + os.getenv('PATH')) + ' '
		}
	}
	argv := runner_argv_with_effort(name, prompt, sysprompt, model, effort)
	if argv == [] {
		return RunnerResult{
			ok:          false
			transcript:  transcript
			runner:      name
			elapsed_sec: 0
		}
	}
	mut parts := []string{}
	for a in argv {
		parts << sh_quote(a)
	}
	cmd := env_prefix + parts.join(' ') + ' > ' + sh_quote(transcript) + ' 2>&1'
	os.write_file(transcript, '') or {}
	start := time.now()
	mut p := os.new_process('/bin/sh')
	p.set_args(['-c', cmd])
	if workdir != '' && os.is_dir(workdir) {
		p.work_folder = workdir
	}
	p.run()
	wall := if wall_seconds > 0 { wall_seconds } else { 900 }
	deadline := start.add_seconds(wall)
	mut timed_out := false
	for p.is_alive() {
		if time.now() > deadline {
			p.signal_kill()
			timed_out = true
			break
		}
		time.sleep(500 * time.millisecond)
	}
	p.wait()
	code := p.code
	p.close()
	elapsed := time.now().unix() - start.unix()
	note := if timed_out {
		'\n[runner] wall timeout after ${wall}s — process killed\n'
	} else {
		''
	}
	existing := os.read_file(transcript) or { '' }
	os.write_file(transcript, existing + note) or {}
	return RunnerResult{
		ok:          true
		timed_out:   timed_out
		exit_code:   code
		transcript:  transcript
		runner:      name
		elapsed_sec: elapsed
	}
}

// run_loop_llm executes one loop iteration with an LLM runner and records
// the same artifacts skeleton does (plan.md, transcript.log, trace.jsonl,
// report discipline via prompt, STATE.md). Called from run_loop after the
// budget gates; gate enforcement around gh calls lands in PR2.
fn run_loop_llm(ws string, loop_name string, meta LoopMeta, loop_dir string, rid string, run_dir string, runs_today int, escalations []string, wall int, runner_name string, runner_note string, model string, effort string, model_tier string, route_source string) LoopReport {
	mut lines := []string{}
	if runner_note != '' {
		lines << '[loop] ${runner_note}'
	}
	lines << '[loop] Running ${loop_name} (tier=${meta.tier} cadence=${meta.cadence})'
	if model_tier != '' {
		lines << '[loop] model-routing: tier=${model_tier} model=${model} effort=${effort} source=${route_source}'
	}
	if effort != '' {
		lines << '[loop] LLM runner: ${runner_name} (effort=${effort}, wall ${wall}s)'
	} else {
		lines << '[loop] LLM runner: ${runner_name} (wall ${wall}s)'
	}
	prompt := loop_run_prompt(loop_dir, meta.request)
	sysp := loop_runner_sysprompt(loop_name, rid, meta.tier, run_dir, loop_dir, meta.verifier)
	gate := GatePolicy{
		tier:      meta.tier
		allowlist: meta.allowlist.clone()
		deny:      meta.deny.clone()
		run_dir:   run_dir
		run_id:    rid
	}
	res := execute_loop_runner_with_effort(runner_name, prompt, sysp, ws, run_dir, wall, gate, model, effort)
	if !res.ok {
		return LoopReport{
			ok:      false
			message: lines.join('\n') + '\n[loop] runner spawn failed for ${runner_name}'
			data:    {
				'subcommand': 'run'
				'workspace':  ws
				'name':       loop_name
				'run_id':     rid
				'status':     'spawn_failed'
				'runner':     runner_name
				'model_tier': model_tier
				'model':      model
				'effort':     effort
			}
		}
	}
	status := runner_run_status(res)
	if meta.verifier != '' && status == 'completed' {
		summary := loop_supervisor_verify_and_execute(ws, meta, run_dir, runner_name, wall, model)
		if summary != '' {
			lines << summary
		}
	}
	trace := '{"kind":"run_end","status":"${status}","runner":' + json2.encode(runner_name,
		escape_unicode: true
	) + ',"run_id":' + json2.encode(rid,
		escape_unicode: true
	) + ',"model_tier":' + json2.encode(model_tier,
		escape_unicode: true
	) + ',"model":' + json2.encode(model,
		escape_unicode: true
	) + ',"effort":' + json2.encode(effort,
		escape_unicode: true
	) + ',"transcript":"transcript.log","exit_code":${res.exit_code},"timed_out":${res.timed_out},"elapsed_sec":${res.elapsed_sec}}\n'
	os.write_file(os.join_path(run_dir, 'trace.jsonl'), trace) or {}
	write_state_md(loop_dir, time.utc().format_rfc3339(), status, rid, runs_today + 1, escalations)
	lines << '[loop] transcript → ${res.transcript} (exit ${res.exit_code}, ${res.elapsed_sec}s)'
	if res.timed_out {
		lines << '[loop] wall timeout hit — runner killed, token accounting skipped (PR2 tailer)'
	} else if res.exit_code != 0 {
		lines << '[loop] runner ${runner_name} exited ${res.exit_code} — run marked failed; see transcript'
	}
	lines << '[loop] STATE.md updated (${status}, runs_today+1)'
	return LoopReport{
		ok:      status == 'completed'
		message: lines.join('\n')
		data:    {
			'subcommand': 'run'
			'workspace':  ws
			'name':       loop_name
			'run_id':     rid
			'status':     status
			'runner':     runner_name
			'model_tier': model_tier
			'model':      model
			'effort':     effort
			'transcript': res.transcript
		}
	}
}

// runner_run_status maps a finished runner to the run_end/STATE status: a
// non-zero exit or a wall timeout is a failed run, not a completed one.
pub fn runner_run_status(res RunnerResult) string {
	if res.timed_out || res.exit_code != 0 {
		return 'failed'
	}
	return 'completed'
}
