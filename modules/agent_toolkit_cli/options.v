module agent_toolkit_cli

import agent_toolkit_core
import agent_toolkit_server
import os

pub struct GuiOptions {
pub:
	install  bool
	run      bool
	headless bool
	prefix   string
	force    bool
	dry_run  bool
	yes      bool
}

pub fn parse_gui_options(args []string) GuiOptions {
	mut install := false
	mut run := false
	mut headless := false
	mut prefix := ''
	mut force := false
	mut dry_run := false
	mut yes := false
	mut i := 0
	for i < args.len {
		a := args[i]
		if a == '--install' {
			install = true
			i++
			continue
		}
		if a == '--run' {
			run = true
			i++
			continue
		}
		if a == '--headless' {
			headless = true
			i++
			continue
		}
		if a == '--force' || a == '--yes' {
			force = true
			yes = true
			i++
			continue
		}
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--prefix' && i + 1 < args.len {
			prefix = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--prefix=') {
			prefix = a.all_after('=')
			i++
			continue
		}
		if a in ['--json', '--quiet'] {
			i++
			continue
		}
		i++
	}
	// default: run if no explicit install
	if !install && !run && !dry_run {
		run = true
	}
	return GuiOptions{
		install: install
		run: run
		headless: headless
		prefix: prefix
		force: force
		dry_run: dry_run
		yes: yes
	}
}

fn parse_doctor_options(args []string) agent_toolkit_core.DoctorOptions {
	mut fix := false
	mut provenance := false
	mut security := false
	mut workspace_path := ''
	mut i := 0
	for i < args.len {
		a := args[i]
		if a == '--fix' {
			fix = true
		} else if a == '--provenance' {
			provenance = true
		} else if a == '--security' {
			security = true
		} else if a == '--workspace' && i + 1 < args.len {
			workspace_path = args[i + 1]
			i += 2
			continue
		} else if a.starts_with('--workspace=') {
			workspace_path = a.all_after('=')
		}
		i++
	}
	return agent_toolkit_core.DoctorOptions{
		fix: fix
		provenance: provenance
		security: security
		workspace_path: workspace_path
	}
}

fn parse_build_options(args []string) agent_toolkit_core.BuildOptions {
	mut check := false
	mut write_files := true
	mut target := ''
	mut product := ''
	mut output_dir := ''
	mut i := 0
	for i < args.len {
		a := args[i]
		if a == '--check' {
			check = true
			write_files = false
			i++
			continue
		}
		if a == '--target' && i + 1 < args.len {
			target = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--target=') {
			target = a.all_after('=')
			i++
			continue
		}
		if a == '--product' && i + 1 < args.len {
			product = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--product=') {
			product = a.all_after('=')
			i++
			continue
		}
		if a == '--output' && i + 1 < args.len {
			output_dir = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--output=') {
			output_dir = a.all_after('=')
			i++
			continue
		}
		i++
	}
	return agent_toolkit_core.BuildOptions{
		check: check
		target: target
		product: product
		output_dir: output_dir
		write_files: write_files
	}
}

fn parse_install_options(args []string) !agent_toolkit_core.InstallOptions {
	mut dry_run := false
	mut force := false
	mut offline := false
	mut tools_raw := ''
	mut skills_raw := ''
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--json', '--quiet'] {
			i++
			continue
		}
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--force' {
			force = true
			i++
			continue
		}
		if a == '--offline' {
			offline = true
			i++
			continue
		}
		if a == '--skills' {
			if i + 1 >= args.len {
				return error('--skills requires an argument')
			}
			skills_raw = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--skills=') {
			skills_raw = a.all_after('=')
			i++
			continue
		}
		if a == '--tools' {
			if i + 1 >= args.len {
				return error('--tools requires an argument')
			}
			tools_raw = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--tools=') {
			tools_raw = a.all_after('=')
			i++
			continue
		}
		i++
	}
	mut tools := []string{}
	if tools_raw.len > 0 {
		for part in tools_raw.split(',') {
			t := part.trim_space()
			if t.len > 0 {
				tools << t
			}
		}
	}
	mut skills := []string{}
	if skills_raw.len > 0 {
		for part in skills_raw.split(',') {
			s := part.trim_space()
			if s.len > 0 {
				skills << s
			}
		}
	}
	return agent_toolkit_core.InstallOptions{
		tools: tools
		skills: skills
		dry_run: dry_run
		force: force
		offline: offline
	}
}

fn parse_uninstall_options(args []string) !agent_toolkit_core.UninstallOptions {
	mut dry_run := false
	mut tools_raw := ''
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--json', '--quiet'] {
			i++
			continue
		}
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--rollback' {
			// Alias semantics: uninstall with side effects (not dry-run).
			dry_run = false
			i++
			continue
		}
		if a == '--tools' {
			if i + 1 >= args.len {
				return error('--tools requires an argument')
			}
			tools_raw = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--tools=') {
			tools_raw = a.all_after('=')
			i++
			continue
		}
		i++
	}
	mut tools := []string{}
	if tools_raw.len > 0 {
		for part in tools_raw.split(',') {
			t := part.trim_space()
			if t.len > 0 {
				tools << t
			}
		}
	}
	return agent_toolkit_core.UninstallOptions{
		tools: tools
		dry_run: dry_run
	}
}

fn parse_diff_options(args []string) agent_toolkit_core.DiffOptions {
	mut target := ''
	mut product := ''
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--json', '--quiet'] {
			i++
			continue
		}
		if a == '--target' && i + 1 < args.len {
			target = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--target=') {
			target = a.all_after('=')
			i++
			continue
		}
		if a == '--product' && i + 1 < args.len {
			product = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--product=') {
			product = a.all_after('=')
			i++
			continue
		}
		i++
	}
	return agent_toolkit_core.DiffOptions{
		target: target
		product: product
	}
}

fn parse_update_options(args []string) !agent_toolkit_core.UpdateOptions {
	mut check_only := false
	mut tools_raw := ''
	mut pin := ''
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--json', '--quiet'] {
			i++
			continue
		}
		if a == '--check' {
			check_only = true
			i++
			continue
		}
		if a == '--tools' {
			if i + 1 >= args.len {
				return error('--tools requires an argument')
			}
			tools_raw = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--tools=') {
			tools_raw = a.all_after('=')
			i++
			continue
		}
		if a == '--pin' {
			if i + 1 >= args.len {
				return error('--pin requires an argument')
			}
			pin = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--pin=') {
			pin = a.all_after('=')
			i++
			continue
		}
		i++
	}
	mut tools := []string{}
	if tools_raw.len > 0 {
		for part in tools_raw.split(',') {
			t := part.trim_space()
			if t.len > 0 {
				tools << t
			}
		}
	}
	return agent_toolkit_core.UpdateOptions{
		tools: tools
		check_only: check_only
		pin: pin
	}
}

fn parse_skills_options(args []string) !agent_toolkit_core.SkillsOptions {
	mut sub := ''
	mut domain := ''
	mut tools_raw := ''
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--json', '--quiet'] {
			i++
			continue
		}
		if a == '--domain' {
			if i + 1 >= args.len {
				return error('--domain requires an argument')
			}
			domain = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--domain=') {
			domain = a.all_after('=')
			i++
			continue
		}
		if a == '--tools' {
			if i + 1 >= args.len {
				return error('--tools requires an argument')
			}
			tools_raw = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--tools=') {
			tools_raw = a.all_after('=')
			i++
			continue
		}
		if !a.starts_with('-') && sub.len == 0 {
			sub = a
			i++
			continue
		}
		i++
	}
	mut tools := []string{}
	if tools_raw.len > 0 {
		for part in tools_raw.split(',') {
			t := part.trim_space()
			if t.len > 0 {
				tools << t
			}
		}
	}
	return agent_toolkit_core.SkillsOptions{
		subcommand: sub
		domain: domain
		tools: tools
	}
}

fn parse_mcp_options(args []string) agent_toolkit_core.McpOptions {
	mut sub := ''
	mut provider := ''
	mut offline := false
	for a in args {
		if a in ['--json', '--quiet'] {
			continue
		}
		if a == '--offline' {
			offline = true
			continue
		}
		if a.starts_with('-') {
			continue
		}
		if sub.len == 0 {
			sub = a
			continue
		}
		if provider.len == 0 {
			provider = a
		}
	}
	return agent_toolkit_core.McpOptions{
		subcommand: sub
		provider: provider
		offline: offline
	}
}

fn parse_workspace_options(args []string) !agent_toolkit_core.WorkspaceOptions {
	mut sub := ''
	mut dir := ''
	mut name := ''
	mut workspace_path := ''
	mut explain := false
	mut json_out := false
	mut arg := ''
	mut profile := ''
	mut pack := ''
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--json', '--quiet'] {
			if a == '--json' {
				json_out = true
			}
			i++
			continue
		}
		if a == '--explain' {
			explain = true
			i++
			continue
		}
		if a in ['--dir', '--name', '--workspace', '--profile', '--pack'] {
			if i + 1 >= args.len {
				return error('${a} requires an argument')
			}
			val := args[i + 1]
			match a {
				'--dir' {
					dir = val
				}
				'--name' {
					name = val
				}
				'--workspace' {
					workspace_path = val
				}
				'--profile' {
					profile = val
				}
				'--pack' {
					pack = val
				}
				else {}
			}
			i += 2
			continue
		}
		if a.starts_with('--dir=') {
			dir = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--name=') {
			name = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--workspace=') {
			workspace_path = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--profile=') {
			profile = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--pack=') {
			pack = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('-') {
			i++
			continue
		}
		if sub.len == 0 {
			sub = a
			i++
			continue
		}
		if arg.len == 0 {
			arg = a
		}
		i++
	}
	return agent_toolkit_core.WorkspaceOptions{
		subcommand: sub
		dir: dir
		name: name
		workspace_path: workspace_path
		explain: explain
		json_out: json_out
		arg: arg
		profile: profile
		pack: pack
	}
}

fn parse_project_options(args []string) !agent_toolkit_core.ProjectOptions {
	mut sub := ''
	mut workspace_path := ''
	mut arg := ''
	mut ssh := false
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--json', '--quiet'] {
			i++
			continue
		}
		if a == '--ssh' {
			ssh = true
			i++
			continue
		}
		if a == '--workspace' || a == '--repo' {
			if i + 1 >= args.len {
				return error('${a} requires an argument')
			}
			workspace_path = args[i + 1]
			i += 2
			continue
		}
		if a == '-C' || a == '--C' {
			if i + 1 >= args.len {
				return error('${a} requires an argument')
			}
			workspace_path = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--workspace=') {
			workspace_path = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--repo=') {
			workspace_path = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('-C=') || a.starts_with('--C=') {
			workspace_path = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('-') {
			i++
			continue
		}
		if sub.len == 0 {
			sub = a
			i++
			continue
		}
		if arg.len == 0 {
			arg = a
		}
		i++
	}
	return agent_toolkit_core.ProjectOptions{
		subcommand: sub
		workspace_path: workspace_path
		arg: arg
		ssh: ssh
	}
}

fn parse_dc_options(args []string) !agent_toolkit_core.DevcompanionOptions {
	mut sub := ''
	mut workspace_path := ''
	mut project := ''
	mut template := ''
	mut request := ''
	mut job_id := ''
	mut no_llm := false
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--json', '--quiet'] {
			i++
			continue
		}
		if a == '--no-llm' {
			no_llm = true
			i++
			continue
		}
		if a in ['--template', '-t', '--request', '-r', '--id', '--workspace'] {
			if i + 1 >= args.len {
				return error('${a} requires an argument')
			}
			val := args[i + 1]
			match a {
				'--template', '-t' {
					template = val
				}
				'--request', '-r' {
					request = val
				}
				'--id' {
					job_id = val
				}
				'--workspace' {
					workspace_path = val
				}
				else {}
			}
			i += 2
			continue
		}
		if a.starts_with('--template=') {
			template = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--request=') {
			request = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--id=') {
			job_id = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--workspace=') {
			workspace_path = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('-') {
			i++
			continue
		}
		if sub.len == 0 {
			sub = a
			i++
			continue
		}
		if sub == 'queue' && project.len == 0 {
			project = a
		} else if sub == 'done' && job_id.len == 0 {
			job_id = a
		}
		i++
	}
	mut arg := project
	if sub == 'done' && job_id.len > 0 {
		arg = job_id
	}
	return agent_toolkit_core.DevcompanionOptions{
		subcommand: sub
		workspace_path: workspace_path
		arg: arg
		template: template
		request: request
		job_id: job_id
		no_llm: no_llm
	}
}

fn parse_loop_options(args []string) !agent_toolkit_core.LoopOptions {
	mut sub := ''
	mut workspace_path := ''
	mut name := ''
	mut custom_name := ''
	mut force := false
	mut quiet := false
	mut runner := ''
	mut model := ''
	mut model_tier := ''
	mut effort := ''
	mut advisor_gate := ''
	mut pack := ''
	mut workflow_path := ''
	mut no_llm := false
	mut dry_run := false
	mut cron := ''
	mut list_mode := false
	mut remove_mode := false
	mut status_mode := false
	mut platform := ''
	mut i := 0
	for i < args.len {
		a := args[i]
		if a == '--json' {
			i++
			continue
		}
		if a == '--quiet' {
			quiet = true
			i++
			continue
		}
		if a == '--force' {
			force = true
			i++
			continue
		}
		if a == '--no-llm' {
			no_llm = true
			i++
			continue
		}
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--list' {
			list_mode = true
			i++
			continue
		}
		if a == '--remove' {
			remove_mode = true
			i++
			continue
		}
		if a == '--status' {
			status_mode = true
			i++
			continue
		}
		if a in ['--name', '--runner', '--model', '--model-tier', '--effort', '--advisor-gate', '--pack', '--workflow', '--workspace', '--cron', '--platform'] {
			if i + 1 >= args.len {
				return error('${a} requires an argument')
			}
			val := args[i + 1]
			match a {
				'--name' {
					custom_name = val
				}
				'--runner' {
					runner = val
				}
				'--model' {
					model = val
				}
				'--model-tier' {
					model_tier = val
				}
				'--effort' {
					effort = val
				}
				'--advisor-gate' {
					advisor_gate = val
				}
				'--pack' {
					pack = val
				}
				'--workflow' {
					workflow_path = val
				}
				'--workspace' {
					workspace_path = val
				}
				'--cron' {
					cron = val
				}
				'--platform' {
					platform = val
				}
				else {}
			}
			i += 2
			continue
		}
		if a.starts_with('--name=') {
			custom_name = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--runner=') {
			runner = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--model=') {
			model = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--model-tier=') {
			model_tier = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--effort=') {
			effort = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--advisor-gate=') {
			advisor_gate = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--pack=') {
			pack = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--workflow=') {
			workflow_path = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--workspace=') {
			workspace_path = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--cron=') {
			cron = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--platform=') {
			platform = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('-') {
			i++
			continue
		}
		if sub.len == 0 {
			sub = a
			i++
			continue
		}
		if name.len == 0 {
			name = a
		}
		i++
	}
	if no_llm && runner.len == 0 {
		runner = 'skeleton'
	}
	return agent_toolkit_core.LoopOptions{
		subcommand: sub
		workspace_path: workspace_path
		name: name
		custom_name: custom_name
		force: force
		quiet: quiet
		runner: runner
		model: model
		model_tier: model_tier
		effort: effort
		advisor_gate: advisor_gate
		pack: pack
		workflow_path: workflow_path
		no_llm: no_llm
		dry_run: dry_run
		cron: cron
		list_mode: list_mode
		remove_mode: remove_mode
		status_mode: status_mode
		platform: platform
	}
}

fn parse_ci_wait_options(args []string) !agent_toolkit_core.CiWaitOptions {
	mut repo := ''
	mut pr := ''
	mut timeout_secs := 0
	mut positionals := []string{}
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--repo', '--pr', '--timeout'] {
			if i + 1 >= args.len {
				return error('${a} requires an argument')
			}
			val := args[i + 1]
			match a {
				'--repo' {
					repo = val
				}
				'--pr' {
					pr = val
				}
				'--timeout' {
					timeout_secs = val.int()
				}
				else {}
			}
			i += 2
			continue
		}
		if a.starts_with('--repo=') {
			repo = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--pr=') {
			pr = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--timeout=') {
			timeout_secs = a.all_after('=').int()
			i++
			continue
		}
		if a.starts_with('-') {
			i++
			continue
		}
		positionals << a
		i++
	}
	// Positional form mirrors bin/ci-wait: `ci-wait <repo> <pr>`.
	if repo == '' && positionals.len > 0 {
		repo = positionals[0]
	}
	if pr == '' && positionals.len > 1 {
		pr = positionals[1]
	}
	return agent_toolkit_core.CiWaitOptions{
		repo: repo
		pr: pr
		timeout_secs: timeout_secs
	}
}

fn parse_swarm_options(args []string) !agent_toolkit_core.SwarmOptions {
	mut sub := ''
	mut workspace_path := ''
	mut workspace_alias := ''
	mut run_id := ''
	mut gate_id := ''
	mut recipe := ''
	mut backend := ''
	mut runner := ''
	mut model_profile := ''
	mut reason := ''
	mut dry_run := false
	mut force := false
	mut attach := false
	mut no_attach := false
	mut attach_set := false
	mut to_recipe := ''
	mut request_file := ''
	mut issue_ref := ''
	mut base_ref := ''
	mut json_output := false
	mut task_parts := []string{}
	mut handoff_sub := ''
	mut htype := ''
	mut from_role := ''
	mut to_role := ''
	mut priority := 10
	mut artifact := ''
	mut commit := ''
	mut branch := ''
	mut blocking := false
	mut act := ''
	mut max_hops := 0
	mut role := ''
	mut handoff_id := ''
	mut older_than := ''
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--help', '-h', 'help'] && sub in ['prune', 'cleanup'] {
			handoff_sub = 'help'
			i++
			continue
		}
		if a in ['--json', '--quiet'] {
			if a == '--json' {
				json_output = true
			}
			i++
			continue
		}
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--force' {
			force = true
			i++
			continue
		}
		if a == '--attach' {
			attach = true
			attach_set = true
			i++
			continue
		}
		if a == '--no-attach' {
			no_attach = true
			attach_set = true
			i++
			continue
		}
		if a == '--to' && sub == 'promote' {
			if i + 1 >= args.len {
				return error('${a} requires an argument')
			}
			to_recipe = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--to=') && sub == 'promote' {
			to_recipe = a.all_after('=')
			i++
			continue
		}
		if a == '--request-file' {
			if i + 1 >= args.len {
				return error('--request-file requires an argument')
			}
			request_file = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--request-file=') {
			request_file = a.all_after('=')
			i++
			continue
		}
		if a == '--issue' {
			if i + 1 >= args.len {
				return error('--issue requires an argument')
			}
			issue_ref = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--issue=') {
			issue_ref = a.all_after('=')
			i++
			continue
		}
		if a == '--base-ref' {
			if i + 1 >= args.len {
				return error('--base-ref requires an argument')
			}
			base_ref = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--base-ref=') {
			base_ref = a.all_after('=')
			i++
			continue
		}
		if a == '--older-than' || a == '--older_than' {
			if i + 1 >= args.len {
				return error('--older-than requires an argument')
			}
			older_than = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--older-than=') || a.starts_with('--older_than=') {
			older_than = a.all_after('=')
			i++
			continue
		}
		if a == '--run-id' {
			if i + 1 >= args.len {
				return error('--run-id requires an argument')
			}
			run_id = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--run-id=') {
			run_id = a.all_after('=')
			i++
			continue
		}
		if a in ['--type', '--from', '--to', '--artifact', '--commit', '--branch', '--role',
			'--handoff', '--act', '--max-hops'] {
			if i + 1 >= args.len {
				return error('${a} requires an argument')
			}
			val := args[i + 1]
			match a {
				'--type' {
					htype = val
				}
				'--from' {
					from_role = val
				}
				'--to' {
					to_role = val
				}
				'--artifact' {
					artifact = val
				}
				'--commit' {
					commit = val
				}
				'--branch' {
					branch = val
				}
				'--role' {
					role = val
				}
				'--handoff' {
					handoff_id = val
				}
				'--act' {
					act = val
				}
				'--max-hops' {
					max_hops = val.int()
				}
				else {}
			}
			i += 2
			continue
		}
		if a.starts_with('--act=') {
			act = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--max-hops=') {
			max_hops = a.all_after('=').int()
			i++
			continue
		}
		if a.starts_with('--type=') {
			htype = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--from=') {
			from_role = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--to=') {
			to_role = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--artifact=') {
			artifact = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--commit=') {
			commit = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--branch=') {
			branch = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--role=') {
			role = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--handoff=') {
			handoff_id = a.all_after('=')
			i++
			continue
		}
		if a == '--priority' {
			if i + 1 >= args.len {
				return error('--priority requires an argument')
			}
			priority = args[i + 1].int()
			i += 2
			continue
		}
		if a.starts_with('--priority=') {
			priority = a.all_after('=').int()
			i++
			continue
		}
		if a == '--blocking' {
			blocking = true
			i++
			continue
		}
		if a in ['-C', '--C'] {
			if i + 1 >= args.len {
				return error('${a} requires an argument')
			}
			workspace_alias = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('-C=') || a.starts_with('--C=') {
			workspace_alias = a.all_after('=')
			i++
			continue
		}
		if a in ['--recipe', '--backend', '--ui', '--workspace', '--reason', '--runner',
			'--model-profile', '--profile', '--repo'] {
			if i + 1 >= args.len {
				return error('${a} requires an argument')
			}
			val := args[i + 1]
			match a {
				'--recipe' {
					recipe = val
				}
				'--backend' {
					backend = val
				}
				'--ui' {
					backend = val
				}
				'--workspace' {
					workspace_path = val
				}
				'--repo' {
					workspace_alias = val
				}
				'--reason' {
					reason = val
				}
				'--runner' {
					runner = val
				}
				'--model-profile' {
					model_profile = val
				}
				'--profile' {
					model_profile = val
				}
				else {}
			}
			i += 2
			continue
		}
		if a.starts_with('--recipe=') {
			recipe = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--backend=') || a.starts_with('--ui=') {
			backend = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--runner=') {
			runner = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--model-profile=') {
			model_profile = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--profile=') {
			model_profile = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--workspace=') {
			workspace_path = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--repo=') {
			workspace_alias = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--reason=') {
			reason = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--base-ref=') {
			base_ref = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('-') {
			i++
			continue
		}
		if sub.len == 0 {
			sub = a
			// Python parity: `swarm ls` was an accepted alias for `swarm list` (fbb2280).
			if a == 'ls' {
				sub = 'list'
			}
			i++
			continue
		}
		if sub in ['handoff', 'task'] && handoff_sub.len == 0 {
			handoff_sub = a
			i++
			continue
		}
		if sub == 'init' {
			task_parts << a
			i++
			continue
		}
		if run_id.len == 0 {
			run_id = a
			i++
			continue
		}
		if gate_id.len == 0 && sub in ['approve', 'reject'] {
			gate_id = a
			i++
			continue
		}
		if role.len == 0 && sub in ['activate', 'deactivate'] {
			role = a
			i++
			continue
		}
		if sub == 'logs' && role.len == 0 {
			role = a
			i++
			continue
		}
		if to_recipe.len == 0 && sub == 'promote' && gate_id.len == 0 {
			if a in ['pair', 'team', 'full'] {
				to_recipe = a
				i++
				continue
			}
		}
		task_parts << a
		i++
	}
	if workspace_path.len == 0 && workspace_alias.len > 0 {
		workspace_path = workspace_alias
	}
	if base_ref.len == 0 {
		base_ref = 'HEAD'
	}
	mut task := task_parts.join(' ')
	if sub == 'start' && task.len == 0 {
		task = run_id
		run_id = ''
	}
	// precedence: positional task > request_file > issue (Python _resolve_task_text)
	if task.len == 0 && request_file.len > 0 {
		if !os.is_file(request_file) {
			return error('--request-file not found: ${request_file}')
		}
		task = os.read_file(request_file) or {
			return error('--request-file not found: ${request_file}')
		}
	} else if task.len == 0 && issue_ref.len > 0 {
		task = 'Implement issue ${issue_ref}'
	}
	// Normalize `swarm recipe show <name>` alias to `swarm recipes <name>` (Python parity)
	if sub == 'recipe' {
		if run_id == 'show' {
			if task.len > 0 {
				run_id = task
				task = ''
			} else if gate_id.len > 0 {
				run_id = gate_id
				gate_id = ''
			} else {
				run_id = ''
			}
		} else if run_id == 'list' {
			// Python parity: `recipe list` routed to the recipes list (fbb2280 cmd_recipes).
			run_id = ''
		}
		sub = 'recipes'
	}
	// also handle `swarm recipes show <name>` typo alias
	if sub == 'recipes' && run_id == 'show' && task.len > 0 {
		run_id = task
		task = ''
	}
	// attach defaults to true for start unless explicitly disabled
	if sub == 'start' && !attach_set && !dry_run {
		attach = true
	}
	return agent_toolkit_core.SwarmOptions{
		subcommand: sub
		workspace_path: workspace_path
		run_id: run_id
		gate_id: gate_id
		recipe: recipe
		backend: backend
		runner: runner
		model_profile: model_profile
		task: task
		reason: reason
		dry_run: dry_run
		force: force
		attach: attach
		no_attach: no_attach
		request_file: request_file
		issue_ref: issue_ref
		base_ref: base_ref
		json_output: json_output
		handoff_sub: handoff_sub
		htype: htype
		from_role: from_role
		to_role: to_role
		priority: priority
		artifact: artifact
		commit: commit
		branch: branch
		blocking: blocking
		act: act
		max_hops: max_hops
		role: role
		handoff_id: handoff_id
		to_recipe: to_recipe
		older_than: older_than
	}
}

fn parse_plugin_options(args []string) agent_toolkit_core.PluginOptions {
	mut sub := ''
	for a in args {
		if a in ['--json', '--quiet'] {
			continue
		}
		if a.starts_with('-') {
			continue
		}
		if sub.len == 0 {
			sub = a
		}
	}
	return agent_toolkit_core.PluginOptions{
		subcommand: sub
	}
}

fn parse_memory_options(args []string) !agent_toolkit_core.MemoryOptions {
	mut sub := ''
	mut entry_type := ''
	mut title := ''
	mut workspace_path := ''
	mut fix := false
	mut stale_after := 0
	mut done := false
	mut compact := false
	mut limit := 0
	mut layer := ''
	mut rest := []string{}
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--json', '--quiet'] {
			i++
			continue
		}
		if a == '--fix' {
			fix = true
			i++
			continue
		}
		if a == '--done' {
			done = true
			i++
			continue
		}
		if a == '--compact' {
			compact = true
			i++
			continue
		}
		if a in ['--type', '--title', '--workspace', '--stale-after', '--limit', '--layer'] {
			if i + 1 >= args.len {
				return error('${a} requires an argument')
			}
			val := args[i + 1]
			match a {
				'--type' {
					entry_type = val
				}
				'--title' {
					title = val
				}
				'--workspace' {
					workspace_path = val
				}
				'--stale-after' {
					stale_after = val.int()
				}
				'--limit' {
					limit = val.int()
				}
				'--layer' {
					layer = val
				}
				else {}
			}
			i += 2
			continue
		}
		if a.starts_with('--type=') {
			entry_type = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--title=') {
			title = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--workspace=') {
			workspace_path = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--stale-after=') {
			stale_after = a.all_after('=').int()
			i++
			continue
		}
		if a.starts_with('--limit=') {
			limit = a.all_after('=').int()
			i++
			continue
		}
		if a.starts_with('--layer=') {
			layer = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('-') {
			i++
			continue
		}
		if sub.len == 0 {
			sub = a
			i++
			continue
		}
		rest << a
		i++
	}
	return agent_toolkit_core.MemoryOptions{
		subcommand: sub
		entry_type: entry_type
		title: title
		content: rest.join(' ')
		query: rest.join(' ')
		workspace_path: workspace_path
		fix: fix
		stale_after: stale_after
		show_done: done
		compact: compact
		limit: limit
		layer: layer
	}
}

fn parse_serve_options(args []string) !agent_toolkit_server.ServeOptions {
	mut host := ''
	mut port := 0
	mut allow_remote := false
	mut auth_token := os.getenv('AGENT_TOOLKIT_TOKEN')
	mut no_browser := false
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--json', '--quiet'] {
			i++
			continue
		}
		if a == '--no-browser' {
			no_browser = true
			i++
			continue
		}
		if a == '--allow-remote' {
			allow_remote = true
			i++
			continue
		}
		if a in ['--host', '--port', '--auth-token'] {
			if i + 1 >= args.len {
				return error('${a} requires an argument')
			}
			val := args[i + 1]
			match a {
				'--host' {
					host = val
				}
				'--port' {
					port = val.int()
				}
				'--auth-token' {
					auth_token = val
				}
				else {}
			}
			i += 2
			continue
		}
		if a.starts_with('--host=') {
			host = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('--port=') {
			port = a.all_after('=').int()
			i++
			continue
		}
		if a.starts_with('--auth-token=') {
			auth_token = a.all_after('=')
			i++
			continue
		}
		i++
	}
	return agent_toolkit_server.ServeOptions{
		host: host
		port: port
		allow_remote: allow_remote
		auth_token: auth_token
		open_browser: !no_browser
	}
}

fn parse_insights_options(args []string) agent_toolkit_core.InsightsOptions {
	mut tool := ''
	mut days := 0
	mut output := ''
	mut no_llm := false
	mut json_mode := false
	mut i := 0
	for i < args.len {
		a := args[i]
		if a == '--json' {
			json_mode = true
			i++
			continue
		}
		if a == '--quiet' {
			i++
			continue
		}
		if a == '--no-llm' {
			no_llm = true
			i++
			continue
		}
		if a == '--days' {
			if i + 1 < args.len {
				days = args[i + 1].int()
			}
			i += 2
			continue
		}
		if a.starts_with('--days=') {
			days = a.all_after('=').int()
			i++
			continue
		}
		if a == '--output' {
			if i + 1 < args.len {
				output = args[i + 1]
				i += 2
				continue
			}
			i++
			continue
		}
		if a.starts_with('--output=') {
			output = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('-') {
			i++
			continue
		}
		if tool.len == 0 {
			tool = a.to_lower()
			i++
			continue
		}
		i++
	}
	if tool.len == 0 {
		tool = 'all'
	}
	return agent_toolkit_core.InsightsOptions{
		tool: tool
		days: days
		output: output
		json_mode: json_mode
		no_llm: no_llm
	}
}
