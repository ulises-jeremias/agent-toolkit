module agent_toolkit_cli

import agent_toolkit_core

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
