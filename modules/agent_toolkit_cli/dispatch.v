module agent_toolkit_cli

import agent_toolkit_core
import cli

// run is the library entry used by cmd/agent-toolkit.
// Idiomatic path: ADR-010 bad-flag shim (exit 2), then Command.parse + execute.
pub fn run(args []string) int {
	if code := preflight_bad_flags(args) {
		return code
	}
	mut root := build_root_command()
	// Re-link parents after return-by-value: build_root_command's setup() points
	// subcommand.parent at a stack slot that may move on return (Windows TCC crash
	// on `version` when execute walks parent via command_path / is_root).
	root.setup()
	root.parse(args)
	return 0
}

// dispatch is the return-code adapter for unit tests (Command.parse calls exit()).
// Shares the bad-flag shim, then walks to execute_command without noreturn parse().
pub fn dispatch(args []string) int {
	if code := preflight_bad_flags(args) {
		return code
	}
	return dispatch_walk(args)
}

// preflight_bad_flags is the only hand-rolled argv pass: vlib/cli always exit(1)
// on unknown flags; ADR-010 / cli-contract require exit 2 (see docs/v/archive/vlib-cli-spike.md).
fn preflight_bad_flags(args []string) ?int {
	root := build_root_command()
	mut argv := []string{}
	if args.len > 1 {
		argv = args[1..].clone()
	}
	mode := mode_from_argv(argv)
	mut i := 0
	for i < argv.len && argv[i] in ['--json', '--quiet'] {
		i++
	}
	mut peeled := if i > 0 { argv[i..].clone() } else { argv.clone() }
	if peeled.len == 0 {
		return none
	}
	first := peeled[0]
	if first in ['-h', '--help', 'help', '-V', '--version', 'version'] {
		return none
	}
	if first.starts_with('-') {
		if flag_listed(root.flags, first) {
			return none
		}
		e := agent_toolkit_core.err_usage_flags('flag.unknown', 'unknown flag: ${first}')
		return render_error(e, mode)
	}
	cmd := find_command(root, first) or { return none }
	for a in peeled[1..] {
		if !a.starts_with('-') {
			continue
		}
		if a in ['-h', '--help'] {
			// Rich family help before parse (parity + nested Command parents).
			print(subcommand_help(cmd.name))
			return 0
		}
		if a in ['--json', '--quiet'] {
			continue
		}
		if !flag_allowed_on(cmd, a) {
			e := agent_toolkit_core.err_usage_flags('flag.unknown', 'unknown flag: ${a}')
			return render_error(e, mode)
		}
	}
	return none
}

fn dispatch_walk(args []string) int {
	root := build_root_command()
	mut argv := []string{}
	if args.len > 1 {
		argv = args[1..].clone()
	}
	mode := mode_from_argv(argv)
	mut i := 0
	for i < argv.len && argv[i] in ['--json', '--quiet'] {
		i++
	}
	if i > 0 {
		argv = argv[i..].clone()
	}
	if argv.len == 0 {
		print(grouped_help_from(root))
		return 0
	}
	first := argv[0]
	if first in ['-h', '--help', 'help'] {
		if argv.len >= 2 && !argv[1].starts_with('-') {
			name := resolve_command_name(root, argv[1]) or {
				eprintln('Unknown command: ${argv[1]}')
				eprintln("Run 'agent-toolkit help' for usage.")
				return 1
			}
			print(subcommand_help(name))
			return 0
		}
		print(grouped_help_from(root))
		return 0
	}
	if first in ['-V', '--version', 'version'] {
		ver := agent_toolkit_core.resolve_toolkit_version()
		return render(agent_toolkit_core.version_result(ver), mode)
	}
	cmd := find_command(root, first) or {
		eprintln('Unknown command: ${first}')
		eprintln("Run 'agent-toolkit help' for usage.")
		eprintln('See docs/CLI_SURFACES.md for consumer vs advanced commands.')
		return 1
	}
	rest := argv[1..].clone()
	for a in rest {
		if a in ['-h', '--help'] {
			print(subcommand_help(cmd.name))
			return 0
		}
	}
	return execute_command(cmd.name, rest, mode)
}

fn execute_command(cmd_name string, rest []string, mode agent_toolkit_core.RenderMode) int {
	if cmd_name == 'version' {
		ver := agent_toolkit_core.resolve_toolkit_version()
		return render(agent_toolkit_core.version_result(ver), mode)
	}
	if cmd_name == 'inventory' {
		snap := agent_toolkit_core.load_inventory() or {
			e := agent_toolkit_core.err_env('root.missing', err.msg())
			return render_error(e, mode)
		}
		return render(agent_toolkit_core.inventory_result(snap), mode)
	}
	if cmd_name == 'matrix' {
		return render(agent_toolkit_core.matrix_result(), mode)
	}
	if cmd_name == 'doctor' {
		opts := parse_doctor_options(rest)
		snap := agent_toolkit_core.run_doctor(opts)
		return render(agent_toolkit_core.doctor_result(snap), mode)
	}
	if cmd_name == 'build' {
		opts := parse_build_options(rest)
		report := agent_toolkit_core.run_build(opts)
		return render(agent_toolkit_core.build_result(report), mode)
	}
	if cmd_name == 'install' {
		opts := parse_install_options(rest) or {
			e := agent_toolkit_core.err_usage_flags('flag.invalid', err.msg())
			return render_error(e, mode)
		}
		report := agent_toolkit_core.run_install(opts)
		return render(agent_toolkit_core.install_result(report), mode)
	}
	if cmd_name == 'uninstall' {
		opts := parse_uninstall_options(rest) or {
			e := agent_toolkit_core.err_usage_flags('flag.invalid', err.msg())
			return render_error(e, mode)
		}
		report := agent_toolkit_core.run_uninstall(opts)
		return render(agent_toolkit_core.uninstall_result(report), mode)
	}
	if cmd_name == 'diff' {
		opts := parse_diff_options(rest)
		report := agent_toolkit_core.run_diff(opts)
		return render(agent_toolkit_core.diff_result(report), mode)
	}
	if cmd_name == 'update' {
		opts := parse_update_options(rest) or {
			e := agent_toolkit_core.err_usage_flags('flag.invalid', err.msg())
			return render_error(e, mode)
		}
		report := agent_toolkit_core.run_update(opts)
		return render(agent_toolkit_core.update_result(report), mode)
	}
	if cmd_name == 'skills' {
		opts := parse_skills_options(rest) or {
			e := agent_toolkit_core.err_usage_flags('flag.invalid', err.msg())
			return render_error(e, mode)
		}
		report := agent_toolkit_core.run_skills(opts)
		return render(agent_toolkit_core.skills_result(report), mode)
	}
	if cmd_name == 'mcp' {
		opts := parse_mcp_options(rest)
		report := agent_toolkit_core.run_mcp(opts)
		return render(agent_toolkit_core.mcp_result(report), mode)
	}
	if cmd_name == 'plugin' {
		opts := parse_plugin_options(rest)
		report := agent_toolkit_core.run_plugin(opts)
		return render(agent_toolkit_core.plugin_result(report), mode)
	}
	if cmd_name == 'ci-wait' {
		opts := parse_ci_wait_options(rest) or {
			e := agent_toolkit_core.err_usage_flags('flag.invalid', err.msg())
			return render_error(e, mode)
		}
		report := agent_toolkit_core.ci_wait_cmd(opts.repo, opts.pr, opts.timeout_secs)
		code := render(agent_toolkit_core.ci_wait_result(report), mode)
		// Preserve bin/ci-wait exit codes (0 pass, 1 fail, 2 timeout/usage).
		if report.data['exit_code'] != '' {
			want := report.data['exit_code'].int()
			if report.ok {
				return 0
			}
			if want == 1 || want == 2 {
				return want
			}
		}
		return code
	}
	if cmd_name == 'completion' {
		return run_completion(rest)
	}
	if cmd_name == 'insights' {
		mut opts := parse_insights_options(rest)
		if mode == .json {
			opts = agent_toolkit_core.InsightsOptions{
				...opts
				json_mode: true
			}
		}
		report := agent_toolkit_core.run_insights(opts)
		return render(agent_toolkit_core.insights_result(report), mode)
	}
	return render(agent_toolkit_core.not_implemented_result(cmd_name), mode)
}

fn flag_allowed_on(cmd cli.Command, a string) bool {
	if a in ['-h', '--help', '--json', '--quiet'] {
		return true
	}
	if flag_listed(cmd.flags, a) {
		return true
	}
	for sub in cmd.commands {
		if flag_listed(sub.flags, a) {
			return true
		}
	}
	return false
}

fn flag_listed(flags []cli.Flag, a string) bool {
	for f in flags {
		long := '--${f.name}'
		if a == long || a.starts_with('${long}=') {
			return true
		}
		if f.abbrev.len > 0 {
			short := '-${f.abbrev}'
			if a == short || a.starts_with('${short}=') {
				return true
			}
		}
	}
	return false
}

fn mode_from_argv(argv []string) agent_toolkit_core.RenderMode {
	for a in argv {
		if a == '--json' {
			return .json
		}
		if a == '--quiet' {
			return .quiet
		}
	}
	return .human
}

// grouped_help renders root help from the cli.Command tree (Consumer / Advanced groups).
pub fn grouped_help() string {
	return grouped_help_from(build_root_command())
}

fn grouped_help_from(root cli.Command) string {
	ver := agent_toolkit_core.resolve_toolkit_version()
	mut out := 'agent-toolkit — Composable AI agent toolkit CLI (${ver})\n\n'
	out += root.help_message()
	if !out.contains('alias: rollback') {
		out += '\nAliases: uninstall (alias: rollback)\n'
	}
	return out
}

pub fn subcommand_help(name string) string {
	if name == 'build' {
		return 'Usage: agent-toolkit build [--check] [--target TARGET] [--product PRODUCT] [--output DIR] [--json]

Compile canonical capabilities into target artifacts (Tier-1 + remaining emitters).

  --check            Dry-run + compare emitted skills/agents to plugins/ (exit 1 on drift)
  --target TARGET    Target id (default: all implemented emitters)
  --product PRODUCT  Product id (default: all products)
  --output DIR       Output directory (default: <repo>/plugins)
  --json             Structured CommandResult JSON

Examples:
  agent-toolkit build --check
  agent-toolkit build --target cursor --product agent-toolkit-core
  AGENT_TOOLKIT_ROOT=/path/to/checkout agent-toolkit build --check
'
	}
	if name == 'install' {
		return 'Usage: agent-toolkit install [--tools LIST] [--dry-run] [--force] [--offline] [--json]

Install profiles for detected or selected AI tools.

  --tools LIST   Comma-separated tools (default: auto-detect)
                 Valid: claude-code, cursor, opencode, copilot, windsurf, pi, muse-code
  --dry-run      Show what would happen without making changes
  --force        Overwrite existing files without prompting
  --offline      Use only bundled/cached data (skip GitHub Release refresh)
  --json         Structured CommandResult JSON

Examples:
  agent-toolkit install --dry-run --offline
  agent-toolkit install --tools cursor,opencode --offline
'
	}
	if name == 'uninstall' {
		return 'Usage: agent-toolkit uninstall [--tools LIST] [--dry-run] [--rollback] [--json]

Remove agent-toolkit profile files recorded in install receipts.
Alias: rollback

  --tools LIST   Comma-separated tools (default: all with receipts)
  --dry-run      Show what would be removed without deleting
  --rollback     Alias for uninstall (removes toolkit-owned files)
  --json         Structured CommandResult JSON
'
	}
	if name == 'diff' {
		return 'Usage: agent-toolkit diff [--target TARGET] [--product PRODUCT] [--json]

Show what would change between freshly compiled output and plugins/.

  --target TARGET    Target platform (default: Tier-1 cursor/claude-code/opencode)
  --product PRODUCT  Product ID to diff (default: all products)
  --json             Structured CommandResult JSON

Examples:
  agent-toolkit diff --target cursor
  agent-toolkit diff --target claude-code --product agent-toolkit-core
'
	}
	if name == 'update' {
		return 'Usage: agent-toolkit update [--tools LIST] [--check] [--pin VERSION] [--json]

Refresh installed profiles from toolkit capability data (not binary self-update).

  --tools LIST   Comma-separated tools (default: auto-detect installed)
  --check        Dry-run — show what would change without writing
  --pin VERSION  Download capability data for a release before updating
  --json         Structured CommandResult JSON

Examples:
  agent-toolkit update --check
  agent-toolkit update --tools cursor,opencode
'
	}
	if name == 'doctor' {
		return 'Usage: agent-toolkit doctor [--fix] [--provenance] [--json]

Read-only health checks by default. --fix allowlists profile refresh only.

  --fix          Attempt auto-repair for missing profiles (runs capability update)
  --provenance   Report capabilities/upstream.lock SHA + expiry (full provenance)
  --json         Structured CommandResult JSON

Exit codes:
  0  no errors detected
  1  one or more errors detected
'
	}
	if name == 'inventory' {
		return 'Usage: agent-toolkit inventory [--json]

List canonical skills, agents, and products from the toolkit tree.

  --json  Structured CommandResult JSON (counts in data)

Set AGENT_TOOLKIT_ROOT to the checkout or wheel data directory if auto-detect fails.
'
	}
	if name == 'matrix' {
		return 'Usage: agent-toolkit matrix [--json]

Print docs/research/platform-capability-matrix.md from the toolkit tree.

  --json  Structured CommandResult JSON

If the matrix file is missing, prints where it is expected (research pipeline).
'
	}
	if name == 'insights' {
		return insights_help_text()
	}
	if name == 'ci-wait' {
		return agent_toolkit_core.ci_wait_help_text()
	}
	if name == 'skills' {
		return agent_toolkit_core.skills_help_text()
	}
	if name == 'mcp' {
		return agent_toolkit_core.mcp_help_text()
	}
	if name == 'plugin' {
		return agent_toolkit_core.plugin_help_text()
	}
	if name == 'completion' {
		return completion_help_text()
	}
	mut c := cli.Command{
		name: name
		description: '${name} — not implemented in the product V CLI (see docs/v/advanced-command-disposition.md)'
	}
	c.setup()
	return c.help_message()
}

fn insights_subcommand(args []string) string {
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--days', '--output'] {
			// flag with value: skip value if next token is not a flag
			if i + 1 < args.len && !args[i + 1].starts_with('-') {
				i += 2
				continue
			}
			i++
			continue
		}
		if a.starts_with('--days=') || a.starts_with('--output=') {
			i++
			continue
		}
		if a.starts_with('-') {
			i++
			continue
		}
		return a
	}
	return ''
}

fn insights_help_text() string {
	return agent_toolkit_core.insights_help_text()
}
