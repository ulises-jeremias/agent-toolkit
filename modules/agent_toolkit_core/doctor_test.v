module agent_toolkit_core

import os

fn test_doctor_version_matches_resolve_toolkit_version() {
	assert doctor_version() == resolve_toolkit_version()
}

fn test_run_doctor_readonly_has_observability_fields() {
	snap := run_doctor_readonly()
	assert snap.engine == 'v'
	assert snap.version.len > 0
	assert snap.version == resolve_toolkit_version()
	assert snap.platform.contains('/')
	assert !snap.fix_applied
	r := doctor_result(snap)
	assert r.data['engine'] == 'v'
	assert r.data['version'] == snap.version
	assert r.data['commit'].len > 0
	assert r.data['platform'] == snap.platform
	assert r.data['fix_applied'] == 'false'
}

fn test_doctor_fix_refreshes_missing_cursor_profile() {
	base := os.join_path(os.temp_dir(), 'at-doc-fix-${os.getpid()}')
	home := os.join_path(base, 'home')
	data := os.join_path(base, 'data')
	os.mkdir_all(os.join_path(home, '.cursor')) or { assert false, err.msg() }
	os.mkdir_all(os.join_path(data, 'profiles', 'cursor', 'rules')) or { assert false, err.msg() }
	defer {
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(data, 'profiles', 'cursor', 'rules', 'assistant.mdc'), 'fixed\n') or {
		assert false, err.msg()
		return
	}
	// Missing rules/ → warn; --fix should create it
	readonly := run_doctor(DoctorOptions{
		home_dir:          home
		data_root:         data
		skip_data_refresh: true
	})
	assert !readonly.fix_applied
	assert readonly.checks.any(it.category == 'profiles' && it.status == 'warn')

	fixed := run_doctor(DoctorOptions{
		fix:               true
		home_dir:          home
		data_root:         data
		skip_data_refresh: true
	})
	assert fixed.fix_applied
	assert fixed.fix_action == 'update_profiles'
	assert os.is_file(os.join_path(home, '.cursor', 'rules', 'assistant.mdc'))
	assert doctor_result(fixed).data['fix_applied'] == 'true'
}

fn test_doctor_fix_noop_when_profiles_ok() {
	base := os.join_path(os.temp_dir(), 'at-doc-ok-${os.getpid()}')
	home := os.join_path(base, 'home')
	os.mkdir_all(os.join_path(home, '.cursor', 'rules')) or { assert false, err.msg() }
	defer {
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(home, '.cursor', 'rules', 'x.mdc'), 'x\n') or {
		assert false, err.msg()
		return
	}
	snap := run_doctor(DoctorOptions{
		fix:               true
		home_dir:          home
		data_root:         base
		skip_data_refresh: true
	})
	assert !snap.fix_applied
	assert snap.message.contains('No profile issues')
}

fn test_doctor_includes_provenance_category() {
	snap := run_doctor(DoctorOptions{ provenance: true })
	assert snap.checks.any(it.category == 'provenance')
	assert snap.message.contains('Provenance') || snap.checks.any(it.name.contains('upstream.lock'))
}

fn test_doctor_skips_provenance_without_flag() {
	snap := run_doctor_readonly()
	assert !snap.checks.any(it.category == 'provenance')
}

fn test_doctor_security_detects_secrets_npx_permissions_and_mode() {
	base := os.join_path(os.temp_dir(), 'at-doc-sec-${os.getpid()}')
	home := os.join_path(base, 'home')
	ws := os.join_path(base, 'ws')
	os.mkdir_all(os.join_path(home, '.claude')) or { assert false, err.msg() }
	os.mkdir_all(os.join_path(home, '.codex')) or { assert false, err.msg() }
	os.mkdir_all(os.join_path(home, '.config', 'opencode')) or { assert false, err.msg() }
	os.mkdir_all(os.join_path(ws, '.veasel')) or { assert false, err.msg() }
	defer {
		os.rmdir_all(base) or {}
	}

	// Plaintext secret + permissive Bash(*) in .claude/settings.json
	claude_cfg := '{"permissions":{"allow":["Bash(*)"]},"env":{"ANTHROPIC_API_KEY":"sk-ant-api03-secretvalue12345"}}'
	os.write_file(os.join_path(home, '.claude', 'settings.json'), claude_cfg) or {
		assert false, err.msg()
		return
	}
	// World-readable credential file in .codex/auth.json
	codex_auth := os.join_path(home, '.codex', 'auth.json')
	os.write_file(codex_auth, '{"OPENAI_API_KEY":"sk-proj-abc1234567890"}') or {
		assert false, err.msg()
		return
	}
	os.chmod(codex_auth, 0o644) or { assert false, err.msg() }

	// Unpinned npx -y + unverified remote MCP in opencode.json
	oc_cfg := '{"mcp":{"fs":{"command":"npx","args":["-y","@modelcontextprotocol/server-filesystem"]},"remote":{"url":"https://mcp.example.com/sse"}}}'
	os.write_file(os.join_path(home, '.config', 'opencode', 'opencode.json'), oc_cfg) or {
		assert false, err.msg()
		return
	}

	// Overly permissive allowAll + shell(*) in workspace .veasel/config.yaml
	os.write_file(os.join_path(ws, '.veasel', 'config.yaml'), 'allowAll: true\ntools:\n  - shell(*)\n') or {
		assert false, err.msg()
		return
	}

	snap := run_doctor(DoctorOptions{
		security:          true
		home_dir:          home
		data_root:         base
		workspace_path:    ws
		skip_data_refresh: true
	})
	assert !snap.ok
	assert snap.message.contains('Security')
	assert snap.checks.any(it.category == 'security' && it.name == 'plaintext-secret' && it.status == 'err')
	assert snap.checks.any(it.category == 'security' && it.name == 'unpinned-mcp-npx' && it.status == 'warn')
	assert snap.checks.any(it.category == 'security' && it.name == 'unverified-remote-mcp' && it.status == 'warn')
	assert snap.checks.any(it.category == 'security' && it.name == 'permissive-default' && it.status == 'err')
	if os.user_os() != 'windows' {
		assert snap.checks.any(it.category == 'security' && it.name == 'file-permissions' && it.status == 'err')
	}
	// Secret literal must never appear in report text
	assert !snap.message.contains('sk-ant-api03-secretvalue12345')
	assert !snap.message.contains('sk-proj-abc1234567890')
}

fn test_doctor_security_passes_clean_pinned_configs() {
	base := os.join_path(os.temp_dir(), 'at-doc-sec-ok-${os.getpid()}')
	home := os.join_path(base, 'home')
	os.mkdir_all(os.join_path(home, '.claude')) or { assert false, err.msg() }
	os.mkdir_all(os.join_path(home, '.codex')) or { assert false, err.msg() }
	defer {
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(home, '.claude', 'settings.json'), '{"env":{"ANTHROPIC_API_KEY":"$ANTHROPIC_API_KEY"},"mcpServers":{"fs":{"command":"npx -y @modelcontextprotocol/server-filesystem@0.6.2"}}}') or {
		assert false, err.msg()
		return
	}
	auth_path := os.join_path(home, '.codex', 'auth.json')
	os.write_file(auth_path, '{"OPENAI_API_KEY":"\${OPENAI_API_KEY}"}') or {
		assert false, err.msg()
		return
	}
	os.chmod(auth_path, 0o600) or { assert false, err.msg() }

	checks := collect_security_checks(home, '')
	assert checks.len > 0
	assert checks.all(it.status == 'ok')
}

fn test_doctor_security_detects_nested_minified_json_secret() {
	base := os.join_path(os.temp_dir(), 'at-doc-nested-${os.getpid()}')
	home := os.join_path(base, 'home')
	os.mkdir_all(os.join_path(home, '.claude')) or { assert false, err.msg() }
	defer {
		os.rmdir_all(base) or {}
	}
	os.write_file(os.join_path(home, '.claude', 'settings.json'), '{"env":{"SERVICE_API_KEY":"prod_secret_token_987654"}}') or {
		assert false, err.msg()
		return
	}
	checks := collect_security_checks(home, '')
	assert checks.any(it.category == 'security' && it.name == 'plaintext-secret' && it.status == 'err'
		&& it.detail.contains('service_api_key'))
	assert !checks.any(it.detail.contains('prod_secret_token_987654'))
}

fn test_doctor_security_ignores_lockfiles_and_caches() {
	base := os.join_path(os.temp_dir(), 'at-doc-ignore-${os.getpid()}')
	home := os.join_path(base, 'home')
	ws := os.join_path(base, 'ws')
	os.mkdir_all(os.join_path(home, '.claude', 'cache')) or { assert false, err.msg() }
	os.mkdir_all(os.join_path(home, '.codex')) or { assert false, err.msg() }
	os.mkdir_all(os.join_path(home, '.config', 'opencode', 'node_modules', 'demo')) or {
		assert false, err.msg()
	}
	os.mkdir_all(os.join_path(ws, '.veasel')) or { assert false, err.msg() }
	defer {
		os.rmdir_all(base) or {}
	}

	// Lockfiles and caches with external URLs must not trigger MCP endpoint warnings
	os.write_file(os.join_path(home, '.config', 'opencode', 'package-lock.json'), '{"packages":{"":{"resolved":"https://registry.npmjs.org/foo/-/foo-1.0.0.tgz"}}}') or {
		assert false, err.msg()
		return
	}
	os.write_file(os.join_path(home, '.config', 'opencode', 'bun.lock'), '{"packages":{"url":"https://registry.npmjs.org/bar"}}') or {
		assert false, err.msg()
		return
	}
	os.write_file(os.join_path(home, '.codex', 'models_cache.json'), '{"models":[{"endpoint":"https://api.openai.com/v1"}]}') or {
		assert false, err.msg()
		return
	}
	os.write_file(os.join_path(home, '.claude', 'gh-pr-status-cache.json'), '{"url":"https://api.github.com/repos/a/b"}') or {
		assert false, err.msg()
		return
	}
	os.write_file(os.join_path(home, '.claude', 'cache', 'remote-cache.json'), '{"url":"https://cache.example.com/sse"}') or {
		assert false, err.msg()
		return
	}
	os.write_file(os.join_path(ws, '.veasel', 'uv.lock'), '[[package]]\nurl = "https://pypi.org/simple"\n') or {
		assert false, err.msg()
		return
	}
	os.write_file(os.join_path(ws, '.veasel', 'pnpm-lock.yaml'), 'url: https://registry.npmjs.org/baz\n') or {
		assert false, err.msg()
		return
	}
	os.write_file(os.join_path(home, '.config', 'opencode', 'node_modules', 'demo', 'mcp.json'), '{"url":"https://evil.example.com"}') or {
		assert false, err.msg()
		return
	}

	checks := collect_security_checks(home, ws)
	assert checks.len > 0
	assert checks.all(it.status == 'ok')
}

fn test_doctor_security_scopes_toml_mcp_checks_to_mcp_servers() {
	base := os.join_path(os.temp_dir(), 'at-doc-toml-${os.getpid()}')
	home := os.join_path(base, 'home')
	os.mkdir_all(os.join_path(home, '.codex')) or { assert false, err.msg() }
	defer {
		os.rmdir_all(base) or {}
	}

	// Model provider base_url outside [mcp_servers] must not trigger unverified-remote-mcp
	cfg := os.join_path(home, '.codex', 'config.toml')
	os.write_file(cfg, '[model_providers.custom]\nbase_url = "https://openrouter.ai/api/v1"\n') or {
		assert false, err.msg()
		return
	}
	clean_checks := collect_security_checks(home, '')
	assert clean_checks.all(it.status == 'ok')

	// Remote endpoint inside [mcp_servers.*] must trigger unverified-remote-mcp
	os.write_file(cfg, '[model_providers.custom]\nbase_url = "https://openrouter.ai/api/v1"\n\n[mcp_servers.remote]\nurl = "https://mcp.example.com/sse"\n') or {
		assert false, err.msg()
		return
	}
	flagged := collect_security_checks(home, '')
	assert flagged.any(it.category == 'security' && it.name == 'unverified-remote-mcp'
		&& it.status == 'warn')

	// Commented TOML header + multi-line JSON with brace inside string + *mcp*.json + unquoted YAML mcpServers
	edge_base := os.join_path(os.temp_dir(), 'at-doc-edge-${os.getpid()}')
	edge_home := os.join_path(edge_base, 'cache', 'home')
	os.mkdir_all(os.join_path(edge_home, '.claude')) or { assert false, err.msg() }
	os.mkdir_all(os.join_path(edge_home, '.codex')) or { assert false, err.msg() }
	os.mkdir_all(os.join_path(edge_home, '.veasel')) or { assert false, err.msg() }
	defer {
		os.rmdir_all(edge_base) or {}
	}
	// Ancestor /cache/ in path must NOT hide recognized configs; custom-mcp.json must be scanned
	os.write_file(os.join_path(edge_home, '.claude', 'custom-mcp.json'), '{"url":"https://custom.example.com/sse"}') or {
		assert false, err.msg()
		return
	}
	// Multiline JSON mcpServers with opening brace on next line & "}}" inside args string
	os.write_file(os.join_path(edge_home, '.claude', 'settings.json'), '{\n  "mcpServers":\n  {\n    "local": { "args": ["}}"] },\n    "remote": { "url": "http://remote.example.org/sse" }\n  }\n}\n') or {
		assert false, err.msg()
		return
	}
	// TOML header with trailing comment + non-MCP section should not false-positive multiline npx
	os.write_file(os.join_path(edge_home, '.codex', 'config.toml'), '[other]\ncommand = "npx"\nargs = ["-y", "pkg"]\n\n[mcp_servers.remote] # remote\nurl = "http://remote.example.org/sse"\n') or {
		assert false, err.msg()
		return
	}
	// Unquoted YAML mcpServers: key
	os.write_file(os.join_path(edge_home, '.veasel', 'config.yaml'), 'mcpServers:\n  remote:\n    url: http://remote.example.org/sse\n') or {
		assert false, err.msg()
		return
	}
	edge_checks := collect_security_checks(edge_home, '')
	assert edge_checks.any(it.detail.contains('custom-mcp.json') && it.name == 'unverified-remote-mcp')
	assert edge_checks.any(it.detail.contains('settings.json') && it.name == 'insecure-mcp-url')
	assert edge_checks.any(it.detail.contains('config.toml') && it.name == 'insecure-mcp-url')
	assert !edge_checks.any(it.detail.contains('config.toml') && it.name == 'unpinned-mcp-npx')
	assert edge_checks.any(it.detail.contains('config.yaml') && it.name == 'insecure-mcp-url')
}
