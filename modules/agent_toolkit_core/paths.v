module agent_toolkit_core

import os

// ToolkitRoot is a resolved toolkit data/repo root with the tier that won.
pub struct ToolkitRoot {
pub:
	path string
	tier string // override | xdg_data | xdg_cache | embedded | fhs | checkout | cwd
}

// is_offline reports AGENT_TOOLKIT_OFFLINE truthy (1|true|yes).
pub fn is_offline() bool {
	v := os.getenv('AGENT_TOOLKIT_OFFLINE').trim_space().to_lower()
	return v in ['1', 'true', 'yes']
}

// embedded_data_candidates are toolkit-data dirs relative to the V binary directory.
// PyPI wheels: agent_toolkit/bin/agent-toolkit + agent_toolkit/data/{skills,profiles,mcp}.
pub fn embedded_data_candidates(exe_dir string) []string {
	return [os.join_path(exe_dir, 'data'), os.join_path(exe_dir, '..', 'data')]
}

// embedded_bundle_candidates are locations for the offline compressed payload.
// Keep the payload beside packaged binaries so it never expands into C arrays
// during native compilation (which can stall macOS release builds).
pub fn embedded_bundle_candidates(exe_dir string) []string {
	return [
		os.join_path(exe_dir, 'embedded_data.bundle.gz'),
		os.join_path(exe_dir, 'data', 'embedded_data.bundle.gz'),
		os.join_path(exe_dir, '..', 'data', 'embedded_data.bundle.gz'),
		'/usr/share/agent-toolkit/data/embedded_data.bundle.gz',
		'/usr/local/share/agent-toolkit/data/embedded_data.bundle.gz',
	]
}

// is_valid_toolkit_root reports whether path looks like toolkit data or a checkout.
pub fn is_valid_toolkit_root(path string) bool {
	if path.len == 0 || !os.is_dir(path) {
		return false
	}
	if os.is_dir(os.join_path(path, 'skills')) {
		return true
	}
	if os.is_dir(os.join_path(path, 'profiles')) {
		return true
	}
	return false
}

// is_repo_checkout reports skills/ + profiles/ (development tree).
pub fn is_repo_checkout(path string) bool {
	return os.is_dir(os.join_path(path, 'skills')) && os.is_dir(os.join_path(path, 'profiles'))
}

// find_toolkit_root resolves the toolkit root statelessly via override, XDG, or sidecar.
pub fn find_toolkit_root() !ToolkitRoot {
	return find_toolkit_root_with(new_fs())
}

// find_toolkit_root_with is the injectable variant for tests.
pub fn find_toolkit_root_with(fs FsService) !ToolkitRoot {
	// 1. Explicit override
	val := os.getenv('AGENT_TOOLKIT_ROOT').trim_space()
	if val.len > 0 && is_valid_toolkit_root(val) {
		return ToolkitRoot{
			path: val
			tier: 'override'
		}
	}

	// 2. Installed shared / external data (XDG data home: ~/.local/share/agent-toolkit)
	xdg_data := fs.toolkit_data_dir()
	if is_valid_toolkit_root(xdg_data) {
		return ToolkitRoot{
			path: xdg_data
			tier: 'xdg_data'
		}
	}
	// Read-only cache probe (populated by sync elsewhere; no network)
	xdg_cache := fs.toolkit_cache_dir()
	if is_valid_toolkit_root(xdg_cache) {
		return ToolkitRoot{
			path: xdg_cache
			tier: 'xdg_cache'
		}
	}

	// 3a. Offline baseline loaded from the verified sidecar bundle. It stays
	// ahead of checkout/CWD so standalone archives work without network access.
	if embedded_is_valid_root() {
		return ToolkitRoot{
			path: 'embedded'
			tier: 'embedded'
		}
	}

	// 3b. FHS system sidecar for AUR/Homebrew (aur-packages installs to /usr/share).
	if is_valid_toolkit_root('/usr/share/agent-toolkit/data') {
		return ToolkitRoot{
			path: '/usr/share/agent-toolkit/data'
			tier: 'fhs'
		}
	}

	// 3c. Embedded baseline — next to executable (ADR-011).
	// Wheel layout: agent_toolkit/bin/agent-toolkit + agent_toolkit/data/.
	exe := os.executable()
	if exe.len > 0 {
		exe_dir := os.dir(exe)
		for cand in embedded_data_candidates(exe_dir) {
			if is_valid_toolkit_root(cand) {
				return ToolkitRoot{
					path: cand
					tier: 'embedded'
				}
			}
		}
	}

	// 4. Development repository checkout — walk-up from CWD
	cwd := os.getwd()
	mut cur := cwd
	for {
		if is_repo_checkout(cur) {
			return ToolkitRoot{
				path: cur
				tier: 'checkout'
			}
		}
		parent := os.dir(cur)
		if parent == cur || parent.len == 0 {
			break
		}
		cur = parent
	}

	// 5. CWD fallback
	if is_valid_toolkit_root(cwd) {
		return ToolkitRoot{
			path: cwd
			tier: 'cwd'
		}
	}

	hint := if is_offline() {
		'Offline mode: bundled/cache data missing. Set AGENT_TOOLKIT_ROOT or populate XDG data (~/.local/share/agent-toolkit).'
	} else {
		'Set AGENT_TOOLKIT_ROOT to your agent-toolkit checkout or populate ~/.local/share/agent-toolkit.'
	}
	return error('Cannot locate agent-toolkit data directory. ${hint}')
}

// find_repo_root prefers a root that contains distributions/ (compiler/inventory).
pub fn find_repo_root() !string {
	root := find_toolkit_root()!
	if os.is_dir(os.join_path(root.path, 'distributions')) {
		return root.path
	}
	parent := os.dir(root.path)
	if os.is_dir(os.join_path(parent, 'distributions')) {
		return parent
	}
	return root.path
}
