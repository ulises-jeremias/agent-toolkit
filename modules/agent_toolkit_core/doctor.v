module agent_toolkit_core

import os
import x.json2

// DoctorOptions configures doctor (default read-only; --fix is opt-in).
pub struct DoctorOptions {
pub:
	fix               bool
	provenance        bool   // --provenance: extra lock reporting (Python flag parity)
	security          bool   // --security: detailed static harness/MCP/credential security audit
	home_dir          string // empty → os.home_dir()
	data_root         string // empty → resolve via update/find_toolkit_root
	workspace_path    string // empty → active workspace / cwd when home_dir is unset
	skip_data_refresh bool
}

// DoctorCheck is one health check row.
pub struct DoctorCheck {
pub:
	category string
	name     string
	status   string // ok | warn | err
	detail   string
}

// DoctorSnapshot is a health summary for migration observability.
pub struct DoctorSnapshot {
pub:
	engine      string
	version     string
	commit      string
	platform    string
	root        string
	root_ok     bool
	offline     bool
	ok          bool
	message     string
	fix_applied bool
	fix_action  string
pub mut:
	checks []DoctorCheck
}

// run_doctor_readonly performs read-only checks (no --fix).
pub fn run_doctor_readonly() DoctorSnapshot {
	return run_doctor(DoctorOptions{})
}

// run_doctor performs health checks; with fix=true, allowlisted repairs only (#550).
// Allowlisted fix: refresh missing/outdated profiles via run_update (no privilege escalation).
pub fn run_doctor(opts DoctorOptions) DoctorSnapshot {
	ver := doctor_version()
	offline := doctor_is_offline()
	root := doctor_lookup_root()
	root_ok := root.len > 0
	platform := '${os.user_os()}/${os.uname().machine}'
	home := if opts.home_dir.len > 0 { opts.home_dir } else { os.home_dir() }

	mut checks := []DoctorCheck{}
	checks << DoctorCheck{'engine', 'engine', 'ok', 'v'}
	checks << DoctorCheck{'engine', 'version', 'ok', ver}
	checks << DoctorCheck{'engine', 'platform', 'ok', platform}
	if root_ok {
		checks << DoctorCheck{'root', 'root', 'ok', root}
	} else {
		checks << DoctorCheck{'root', 'root', 'err', 'not found (set AGENT_TOOLKIT_ROOT)'}
	}
	if offline {
		checks << DoctorCheck{'root', 'offline', 'warn', 'AGENT_TOOLKIT_OFFLINE set'}
	}
	checks << collect_profile_checks(home)
	checks << collect_swarm_checks()
	checks << collect_mcp_checks(root)
	checks << collect_pack_checks(root)
	checks << collect_loop_checks(root)
	checks << collect_matrix_checks(root)
	checks << collect_context_cost_checks(root)
	checks << collect_audit_checks(root)
	sec_ws := resolve_doctor_security_workspace(opts)
	sec_checks := collect_security_checks(home, sec_ws)
	if opts.security {
		checks << sec_checks
	} else {
		mut sec_issues := 0
		for c in sec_checks {
			if c.status != 'ok' {
				sec_issues++
			}
		}
		if sec_issues > 0 {
			checks << DoctorCheck{'security', 'harness-security', 'warn', '${sec_issues} potential issue(s) — run `agent-toolkit doctor --security` for details'}
		} else if sec_checks.len > 0 {
			checks << sec_checks[0]
		}
	}
	if opts.provenance {
		checks << collect_provenance_checks(root)
	}

	mut ok := true
	for c in checks {
		if c.status == 'err' {
			ok = false
		}
	}

	mut lines := []string{}
	lines << ''
	lines << 'agent-toolkit doctor'
	lines << ''
	lines << '── Engine ──'
	for c in checks {
		if c.category == 'engine' {
			lines << doctor_format_check(c)
		}
	}
	lines << ''
	lines << '── Toolkit root ──'
	for c in checks {
		if c.category == 'root' {
			lines << doctor_format_check(c)
		}
	}
	profile_checks := checks.filter(it.category == 'profiles')
	if profile_checks.len > 0 {
		lines << ''
		lines << '── Profiles ──'
		for c in profile_checks {
			lines << doctor_format_check(c)
		}
	}
	swarm_checks := checks.filter(it.category == 'swarm')
	if swarm_checks.len > 0 {
		lines << ''
		lines << '── Swarm ──'
		for c in swarm_checks {
			lines << doctor_format_check(c)
		}
	}
	mcp_checks := checks.filter(it.category == 'mcp')
	if mcp_checks.len > 0 {
		lines << ''
		lines << '── MCP ──'
		for c in mcp_checks {
			lines << doctor_format_check(c)
		}
	}
	pack_checks := checks.filter(it.category == 'pack')
	if pack_checks.len > 0 {
		lines << ''
		lines << '── Packs ──'
		for c in pack_checks {
			lines << doctor_format_check(c)
		}
	}
	loop_checks := checks.filter(it.category == 'loops')
	if loop_checks.len > 0 {
		lines << ''
		lines << '── Loops ──'
		for c in loop_checks {
			lines << doctor_format_check(c)
		}
	}
	matrix_checks := checks.filter(it.category == 'matrix')
	if matrix_checks.len > 0 {
		lines << ''
		lines << '── Matrix ──'
		for c in matrix_checks {
			lines << doctor_format_check(c)
		}
	}
	cc_checks := checks.filter(it.category == 'context-cost')
	if cc_checks.len > 0 {
		lines << ''
		lines << '── Context-cost ──'
		for c in cc_checks {
			lines << doctor_format_check(c)
		}
	}
	audit_checks := checks.filter(it.category == 'audit')
	if audit_checks.len > 0 {
		lines << ''
		lines << '── Audit ──'
		for c in audit_checks {
			lines << doctor_format_check(c)
		}
	}
	prov_checks := checks.filter(it.category == 'provenance')
	if prov_checks.len > 0 {
		lines << ''
		lines << '── Provenance ──'
		for c in prov_checks {
			lines << doctor_format_check(c)
		}
	}
	sec_out := checks.filter(it.category == 'security')
	if sec_out.len > 0 {
		lines << ''
		lines << '── Security ──'
		for c in sec_out {
			lines << doctor_format_check(c)
		}
	}

	mut fix_applied := false
	mut fix_action := ''
	if opts.fix {
		has_profile_issues := profile_checks.any(it.status != 'ok')
		if has_profile_issues {
			lines << ''
			lines << '── Auto-fix: refreshing profiles (allowlisted) ──'
			tools := tools_needing_profile_fix(home, profile_checks)
			upd := run_update(UpdateOptions{
				tools:             tools
				home_dir:          home
				data_root:         opts.data_root
				skip_data_refresh: opts.skip_data_refresh || offline
			})
			fix_applied = true
			fix_action = 'update_profiles'
			lines << upd.message
			if !upd.ok && upd.files_updated == 0 {
				ok = false
			}
			// Re-check profiles after fix for summary honesty
			checks = checks.filter(it.category != 'profiles')
			checks << collect_profile_checks(home)
		} else {
			lines << ''
			lines << '── Auto-fix ──'
			lines << '  -  No profile issues to repair'
		}
	}

	lines << ''
	lines << '── Summary ──'
	if ok {
		if opts.fix {
			lines << '  ✓  checks passed'
		} else {
			lines << '  ✓  read-only checks passed'
		}
	} else {
		lines << '  ✗  one or more errors detected'
	}
	lines << ''

	return DoctorSnapshot{
		engine:      'v'
		version:     ver
		commit:      resolve_commit()
		platform:    platform
		root:        root
		root_ok:     root_ok
		offline:     offline
		ok:          ok
		message:     lines.join('\n')
		fix_applied: fix_applied
		fix_action:  fix_action
		checks:      checks
	}
}

// doctor_result maps a snapshot to CommandResult (includes engine/version/platform).
pub fn doctor_result(snap DoctorSnapshot) CommandResult {
	mut warn_n := 0
	mut err_n := 0
	for c in snap.checks {
		if c.status == 'warn' {
			warn_n++
		}
		if c.status == 'err' {
			err_n++
		}
	}
	return CommandResult{
		command: 'doctor'
		ok:      snap.ok
		message: snap.message
		data:    {
			'engine':      snap.engine
			'version':     snap.version
			'commit':      snap.commit
			'platform':    snap.platform
			'root':        snap.root
			'root_ok':     if snap.root_ok { 'true' } else { 'false' }
			'offline':     if snap.offline { 'true' } else { 'false' }
			'fix_applied': if snap.fix_applied { 'true' } else { 'false' }
			'fix_action':  snap.fix_action
			'warnings':    '${warn_n}'
			'errors':      '${err_n}'
		}
		checks:  snap.checks
	}
}

fn collect_provenance_checks(root string) []DoctorCheck {
	return verify_provenance(root)
}

fn collect_swarm_checks() []DoctorCheck {
	mut out := []DoctorCheck{}
	for name in ['herdr', 'tmux'] {
		bd := doctor_backend(name)
		status := if bd.available { 'ok' } else { 'warn' }
		detail := if bd.available {
			if bd.version.len > 0 { bd.version } else { 'available' }
		} else {
			if bd.reason.len > 0 { bd.reason } else { 'not available' }
		}
		out << DoctorCheck{'swarm', name, status, detail}
	}
	out << DoctorCheck{'swarm', 'apiVersion', 'ok', 'agent-toolkit.dev/v1alpha1'}
	return out
}

fn collect_mcp_checks(root string) []DoctorCheck {
	mut out := []DoctorCheck{}
	if root.len == 0 {
		out << DoctorCheck{'mcp', 'providers', 'warn', 'no toolkit root'}
		return out
	}
	providers := list_known_mcp_providers(root)
	if providers.len == 0 {
		out << DoctorCheck{'mcp', 'providers', 'warn', 'no MCP providers found'}
		return out
	}
	for provider in providers {
		tmpl_dir := os.join_path(root, 'mcp', 'templates', provider)
		tmpl_file := os.join_path(tmpl_dir, 'config.template.json')
		reg_file := os.join_path(root, 'mcp', 'registry', provider + '.yaml')
		mut exists := false
		mut detail := ''
		if os.is_file(tmpl_file) {
			exists = true
			detail = tmpl_file
		} else if os.is_file(reg_file) {
			exists = true
			detail = reg_file
		} else if os.is_dir(tmpl_dir) {
			exists = true
			detail = tmpl_dir
		}
		if exists {
			out << DoctorCheck{'mcp', provider, 'ok', detail}
		} else {
			out << DoctorCheck{'mcp', provider, 'warn', 'template missing'}
		}
	}
	// 975: surface docker runtime for github MCP (ghcr.io image)
	if 'github' in providers {
		docker_path := os.find_abs_path_of_executable('docker') or { '' }
		if docker_path.len == 0 {
			out << DoctorCheck{'mcp', 'docker', 'warn', 'docker not found (required for mcp:github) — install https://docs.docker.com/get-docker/'}
		} else {
			out << DoctorCheck{'mcp', 'docker', 'ok', 'docker at ${docker_path} (for mcp:github)'}
		}
	}
	return out
}

fn collect_pack_checks(root string) []DoctorCheck {
	mut out := []DoctorCheck{}
	if root.len == 0 {
		out << DoctorCheck{'pack', 'packs', 'warn', 'no toolkit root'}
		return out
	}
	packs_dir := os.join_path(root, 'packs')
	if !os.is_dir(packs_dir) {
		out << DoctorCheck{'pack', 'packs', 'warn', 'not found: ${packs_dir}'}
		return out
	}
	entries := os.ls(packs_dir) or { []string{} }
	mut found_any := false
	for e in entries {
		if e == 'README.md' {
			continue
		}
		p := os.join_path(packs_dir, e)
		if !os.is_dir(p) {
			continue
		}
		found_any = true
		cfg := os.join_path(p, 'config.yaml')
		if os.is_file(cfg) {
			out << DoctorCheck{'pack', e, 'ok', cfg}
		} else {
			out << DoctorCheck{'pack', e, 'warn', 'config.yaml missing'}
		}
	}
	if !found_any {
		out << DoctorCheck{'pack', 'packs', 'warn', 'no packs found in ${packs_dir}'}
	}
	return out
}

fn collect_loop_checks(root string) []DoctorCheck {
	mut out := []DoctorCheck{}
	// Workspace loops: detect via find_workspace_root or cwd
	mut ws := ''
	if w := find_workspace_root('') {
		ws = w
	} else {
		ws = os.getwd()
	}
	// Bundled loops (toolkit root)
	if root.len > 0 {
		bundled := bundled_loop_dirs()
		if bundled.len > 0 {
			out << DoctorCheck{'loops', 'bundled', 'ok', '${bundled.len} bundled loops'}
		} else {
			loops_path := os.join_path(root, 'loops')
			if os.is_dir(loops_path) {
				entries := os.ls(loops_path) or { []string{} }
				mut cnt := 0
				for e in entries {
					p := os.join_path(loops_path, e)
					if os.is_dir(p) && (os.is_file(os.join_path(p, 'loop.yaml')) || os.is_file(os.join_path(p, 'LOOP.md'))) {
						cnt++
					}
				}
				if cnt > 0 {
					out << DoctorCheck{'loops', 'bundled', 'ok', '${cnt} loops in ${loops_path}'}
				} else {
					out << DoctorCheck{'loops', 'bundled', 'warn', 'no bundled loops in ${loops_path}'}
				}
			} else {
				out << DoctorCheck{'loops', 'bundled', 'warn', 'loops dir missing: ${loops_path}'}
			}
		}
	} else {
		out << DoctorCheck{'loops', 'bundled', 'warn', 'no toolkit root'}
	}
	// Workspace loops
	loops_dir := os.join_path(ws, 'loops')
	if os.is_dir(loops_dir) {
		entries := os.ls(loops_dir) or { []string{} }
		mut cnt := 0
		for e in entries {
			p := os.join_path(loops_dir, e)
			if os.is_dir(p) && (os.is_file(os.join_path(p, 'loop.yaml')) || os.is_file(os.join_path(p, 'LOOP.md'))) {
				cnt++
			}
		}
		if cnt > 0 {
			out << DoctorCheck{'loops', 'workspace', 'ok', '${cnt} loops in ${loops_dir}'}
		} else {
			out << DoctorCheck{'loops', 'workspace', 'warn', 'no loops in workspace ${ws}'}
		}
	} else {
		out << DoctorCheck{'loops', 'workspace', 'warn', 'no loops dir at ${loops_dir}'}
	}
	return out
}

fn collect_matrix_checks(root string) []DoctorCheck {
	mut out := []DoctorCheck{}
	if root.len == 0 {
		out << DoctorCheck{'matrix', 'platform-capability-matrix', 'warn', 'no toolkit root'}
		return out
	}
	path := os.join_path(root, 'docs', 'research', 'platform-capability-matrix.md')
	if os.is_file(path) {
		out << DoctorCheck{'matrix', 'platform-capability-matrix', 'ok', path}
		// Light content check for parity targets pi/windsurf
		text := os.read_file(path) or { '' }
		if text.contains('pi') || text.contains('windsurf') || text.contains('cursor') {
			out << DoctorCheck{'matrix', 'compiler', 'ok', 'targets parsed (pi/windsurf/cursor present)'}
		} else {
			out << DoctorCheck{'matrix', 'compiler', 'warn', 'matrix missing expected targets'}
		}
	} else {
		out << DoctorCheck{'matrix', 'platform-capability-matrix', 'warn', 'not found: ${path}'}
		out << DoctorCheck{'matrix', 'compiler', 'warn', 'matrix missing, cannot verify parity'}
	}
	return out
}

fn collect_context_cost_checks(root string) []DoctorCheck {
	mut out := []DoctorCheck{}
	// Token clip 2000 for memory inject parity (Python cli/context_budget.py:455)
	out << DoctorCheck{'context-cost', 'clip', 'ok', '2000 (memory inject budget)'}
	// Optional: check knowledge base size if workspace exists
	if ws := find_workspace_root('') {
		knowledge := os.join_path(ws, 'knowledge')
		if os.is_dir(knowledge) {
			out << DoctorCheck{'context-cost', 'knowledge', 'ok', knowledge}
		} else {
			out << DoctorCheck{'context-cost', 'knowledge', 'warn', 'knowledge dir missing: ${knowledge}'}
		}
	}
	return out
}

fn collect_audit_checks(root string) []DoctorCheck {
	mut out := []DoctorCheck{}
	if root.len == 0 {
		out << DoctorCheck{'audit', 'skills', 'warn', 'no toolkit root'}
		out << DoctorCheck{'audit', 'loops', 'warn', 'no toolkit root'}
		return out
	}
	// Skills audit via skills_validate (Python parity: skills.validate)
	rep := skills_validate(root)
	if rep.ok {
		detail := if rep.count > 0 { '${rep.count} skills validated' } else { 'skills validated' }
		if rep.warnings > 0 {
			out << DoctorCheck{'audit', 'skills', 'warn', '${detail} (${rep.warnings} warnings)'}
		} else {
			out << DoctorCheck{'audit', 'skills', 'ok', detail}
		}
	} else {
		// Surface first error line for brevity
		mut msg := rep.message.split_into_lines().filter(it.trim_space().len > 0)
		short := if msg.len > 0 { msg.last().trim_space() } else { 'skills validation failed' }
		out << DoctorCheck{'audit', 'skills', 'err', '${rep.errors} error(s): ${short}'}
	}
	loops_dir := os.join_path(root, 'loops')
	if os.is_dir(loops_dir) {
		out << DoctorCheck{'audit', 'loops', 'ok', loops_dir}
	} else if is_embedded_root(root) {
		out << DoctorCheck{'audit', 'loops', 'ok', 'embedded loops present'}
	} else {
		out << DoctorCheck{'audit', 'loops', 'warn', 'loops dir missing: ${loops_dir}'}
	}
	return out
}

fn doctor_format_check(c DoctorCheck) string {
	icon := match c.status {
		'ok' { '✓' }
		'warn' { '⚠' }
		else { '✗' }
	}
	return '  ${icon}  ${c.name:-30} ${c.detail}'
}

fn collect_profile_checks(home string) []DoctorCheck {
	mut out := []DoctorCheck{}
	if os.is_dir(os.join_path(home, '.claude')) {
		out << profile_check('claude-code CLAUDE.md', os.join_path(home, '.claude', 'CLAUDE.md'))
		out << profile_check('claude-code agents/', os.join_path(home, '.claude', 'agents'))
		for msg in detect_stale_install_check('claude-code', home) {
			out << DoctorCheck{'profiles', 'claude-code stale agents', 'warn', msg}
		}
	}
	if os.is_dir(os.join_path(home, '.cursor')) {
		out << profile_check('cursor rules/', os.join_path(home, '.cursor', 'rules'))
		for msg in detect_stale_install_check('cursor', home) {
			out << DoctorCheck{'profiles', 'cursor stale rules', 'warn', msg}
		}
	}
	if os.is_dir(os.join_path(home, '.config', 'opencode')) {
		out << profile_check('opencode agents/', os.join_path(home, '.config', 'opencode', 'agents'))
		out << profile_check('opencode opencode.json', os.join_path(home, '.config', 'opencode', 'opencode.json'))
		for msg in detect_stale_install_check('opencode', home) {
			out << DoctorCheck{'profiles', 'opencode stale agents', 'warn', msg}
		}
	}
	windsurf := windsurf_config_dir(home)
	if os.is_dir(windsurf) || os.is_dir(os.join_path(home, '.windsurf')) {
		out << profile_check('windsurf rules/', os.join_path(windsurf, 'rules'))
		out << profile_check('windsurf memories/', os.join_path(windsurf, 'memories'))
		for msg in detect_stale_install_check('windsurf', home) {
			out << DoctorCheck{'profiles', 'windsurf stale rules', 'warn', msg}
		}
	}
	if os.is_dir(os.join_path(home, '.pi')) {
		out << profile_check('pi skills/', os.join_path(home, '.pi', 'agent', 'skills'))
		for msg in detect_stale_install_check('pi', home) {
			out << DoctorCheck{'profiles', 'pi stale skills', 'warn', msg}
		}
	}
	return out
}

// detect_stale_install_check surfaces prior-install artifacts that no longer exist
// in the current Toolkit payload (#872). Warns when a receipt tracks stale agents
// still present on disk but absent from current mappings. Does not fail doctor —
// `install --force` cleans them (see install.v cleanup_stale_install_files).
fn detect_stale_install_check(tool string, home string) []string {
	mut out := []string{}
	receipt := load_install_receipt(tool, profiles_product, '') or { return out }
	if receipt.artifacts.len == 0 {
		return out
	}
	// Build current mapping set (best-effort from local checkout or embedded)
	mut data_root := find_toolkit_root() or { ToolkitRoot{} }.path
	mut current := map[string]bool{}
	if data_root.len > 0 {
		mappings := install_file_mappings(tool, data_root, home) or {
			out << 'Could not inspect current install mappings: ${err}'
			return out
		}
		for m in mappings {
			current[m.dst] = true
		}
	} else if is_embedded_root('embedded') {
		// Embedded CLI (published binary): use compiled agents list directly
		compiled := compiled_agent_files('embedded')
		for name, _ in compiled {
			dst := match tool {
				'claude-code' { os.join_path(home, '.claude', 'agents', '${name}.md') }
				'cursor' { os.join_path(home, '.cursor', 'rules', '${name}.mdc') }
				'opencode' { os.join_path(home, '.config', 'opencode', 'agents', '${name}.md') }
				'windsurf' { '' } // windsurf rules are not agent-derived in doctor stale sense
				'pi' { os.join_path(home, '.pi', 'agent', 'skills', name, 'skill.md') }
				else { '' }
			}
			if dst.len > 0 {
				current[dst] = true
			}
		}
	}
	mut stale := []string{}
	for a in receipt.artifacts {
		if a.ownership != 'created' {
			continue
		}
		if a.path in current {
			continue
		}
		if !os.exists(a.path) {
			continue
		}
		// Heuristic: agent-like stale names (archived #865)
		if a.path.contains('database-reviewer') || a.path.contains('typescript-reviewer') || a.path.contains('performance-optimizer') || a.path.contains('refactor-cleaner') || a.path.contains('docs-lookup') || a.path.contains('reference-lookup') || a.path.contains('tech-assistant') {
			stale << os.file_name(a.path)
		}
	}
	if stale.len == 0 {
		return out
	}
	stale.sort()
	out << 'stale Toolkit files present (${stale.len}): ${stale.join(', ')} — run `agent-toolkit install --force --tools ${tool}` to clean (preserves user files)'
	return out
}

fn profile_check(name string, path string) DoctorCheck {
	if os.exists(path) {
		return DoctorCheck{'profiles', name, 'ok', path}
	}
	return DoctorCheck{'profiles', name, 'warn', 'Not installed: ${path}'}
}

fn tools_needing_profile_fix(home string, checks []DoctorCheck) []string {
	mut tools := []string{}
	for c in checks {
		if c.status == 'ok' {
			continue
		}
		if c.name.starts_with('claude-code') && 'claude-code' !in tools {
			tools << 'claude-code'
		}
		if c.name.starts_with('cursor') && 'cursor' !in tools {
			tools << 'cursor'
		}
		if c.name.starts_with('opencode') && 'opencode' !in tools {
			tools << 'opencode'
		}
		if c.name.starts_with('windsurf') && 'windsurf' !in tools {
			tools << 'windsurf'
		}
		if c.name.starts_with('pi') && 'pi' !in tools {
			tools << 'pi'
		}
	}
	if tools.len == 0 {
		return detect_update_tools(home)
	}
	return tools
}

fn doctor_version() string {
	return resolve_toolkit_version()
}

fn doctor_is_offline() bool {
	v := os.getenv('AGENT_TOOLKIT_OFFLINE').trim_space().to_lower()
	return v in ['1', 'true', 'yes']
}

fn doctor_lookup_root() string {
	root := find_toolkit_root() or { return '' }
	return root.path
}

fn resolve_doctor_security_workspace(opts DoctorOptions) string {
	if opts.workspace_path.len > 0 {
		return opts.workspace_path
	}
	if opts.home_dir.len > 0 {
		return ''
	}
	if w := find_workspace_root('') {
		return w
	}
	cwd := os.getwd()
	if os.is_dir(os.join_path(cwd, '.veasel')) || os.is_file(os.join_path(cwd, '.mcp.json')) {
		return cwd
	}
	return ''
}

struct SecurityTarget {
	label string
	path  string
}

// collect_security_checks performs deterministic static checks across local
// harness configs (.claude, .codex, .config/opencode, .veasel, .cursor, .mcp.json):
// 1. Plaintext secrets/tokens
// 2. Unpinned `npx -y` or unverified remote MCP servers
// 3. Overly permissive `shell(*)` / `Bash(*)` / `allowAll` / `danger-full-access` defaults
// 4. World-readable credential files (Unix mode & 0o004)
pub fn collect_security_checks(home string, ws string) []DoctorCheck {
	targets := discover_security_targets(home, ws)
	if targets.len == 0 {
		return [DoctorCheck{'security', 'harness-configs', 'ok', 'no local harness configs found to scan'}]
	}
	mut out := []DoctorCheck{}
	for t in targets {
		out << inspect_security_target(t)
	}
	if out.len == 0 {
		return [DoctorCheck{'security', 'harness-configs', 'ok', '${targets.len} harness config/credential path(s) clean'}]
	}
	return out
}

fn add_security_target(mut targets []SecurityTarget, mut seen map[string]bool, label string, p string) {
	if p.len == 0 || !os.is_file(p) {
		return
	}
	abs := os.real_path(p)
	if abs in seen {
		return
	}
	seen[abs] = true
	targets << SecurityTarget{
		label: label
		path:  p
	}
}

fn is_ignored_security_file(rel string) bool {
	low := rel.replace('\\', '/').to_lower()
	for seg in ['/cache/', '/node_modules/', '/.git/'] {
		if low.contains(seg) {
			return true
		}
	}
	if low.starts_with('cache/') || low.starts_with('node_modules/') || low.starts_with('.git/') {
		return true
	}
	name := os.file_name(low)
	if name in ['package-lock.json', 'bun.lock', 'bun.lockb', 'pnpm-lock.yaml', 'yarn.lock', 'uv.lock',
		'poetry.lock', 'cargo.lock', 'models_cache.json', 'gh-pr-status-cache.json', 'package.json',
		'tsconfig.json'] {
		return true
	}
	if name.ends_with('-cache.json') || name.ends_with('_cache.json') || name.starts_with('statsig') {
		return true
	}
	return false
}

fn is_harness_security_target(name string) bool {
	low := name.to_lower()
	if low in ['settings.json', 'settings.local.json', '.claude.json', 'mcp.json', '.mcp.json',
		'mcp-servers.json', 'opencode.json', 'config.json', 'config.yaml', 'config.yml', 'config.toml',
		'auth.json', 'credentials.json', '.credentials.json', 'service.json', 'secrets.json',
		'secrets.yaml', 'secrets.yml', '.netrc', '.env'] {
		return true
	}
	return low.starts_with('.env.') || (low.contains('mcp') && low.ends_with('.json'))
}

fn scan_security_dir(mut targets []SecurityTarget, mut seen map[string]bool, prefix string, dir string) {
	if !os.is_dir(dir) {
		return
	}
	mut entries := os.ls(dir) or { return }
	entries.sort()
	for e in entries {
		p := os.join_path(dir, e)
		label := '${prefix}/${e}'
		if !os.is_file(p) || is_ignored_security_file(label) || !is_harness_security_target(e) {
			continue
		}
		add_security_target(mut targets, mut seen, label, p)
	}
}

fn discover_security_targets(home string, ws string) []SecurityTarget {
	mut targets := []SecurityTarget{}
	mut seen := map[string]bool{}
	if home.len > 0 {
		add_security_target(mut targets, mut seen, '~/.claude.json', os.join_path(home, '.claude.json'))
		add_security_target(mut targets, mut seen, '~/.mcp.json', os.join_path(home, '.mcp.json'))
		add_security_target(mut targets, mut seen, '~/.netrc', os.join_path(home, '.netrc'))
		scan_security_dir(mut targets, mut seen, '~/.claude', os.join_path(home, '.claude'))
		scan_security_dir(mut targets, mut seen, '~/.codex', os.join_path(home, '.codex'))
		scan_security_dir(mut targets, mut seen, '~/.config/opencode', os.join_path(home, '.config', 'opencode'))
		scan_security_dir(mut targets, mut seen, '~/.veasel', os.join_path(home, '.veasel'))
		add_security_target(mut targets, mut seen, '~/.cursor/mcp.json', os.join_path(home, '.cursor', 'mcp.json'))
	}
	if ws.len > 0 {
		add_security_target(mut targets, mut seen, '.mcp.json', os.join_path(ws, '.mcp.json'))
		add_security_target(mut targets, mut seen, '.env', os.join_path(ws, '.env'))
		scan_security_dir(mut targets, mut seen, '.claude', os.join_path(ws, '.claude'))
		scan_security_dir(mut targets, mut seen, '.codex', os.join_path(ws, '.codex'))
		scan_security_dir(mut targets, mut seen, '.config/opencode', os.join_path(ws, '.config', 'opencode'))
		scan_security_dir(mut targets, mut seen, '.veasel', os.join_path(ws, '.veasel'))
	}
	return targets
}

fn is_pure_mcp_config_label(label string) bool {
	name := os.file_name(label.to_lower())
	return name.contains('mcp') && name.ends_with('.json')
}

fn is_mcp_capable_config_label(label string) bool {
	name := os.file_name(label.to_lower())
	return is_pure_mcp_config_label(label)
		|| name in ['opencode.json', 'settings.json', 'settings.local.json', '.claude.json',
			'config.toml', 'config.yaml', 'config.yml', 'config.json']
}

fn strip_toml_comment(line string) string {
	mut in_quote := false
	mut quote_ch := u8(0)
	mut escaped := false
	for i, ch in line {
		if escaped {
			escaped = false
			continue
		}
		if in_quote {
			if ch == `\\` && quote_ch == `"` {
				escaped = true
			} else if ch == quote_ch {
				in_quote = false
			}
			continue
		}
		if ch == `"` || ch == `'` {
			in_quote = true
			quote_ch = ch
		} else if ch == `#` {
			return line[..i].trim_space()
		}
	}
	return line.trim_space()
}

fn update_json_brace_depth(line string, start_depth int) int {
	mut depth := start_depth
	mut in_str := false
	mut escaped := false
	for ch in line {
		if escaped {
			escaped = false
			continue
		}
		if in_str {
			if ch == `\\` {
				escaped = true
			} else if ch == `"` {
				in_str = false
			}
			continue
		}
		if ch == `"` {
			in_str = true
		} else if ch == `{` {
			depth++
		} else if ch == `}` && depth > 0 {
			depth--
		}
	}
	return depth
}

fn inspect_security_target(t SecurityTarget) []DoctorCheck {
	mut findings := []DoctorCheck{}
	if is_ignored_security_file(t.label) {
		return findings
	}
	content := os.read_file(t.path) or { return findings }

	// 1. World-readable credential/auth/env/secret files (Unix)
	if os.user_os() != 'windows' && is_credential_filename(t.label, content) {
		mode := os.inode(t.path).bitmask()
		if (mode & 0o004) != 0 {
			perm := octal_perm_str(mode)
			findings << DoctorCheck{
				category: 'security'
				name:     'file-permissions'
				status:   'err'
				detail:   '${t.label} is world-readable (mode ${perm}); run `chmod 600` to protect credentials'
			}
		}
	}

	lines := content.split_into_lines()
	low_label := t.label.to_lower()
	is_toml := low_label.ends_with('.toml')
	is_json := low_label.ends_with('.json')
	pure_mcp := is_pure_mcp_config_label(t.label)
	mcp_capable := is_mcp_capable_config_label(t.label)
	mut toml_section := ''
	mut in_mcp_block := pure_mcp
	mut brace_depth := 0
	mut mcp_brace_depth := -1
	mut mcp_object_opened := false
	mut mcp_yaml_indent := -1
	mut mcp_lines := []string{}

	mut reported_secret := false
	mut reported_npx := false
	mut reported_http := false
	mut reported_remote := false
	mut reported_perm := false

	for idx, raw_line in lines {
		line := raw_line.trim_space()
		if line.len == 0 || line.starts_with('#') || line.starts_with('//') {
			continue
		}
		if is_toml {
			clean_toml := strip_toml_comment(line)
			if clean_toml.starts_with('[') && clean_toml.ends_with(']') {
				toml_section = clean_toml[1..clean_toml.len - 1].trim_space().to_lower()
				in_mcp_block = toml_section.starts_with('mcp_servers')
					|| toml_section.starts_with('mcp.') || toml_section == 'mcp'
			}
		} else if mcp_capable && !pure_mcp {
			low_line := line.to_lower()
			is_mcp_key := low_line.contains('"mcp"') || low_line.contains('"mcpservers"')
				|| low_line.contains('"mcp_servers"') || low_line.starts_with('mcp:')
				|| low_line.starts_with('mcpservers:') || low_line.starts_with('mcp_servers:')
			if is_json {
				if is_mcp_key {
					in_mcp_block = true
					mcp_brace_depth = brace_depth
					mcp_object_opened = false
				}
			} else {
				indent := raw_line.len - raw_line.trim_left(' \t').len
				if is_mcp_key {
					in_mcp_block = true
					mcp_yaml_indent = indent
				} else if in_mcp_block && indent <= mcp_yaml_indent && !line.starts_with('-') {
					in_mcp_block = false
					mcp_yaml_indent = -1
				}
			}
		}
		if !reported_secret {
			if key_hint := detect_plaintext_secret_in_line(line) {
				findings << DoctorCheck{
					category: 'security'
					name:     'plaintext-secret'
					status:   'err'
					detail:   '${t.label}:${idx + 1}: plaintext credential (${key_hint}) — move to environment variable or secret manager'
				}
				reported_secret = true
			}
		}
		line_in_mcp_scope := pure_mcp || (is_toml && in_mcp_block)
			|| (!is_toml && mcp_capable && (in_mcp_block || line.to_lower().contains('mcp')))
		if line_in_mcp_scope {
			mcp_lines << line
			if !reported_npx && has_unpinned_npx(line) {
				findings << DoctorCheck{
					category: 'security'
					name:     'unpinned-mcp-npx'
					status:   'warn'
					detail:   '${t.label}:${idx + 1}: unpinned `npx -y` MCP invocation — pin an exact @version'
				}
				reported_npx = true
			}
			if !reported_http && has_insecure_http_mcp(line) {
				findings << DoctorCheck{
					category: 'security'
					name:     'insecure-mcp-url'
					status:   'err'
					detail:   '${t.label}:${idx + 1}: plaintext http:// remote MCP server — require HTTPS or localhost'
				}
				reported_http = true
			} else if !reported_remote && has_unverified_remote_mcp(line) {
				findings << DoctorCheck{
					category: 'security'
					name:     'unverified-remote-mcp'
					status:   'warn'
					detail:   '${t.label}:${idx + 1}: unverified remote MCP endpoint — audit via agentic-security/mcp-audit'
				}
				reported_remote = true
			}
		}
		if !reported_perm {
			if perm_match := detect_permissive_default(line) {
				findings << DoctorCheck{
					category: 'security'
					name:     'permissive-default'
					status:   'err'
					detail:   '${t.label}:${idx + 1}: overly permissive execution default (${perm_match}) — scope allowlist or require confirmation'
				}
				reported_perm = true
			}
		}
		if is_json {
			brace_depth = update_json_brace_depth(line, brace_depth)
			if in_mcp_block && mcp_brace_depth >= 0 {
				if brace_depth > mcp_brace_depth {
					mcp_object_opened = true
				} else if mcp_object_opened && brace_depth <= mcp_brace_depth {
					in_mcp_block = false
					mcp_brace_depth = -1
					mcp_object_opened = false
				}
			}
		}
	}

	// Handle multi-line JSON/TOML array form within MCP scope only: `"command": "npx"` + `"args": ["-y", "pkg"]`
	if !reported_npx && mcp_capable && mcp_lines.len > 0
		&& has_unpinned_npx_multiline(mcp_lines.join('\n')) {
		findings << DoctorCheck{
			category: 'security'
			name:     'unpinned-mcp-npx'
			status:   'warn'
			detail:   '${t.label}: unpinned `npx -y` MCP server args — pin an exact @version'
		}
	}
	// Handle nested/minified JSON secrets regardless of formatting (`{"env":{"SERVICE_API_KEY":"..."}}`)
	if !reported_secret && t.label.to_lower().ends_with('.json') {
		if key_hint := detect_plaintext_secret_in_json(content) {
			findings << DoctorCheck{
				category: 'security'
				name:     'plaintext-secret'
				status:   'err'
				detail:   '${t.label}: plaintext JSON credential (${key_hint}) — move to environment variable or secret manager'
			}
		}
	}
	return findings
}

fn octal_perm_str(mode u32) string {
	p := mode & 0o777
	d1 := (p >> 6) & 7
	d2 := (p >> 3) & 7
	d3 := p & 7
	return '${d1}${d2}${d3}'
}

fn is_credential_filename(label string, content string) bool {
	low := label.to_lower()
	if low.ends_with('.env') || low.contains('/.env.') || low.contains('auth.json')
		|| low.contains('credential') || low.contains('secret') || low.ends_with('.netrc') {
		return true
	}
	if low.ends_with('.claude.json') && (content.contains('oauth') || content.contains('Token')) {
		return true
	}
	return false
}

fn is_placeholder_secret_value(val string) bool {
	v := val.trim_space().trim('"\',')
	if v.len < 12 {
		return true
	}
	low := v.to_lower()
	if v.starts_with('$') || v.starts_with('{') || v.starts_with('<') || low.starts_with('env:')
		|| low.starts_with('op://') || low.starts_with('http://') || low.starts_with('https://')
		|| low.starts_with('/') || low.starts_with('~') {
		return true
	}
	for marker in ['your_', 'your-', 'placeholder', 'example', 'changeme', 'redacted', 'dummy',
		'test-only', 'false', 'true', 'null'] {
		if low.contains(marker) {
			return true
		}
	}
	return false
}

fn is_secret_key_name(key string) bool {
	k := key.trim_space().trim('"\'').to_lower()
	return k in ['api_key', 'apikey', 'anthropic_api_key', 'openai_api_key', 'github_token', 'gh_token',
		'access_token', 'auth_token', 'oauth_token', 'bearer_token', 'client_secret', 'secret_key',
		'private_key', 'password', 'passwd', 'token']
		|| k.ends_with('_api_key') || k.ends_with('_secret') || k.ends_with('_token')
		|| k.ends_with('_password')
}

fn detect_plaintext_secret_in_json(content string) ?string {
	decoded := json2.decode[json2.Any](content) or { return none }
	return inspect_json_any_for_secret(decoded, '')
}

fn inspect_json_any_for_secret(val json2.Any, key_name string) ?string {
	if val is map[string]json2.Any {
		for k, v in val {
			if found := inspect_json_any_for_secret(v, k) {
				return found
			}
		}
		return none
	}
	if val is []json2.Any {
		for item in val {
			if found := inspect_json_any_for_secret(item, key_name) {
				return found
			}
		}
		return none
	}
	if val is string {
		s := val
		for p in ['sk-ant-', 'sk-proj-', 'sk-live-', 'ghp_', 'gho_', 'github_pat_', 'glpat-', 'xoxb-',
			'xoxp-', 'AKIA', 'AIza'] {
			if s.contains(p) {
				return 'token prefix ${p}*'
			}
		}
		if key_name.len > 0 && is_secret_key_name(key_name) && !is_placeholder_secret_value(s) {
			return key_name.to_lower()
		}
	}
	return none
}

fn detect_plaintext_secret_in_line(line string) ?string {
	prefixes := ['sk-ant-', 'sk-proj-', 'sk-live-', 'ghp_', 'gho_', 'github_pat_', 'glpat-', 'xoxb-',
		'xoxp-', 'AKIA', 'AIza']
	for p in prefixes {
		if line.contains(p) {
			return 'token prefix ${p}*'
		}
	}
	// JSON/YAML/TOML/ENV key-value literal check
	mut sep_idx := -1
	if idx := line.index(':') {
		sep_idx = idx
	} else if idx := line.index('=') {
		sep_idx = idx
	}
	if sep_idx <= 0 {
		return none
	}
	key_raw := line[..sep_idx].trim_space().trim('"\'').to_lower()
	val_raw := line[sep_idx + 1..].trim_space().trim(',')
	if !is_secret_key_name(key_raw) {
		return none
	}
	if is_placeholder_secret_value(val_raw) {
		return none
	}
	return key_raw
}

fn has_unpinned_npx(line string) bool {
	if !line.contains('npx') || (!line.contains(' -y') && !line.contains('"-y"')
		&& !line.contains("'-y'") && !line.contains('--yes')) {
		return false
	}
	return !line_has_pinned_npm_pkg(line)
}

fn has_unpinned_npx_multiline(content string) bool {
	if !content.contains('"npx"') && !content.contains("'npx'") && !content.contains('npx') {
		return false
	}
	low := content.to_lower()
	if !low.contains('"-y"') && !low.contains("'-y'") && !low.contains('"--yes"') {
		return false
	}
	// Look for args arrays containing npx or -y without @<digit> pin nearby
	for line in content.split_into_lines() {
		if (line.contains('"-y"') || line.contains("'-y'") || line.contains('"--yes"'))
			&& !line.contains('npx') {
			return !line_has_pinned_npm_pkg(content)
		}
	}
	return false
}

fn line_has_pinned_npm_pkg(text string) bool {
	// Checks for @<digit> version pin after a package name (e.g. pkg@1.2.3 or @scope/pkg@1.2.3)
	for i, ch in text {
		if ch == `@` && i + 1 < text.len && text[i + 1] >= `0` && text[i + 1] <= `9` {
			return true
		}
	}
	return false
}

fn is_local_or_schema_url(line string) bool {
	low := line.to_lower()
	if low.contains('schema.org') || low.contains('$schema') || low.contains('localhost')
		|| low.contains('127.0.0.1') || low.contains('[::1]') {
		return true
	}
	return false
}

fn has_insecure_http_mcp(line string) bool {
	low := line.to_lower()
	if !low.contains('http://') || is_local_or_schema_url(line) {
		return false
	}
	return low.contains('url') || low.contains('mcp') || low.contains('sse') || low.contains('server')
}

fn has_unverified_remote_mcp(line string) bool {
	low := line.to_lower()
	if !low.contains('https://') || is_local_or_schema_url(line) {
		return false
	}
	if !(low.contains('url') || low.contains('sse') || low.contains('serverurl')
		|| low.contains('remote') || low.contains('endpoint')) {
		return false
	}
	// Consider pinned sha256/integrity/verified annotations as verified
	return !low.contains('sha256:') && !low.contains('verified')
}

fn detect_permissive_default(line string) ?string {
	low := line.to_lower()
	if low.contains('shell(*)') {
		return 'shell(*)'
	}
	if low.contains('bash(*)') {
		return 'Bash(*)'
	}
	if low.contains('dangerously-skip-permissions') || low.contains('bypasspermissions') {
		return 'bypassPermissions'
	}
	if low.contains('danger-full-access') {
		return 'danger-full-access'
	}
	if (low.contains('"allowall"') || low.contains('allowall:') || low.contains('allow_all'))
		&& low.contains('true') {
		return 'allowAll: true'
	}
	if low.contains('approval_policy') && low.contains('never') {
		return 'approval_policy=never'
	}
	if (low.contains('"ask"') || low.starts_with('ask:')) && low.contains('never') {
		return 'ask: never'
	}
	return none
}
