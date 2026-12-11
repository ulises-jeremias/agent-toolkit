module agent_toolkit_core

import x.json2
import os

// skills_sync_tools are destinations supported by `skills sync`.
pub const skills_sync_tools = ['claude-code', 'cursor', 'opencode']

// SkillsOptions configures the skills command family (#517).
pub struct SkillsOptions {
pub:
	subcommand   string // list | sync | validate | help
	domain       string
	tools        []string
	home_dir     string // empty → os.home_dir()
	toolkit_root string // empty → lookup_checkout_root()
}

// SkillsReport is the domain result for skills list/sync/validate.
pub struct SkillsReport {
pub mut:
	ok       bool
	message  string
	count    int
	errors   int
	warnings int
}

struct LayoutSkill {
	id     string
	name   string
	domain string
}

struct SkillsLayoutFile {
	skills []LayoutSkill
}

// run_skills implements list / sync / validate (Python cli/skills.py parity).
pub fn run_skills(opts SkillsOptions) SkillsReport {
	sub := opts.subcommand
	if sub.len == 0 || sub in ['help', '-h', '--help'] {
		return SkillsReport{
			ok: true
			message: skills_help_text()
		}
	}
	root := if opts.toolkit_root.len > 0 {
		opts.toolkit_root
	} else if r := find_toolkit_root() {
		r.path
	} else {
		lookup_checkout_root()
	}
	if root.len == 0 {
		return SkillsReport{
			ok: false
			message: 'Cannot locate toolkit directory (set AGENT_TOOLKIT_ROOT)'
		}
	}
	home := if opts.home_dir.len > 0 { opts.home_dir } else { os.home_dir() }
	return match sub {
		'list' { skills_list(root, opts.domain) }
		'sync' { skills_sync(root, home, opts.tools) }
		'validate' { skills_validate(root) }
		else {
			SkillsReport{
				ok: false
				message: 'Unknown subcommand: ${sub}\n  Valid subcommands: list, sync, validate'
			}
		}
	}
}

// skills_result maps SkillsReport to CommandResult.
pub fn skills_result(report SkillsReport) CommandResult {
	return CommandResult{
		command: 'skills'
		ok: report.ok
		message: report.message
		data: {
			'count':    '${report.count}'
			'errors':   '${report.errors}'
			'warnings': '${report.warnings}'
		}
	}
}

pub fn skills_help_text() string {
	return 'skills — Skill management for agent-toolkit.

Usage: agent-toolkit skills <subcommand> [options]

Subcommands:
    list [--domain DOMAIN]     List skills grouped by domain
    sync [--tools TOOLS]       Sync skills to tool-specific directories
    validate                   Validate SKILL.md frontmatter

Options:
    --domain DOMAIN   Filter by domain (used with list)
    --tools TOOLS     Comma-separated tools to sync (used with sync)
                      Valid: claude-code, cursor, opencode
    --json            Structured CommandResult JSON
'
}

fn skills_list(root string, domain_filter string) SkillsReport {
	layout := load_skills_layout(root) or {
		return SkillsReport{
			ok: false
			message: err.msg()
		}
	}
	mut groups := map[string][]string{}
	for s in layout.skills {
		dom := if s.domain.len > 0 { s.domain } else { first_path_component(s.id) }
		if dom.len == 0 {
			continue
		}
		mut names := groups[dom]
		if s.name !in names {
			names << s.name
		}
		groups[dom] = names
	}
	if domain_filter.len > 0 && domain_filter !in groups {
		mut available := groups.keys()
		available.sort()
		return SkillsReport{
			ok: false
			message: 'Unknown domain: ${domain_filter}  (available: ${available.join(', ')})'
		}
	}
	mut domains := groups.keys()
	domains.sort()
	if domain_filter.len > 0 {
		domains = [domain_filter]
	}
	mut lines := []string{}
	lines << ''
	lines << 'Available skills'
	lines << ''
	mut total := 0
	for _, names in groups {
		total += names.len
	}
	for domain in domains {
		mut names := groups[domain].clone()
		names.sort()
		lines << '── ${domain} ──'
		for name in names {
			path := os.join_path(root, 'skills', domain, name, 'SKILL.md')
			exists_marker := if is_embedded_root(root) {
				if embedded_is_file('skills/${domain}/${name}/SKILL.md') { '✓' } else { '✗' }
			} else if os.is_file(path) {
				'✓'
			} else {
				'✗'
			}
			desc := skill_description(path)
			desc_str := if desc.len > 0 { '  — ${desc}' } else { '' }
			lines << '  ${exists_marker}  ${name:-40}${desc_str}'
		}
		lines << ''
	}
	lines << 'Total: ${total} skill(s) across ${groups.len} domain(s)'
	lines << ''
	return SkillsReport{
		ok: true
		message: lines.join('\n')
		count: total
	}
}

fn skills_sync(root string, home string, requested []string) SkillsReport {
	mut tools := requested.clone()
	if tools.len == 0 {
		tools = skills_sync_tools.clone()
	}
	mut lines := []string{}
	lines << ''
	lines << 'Syncing skills...'
	lines << ''
	mut ok := true
	mut count := 0
	for tool in tools {
		if tool !in skills_sync_tools {
			lines << '  ⚠  Unknown tool: ${tool}  (valid: ${skills_sync_tools.join(', ')})'
			ok = false
			continue
		}
		lines << '── ${tool} ──'
		tool_ok, tool_lines, n := match tool {
			'claude-code' { sync_skills_copy(root, os.join_path(home, '.claude', 'skills')) }
			'opencode' {
				sync_skills_copy(root, os.join_path(home, '.config', 'opencode', 'skills'))
			}
			'cursor' {
				sync_skills_cursor_index(root, os.join_path(home, '.cursor', 'skills-index.json'))
			}
			else { false, ['  ⚠  Unknown tool: ${tool}'], 0 }
		}
		lines << tool_lines
		count += n
		if !tool_ok {
			ok = false
		}
		lines << ''
	}
	return SkillsReport{
		ok: ok
		message: lines.join('\n')
		count: count
	}
}

fn skills_validate(root string) SkillsReport {
	if is_embedded_root(root) {
		return skills_validate_embedded()
	}
	skills_dir := os.join_path(root, 'skills')
	if !os.is_dir(skills_dir) {
		return SkillsReport{
			ok: false
			message: 'Skills directory not found: ${skills_dir}'
		}
	}
	mut lines := []string{}
	lines << ''
	lines << 'Validating SKILL.md frontmatter...'
	lines << ''
	lines << '── skills/ ──'
	mut total_errors := 0
	mut total_warnings := 0
	mut skill_count := 0
	domains := os.ls(skills_dir) or { []string{} }
	mut domain_names := domains.clone()
	domain_names.sort()
	for domain in domain_names {
		dpath := os.join_path(skills_dir, domain)
		if !os.is_dir(dpath) {
			continue
		}
		entries := os.ls(dpath) or { continue }
		mut names := entries.clone()
		names.sort()
		for name in names {
			spath := os.join_path(dpath, name)
			if !os.is_dir(spath) {
				continue
			}
			errs, warns, msg := validate_skill_dir(spath, root)
			total_errors += errs
			total_warnings += warns
			skill_count++
			lines << msg
		}
	}
	plugins_dir := os.join_path(root, 'plugins')
	if os.is_dir(plugins_dir) {
		lines << ''
		lines << '── plugins/ (bundled copies) ──'
		plugins := os.ls(plugins_dir) or { []string{} }
		mut plugin_names := plugins.clone()
		plugin_names.sort()
		for plugin in plugin_names {
			ps := os.join_path(plugins_dir, plugin, 'skills')
			if !os.is_dir(ps) {
				continue
			}
			sk := os.ls(ps) or { continue }
			mut sk_names := sk.clone()
			sk_names.sort()
			for name in sk_names {
				spath := os.join_path(ps, name)
				if !os.is_dir(spath) {
					continue
				}
				errs, warns, msg := validate_skill_dir(spath, root)
				total_errors += errs
				total_warnings += warns
				lines << msg
			}
		}
	}
	lines << ''
	lines << '── Summary ──'
	lines << '  Skills validated: ${skill_count}'
	if total_errors > 0 {
		lines << ''
		lines << '  ✗  ${total_errors} error(s) found'
	} else if total_warnings > 0 {
		lines << ''
		lines << '  ⚠  All valid with ${total_warnings} warning(s)'
	} else {
		lines << ''
		lines << '  ✓  All SKILL.md files are valid!'
	}
	return SkillsReport{
		ok: total_errors == 0
		message: lines.join('\n')
		count: skill_count
		errors: total_errors
		warnings: total_warnings
	}
}

fn load_skills_layout(root string) !SkillsLayoutFile {
	mut layout := SkillsLayoutFile{}
	if is_embedded_root(root) {
		text := embedded_read_file('catalogs/skills-layout.json') or {
			return error('Cannot parse skills-layout.json: ${err}')
		}
		layout = json2.decode[SkillsLayoutFile](text) or {
			return error('Cannot parse skills-layout.json: ${err}')
		}
	} else {
		path := os.join_path(root, 'catalogs', 'skills-layout.json')
		if !os.is_file(path) {
			return error('skills-layout.json not found: ${path}')
		}
		text := os.read_file(path) or { return error('Cannot parse skills-layout.json: ${err}') }
		layout = json2.decode[SkillsLayoutFile](text) or {
			return error('Cannot parse skills-layout.json: ${err}')
		}
	}
	mut names := map[string]bool{}
	for skill in layout.skills {
		if skill.name in names {
			return error('Duplicate skill name in skills-layout.json: ${skill.name}')
		}
		names[skill.name] = true
	}
	return layout
}

fn skill_description(skill_md string) string {
	if is_embedded_root(skill_md) || skill_md.starts_with('embedded/') || skill_md.starts_with('embedded\\') {
		rel := strip_embedded_prefix(skill_md)
		text := embedded_read_file(rel) or { return '' }
		fm := parse_skill_frontmatter(text) or { return '' }
		desc := fm['description'] or { '' }
		if desc.len > 120 {
			return desc[..120]
		}
		return desc
	}
	// Also handle case where caller passed an embedded-constructed path but root was embedded
	// The path will be "embedded/skills/..." so above handles it. For completeness,
	// if the file is actually embedded but path is filesystem-style without prefix, try embedded fallback.
	if skill_md.contains('skills/') && !os.is_file(skill_md) {
		// Try to infer embedded rel by extracting from "skills/"
		idx := skill_md.index('skills/') or { -1 }
		if idx != -1 {
			rel := skill_md[idx..].replace('\\', '/')
			if embedded_is_file(rel) {
				text := embedded_read_file(rel) or { return '' }
				fm := parse_skill_frontmatter(text) or { return '' }
				desc := fm['description'] or { '' }
				if desc.len > 120 {
					return desc[..120]
				}
				return desc
			}
		}
	}
	if !os.is_file(skill_md) {
		return ''
	}
	text := os.read_file(skill_md) or { return '' }
	fm := parse_skill_frontmatter(text) or { return '' }
	desc := fm['description'] or { '' }
	if desc.len > 120 {
		return desc[..120]
	}
	return desc
}

fn parse_skill_frontmatter(content string) ?map[string]string {
	if !content.starts_with('---') {
		return none
	}
	rest := content[3..]
	end := rest.index('\n---') or { return none }
	block := rest[..end]
	mut result := map[string]string{}
	lines := block.split_into_lines()
	mut i := 0
	for i < lines.len {
		line := lines[i]
		stripped := line.trim_space()
		if stripped.len == 0 || stripped.starts_with('#') {
			i++
			continue
		}
		if !stripped.contains(':') {
			i++
			continue
		}
		key := stripped.all_before(':').trim_space()
		mut val := stripped.all_after(':').trim_space().trim('"').trim("'")
		if val in ['>', '>-', '|-', '|', '>+', '|+'] {
			mut block_lines := []string{}
			i++
			for i < lines.len && (lines[i].starts_with(' ') || lines[i].starts_with('\t')) {
				block_lines << lines[i].trim_space()
				i++
			}
			result[key] = block_lines.join(' ')
			continue
		}
		if key.len > 0 {
			result[key] = val
		}
		i++
	}
	return result
}

fn sync_skills_copy(root string, dst_root string) (bool, []string, int) {
	skills_dir := os.join_path(root, 'skills')
	if !os.is_dir(skills_dir) {
		return false, ['  ✗  Skills directory not found: ${skills_dir}'], 0
	}
	mut lines := []string{}
	mut ok := true
	mut n := 0
	files := collect_named(skills_dir, 'SKILL.md')
	mut sorted := files.clone()
	sorted.sort()
	fs := new_fs()
	for skill_md in sorted {
		name := os.file_name(os.dir(skill_md))
		dst := os.join_path(dst_root, name, 'SKILL.md')
		src_bytes := os.read_file(skill_md) or {
			lines << '  ✗  ${name}: ${err}'
			ok = false
			continue
		}
		if os.is_file(dst) {
			dst_bytes := os.read_file(dst) or { '' }
			if dst_bytes == src_bytes {
				lines << '  -  ${name}: already up to date'
				continue
			}
		}
		fs.write_atomic(dst, src_bytes) or {
			lines << '  ✗  ${name}: ${err}'
			ok = false
			continue
		}
		lines << '  ✓  ${name}: synced → ${dst}'
		n++
	}
	return ok, lines, n
}

fn sync_skills_cursor_index(root string, dst string) (bool, []string, int) {
	layout := load_skills_layout(root) or {
		return false, ['  ✗  ${err.msg()}'], 0
	}
	mut items := []string{}
	for s in layout.skills {
		dom := if s.domain.len > 0 { s.domain } else { first_path_component(s.id) }
		path := os.join_path(root, 'skills', dom, s.name)
		desc := skill_description(os.join_path(path, 'SKILL.md'))
		escaped_desc := json2.encode(desc, escape_unicode: true)
		escaped_path := json2.encode(path, escape_unicode: true)
		items << '{"name":${json2.encode(s.name, escape_unicode: true)},"group":${json2.encode(dom,
			escape_unicode: true
		)},"description":${escaped_desc},"path":${escaped_path}}'
	}
	payload := '{"skills":[${items.join(',')}]}\n'
	fs := new_fs()
	fs.write_atomic(dst, payload) or {
		return false, ['  ✗  cursor: ${err}'], 0
	}
	return true, [
		'  ✓  cursor: skills-index written → ${dst} (${layout.skills.len} skills)',
	], layout.skills.len
}

fn validate_skill_dir(skill_dir string, toolkit_dir string) (int, int, string) {
	rel := relative_to(skill_dir, toolkit_dir) or { skill_dir }
	skill_md := os.join_path(skill_dir, 'SKILL.md')
	if !os.is_file(skill_md) {
		return 1, 0, '  ✗  ${rel}: missing SKILL.md'
	}
	content := os.read_file(skill_md) or {
		return 1, 0, '  ✗  ${rel}/SKILL.md: cannot read: ${err}'
	}
	fm := parse_skill_frontmatter(content) or {
		return 1, 0, '  ✗  ${rel}/SKILL.md: no YAML frontmatter found (must start with ---)'
	}
	mut errors := 0
	mut warnings := 0
	mut lines := []string{}
	for field in ['name', 'description'] {
		val := fm[field] or { '' }
		if val.len == 0 {
			lines << "  ✗  ${rel}/SKILL.md: missing required frontmatter field '${field}'"
			errors++
		}
	}
	name := fm['name'] or { '' }
	dir_name := os.file_name(skill_dir)
	if name.len > 0 && name != dir_name {
		lines << "  ⚠  ${rel}/SKILL.md: name '${name}' does not match directory '${dir_name}'"
		warnings++
	}
	if os.is_file(os.join_path(skill_dir, 'skill.json')) {
		lines << '  ⚠  ${rel}: skill.json found — not needed, can be removed'
		warnings++
	}
	if errors == 0 {
		lines << '  ✓  ${rel}/SKILL.md'
	}
	return errors, warnings, lines.join('\n')
}

fn skills_validate_embedded() SkillsReport {
	mut lines := []string{}
	lines << ''
	lines << 'Validating SKILL.md frontmatter...'
	lines << ''
	lines << '── skills/ ──'
	mut total_errors := 0
	mut total_warnings := 0
	mut skill_count := 0
	domains := embedded_ls('skills')
	mut domain_names := domains.clone()
	domain_names.sort()
	for domain in domain_names {
		if !embedded_is_dir('skills/' + domain) {
			continue
		}
		entries := embedded_ls('skills/' + domain)
		mut names := entries.clone()
		names.sort()
		for name in names {
			spath := 'skills/' + domain + '/' + name
			if !embedded_is_dir(spath) {
				continue
			}
			skill_md := spath + '/SKILL.md'
			if !embedded_is_file(skill_md) {
				continue
			}
			errs, warns, msg := validate_skill_dir_embedded(spath)
			total_errors += errs
			total_warnings += warns
			skill_count++
			lines << msg
		}
	}
	if embedded_is_dir('plugins') {
		lines << ''
		lines << '── plugins/ (bundled copies) ──'
		for plugin in embedded_ls('plugins') {
			ps := 'plugins/' + plugin + '/skills'
			if !embedded_is_dir(ps) {
				continue
			}
			sk := embedded_ls(ps)
			mut sk_names := sk.clone()
			sk_names.sort()
			for name in sk_names {
				spath := ps + '/' + name
				if !embedded_is_dir(spath) {
					continue
				}
				errs, warns, msg := validate_skill_dir_embedded(spath)
				total_errors += errs
				total_warnings += warns
				lines << msg
			}
		}
	}
	lines << ''
	lines << '── Summary ──'
	lines << '  Skills validated: ${skill_count}'
	if total_errors > 0 {
		lines << ''
		lines << '  ✗  ${total_errors} error(s) found'
	} else if total_warnings > 0 {
		lines << ''
		lines << '  ⚠  All valid with ${total_warnings} warning(s)'
	} else {
		lines << ''
		lines << '  ✓  All SKILL.md files are valid!'
	}
	return SkillsReport{
		ok: total_errors == 0
		message: lines.join('\n')
		count: skill_count
		errors: total_errors
		warnings: total_warnings
	}
}

fn validate_skill_dir_embedded(skill_dir string) (int, int, string) {
	rel := skill_dir
	skill_md := skill_dir + '/SKILL.md'
	if !embedded_is_file(skill_md) {
		return 1, 0, '  ✗  ${rel}: missing SKILL.md'
	}
	content := embedded_read_file(skill_md) or {
		return 1, 0, '  ✗  ${rel}/SKILL.md: cannot read: ${err}'
	}
	fm := parse_skill_frontmatter(content) or {
		return 1, 0, '  ✗  ${rel}/SKILL.md: no YAML frontmatter found (must start with ---)'
	}
	mut errors := 0
	mut warnings := 0
	mut lines := []string{}
	for field in ['name', 'description'] {
		val := fm[field] or { '' }
		if val.len == 0 {
			lines << "  ✗  ${rel}/SKILL.md: missing required frontmatter field '${field}'"
			errors++
		}
	}
	name := fm['name'] or { '' }
	dir_name := skill_dir.split('/').last()
	if name.len > 0 && name != dir_name {
		lines << "  ⚠  ${rel}/SKILL.md: name '${name}' does not match directory '${dir_name}'"
		warnings++
	}
	if embedded_is_file(skill_dir + '/skill.json') {
		lines << '  ⚠  ${rel}: skill.json found — not needed, can be removed'
		warnings++
	}
	if errors == 0 {
		lines << '  ✓  ${rel}/SKILL.md'
	}
	return errors, warnings, lines.join('\n')
}

// SteeringRule represents one path-scoped or global rule (`.veasel/rules/*.md` or SKILL.md).
pub struct SteeringRule {
pub:
	name         string
	path         string
	description  string
	paths        []string
	always_apply bool
	body         string
}

// parse_steering_paths extracts `paths:` and `fileMatch:` globs from YAML frontmatter.
// Supports single string, inline `[a, b]` list, or indented YAML `- item` sequence.
pub fn parse_steering_paths(content string) []string {
	if !content.starts_with('---') {
		return []string{}
	}
	rest := content[3..]
	end := rest.index('\n---') or { return []string{} }
	block := rest[..end]
	lines := block.split_into_lines()
	mut out := []string{}
	mut active_list := false
	for line in lines {
		stripped := line.trim_space()
		if stripped.len == 0 || stripped.starts_with('#') {
			continue
		}
		indent := line.len - line.trim_left(' \t').len
		if active_list && (stripped.starts_with('- ') || (indent > 0 && stripped.starts_with('-'))) {
			item := stripped.all_after('-').trim_space().trim('"\'')
			if item.len > 0 && item !in out {
				out << item
			}
			continue
		}
		if indent == 0 {
			active_list = false
		}
		if !stripped.contains(':') {
			continue
		}
		key := stripped.all_before(':').trim_space()
		if key !in ['paths', 'fileMatch', 'file_match'] {
			continue
		}
		val := stripped.all_after(':').trim_space()
		if val.len == 0 {
			active_list = true
			continue
		}
		if val.starts_with('[') && val.ends_with(']') {
			inner := val[1..val.len - 1]
			for part in inner.split(',') {
				cleaned := part.trim_space().trim('"\'')
				if cleaned.len > 0 && cleaned !in out {
					out << cleaned
				}
			}
		} else {
			cleaned := val.trim('"\'')
			if cleaned.len > 0 && cleaned !in out {
				out << cleaned
			}
		}
	}
	return out
}

// parse_steering_rule decodes a `.veasel/rules/*.md` (or SKILL.md) steering file.
pub fn parse_steering_rule(path string, content string) SteeringRule {
	paths := parse_steering_paths(content)
	mut name := os.file_name(path).all_before_last('.md')
	mut desc := ''
	mut has_always := false
	mut always_val := false
	mut body := content
	if content.starts_with('---') {
		rest := content[3..]
		if end := rest.index('\n---') {
			if fm := parse_skill_frontmatter(content) {
				if 'name' in fm && fm['name'].len > 0 {
					name = fm['name']
				}
				desc = fm['description'] or { '' }
				if 'alwaysApply' in fm {
					has_always = true
					always_val = fm['alwaysApply'].to_lower() in ['true', 'yes', '1']
				} else if 'always_apply' in fm {
					has_always = true
					always_val = fm['always_apply'].to_lower() in ['true', 'yes', '1']
				}
			}
			body = rest[end + 4..].trim_left('\r\n')
		}
	}
	always_apply := if has_always { always_val } else { paths.len == 0 }
	return SteeringRule{
		name:         name
		path:         path
		description:  desc
		paths:        paths
		always_apply: always_apply
		body:         body
	}
}

// load_workspace_steering_rules loads `.veasel/rules/*.md` from `ws` in sorted order.
pub fn load_workspace_steering_rules(ws string) []SteeringRule {
	rules_dir := os.join_path(ws, '.veasel', 'rules')
	if !os.is_dir(rules_dir) {
		return []SteeringRule{}
	}
	mut files := collect_named_suffix(rules_dir, '.md')
	files.sort()
	mut rules := []SteeringRule{}
	for p in files {
		text := os.read_file(p) or { continue }
		rules << parse_steering_rule(p, text)
	}
	return rules
}

fn collect_named_suffix(dir string, suffix string) []string {
	mut out := []string{}
	mut entries := os.ls(dir) or { return out }
	entries.sort()
	for e in entries {
		p := os.join_path(dir, e)
		if os.is_dir(p) {
			out << collect_named_suffix(p, suffix)
		} else if os.is_file(p) && e.ends_with(suffix) {
			out << p
		}
	}
	return out
}

// match_steering_rules returns global (`always_apply`) rules plus any rule whose
// `paths:` / `fileMatch:` globs match at least one path in `target_paths`.
pub fn match_steering_rules(rules []SteeringRule, target_paths []string) []SteeringRule {
	mut matched := []SteeringRule{}
	for r in rules {
		if r.always_apply {
			matched << r
			continue
		}
		mut hit := false
		for tp in target_paths {
			for pat in r.paths {
				if match_steering_glob(pat, tp) {
					hit = true
					break
				}
			}
			if hit {
				break
			}
		}
		if hit {
			matched << r
		}
	}
	return matched
}

// match_steering_glob matches POSIX-style globs (`**`, `*`, `?`) against `file_path`.
pub fn match_steering_glob(pattern string, file_path string) bool {
	norm_pat := normalize_glob_path(pattern)
	norm_path := normalize_glob_path(file_path)
	if norm_pat.len == 0 || norm_path.len == 0 {
		return false
	}
	pat_segs := norm_pat.split('/')
	path_segs := norm_path.split('/')
	return match_glob_segments(pat_segs, 0, path_segs, 0)
}

fn normalize_glob_path(p string) string {
	mut s := p.trim_space().replace('\\', '/')
	for s.starts_with('./') {
		s = s[2..]
	}
	return s.trim('/')
}

fn match_glob_segments(pat []string, pi int, path []string, si int) bool {
	if pi == pat.len && si == path.len {
		return true
	}
	if pi == pat.len {
		return false
	}
	if pat[pi] == '**' {
		// '**' matches zero or more path segments
		for k := si; k <= path.len; k++ {
			if match_glob_segments(pat, pi + 1, path, k) {
				return true
			}
		}
		return false
	}
	if si == path.len {
		return false
	}
	if !match_single_segment(pat[pi], path[si]) {
		return false
	}
	return match_glob_segments(pat, pi + 1, path, si + 1)
}

fn match_single_segment(pat string, text string) bool {
	if pat == '*' {
		return true
	}
	mut p := 0
	mut t := 0
	mut star_p := -1
	mut star_t := 0
	for t < text.len {
		if p < pat.len && (pat[p] == `?` || pat[p] == text[t]) {
			p++
			t++
		} else if p < pat.len && pat[p] == `*` {
			star_p = p
			star_t = t
			p++
		} else if star_p != -1 {
			p = star_p + 1
			star_t++
			t = star_t
		} else {
			return false
		}
	}
	for p < pat.len && pat[p] == `*` {
		p++
	}
	return p == pat.len
}
