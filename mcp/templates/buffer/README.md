# Buffer MCP Template (Official Remote MCP)

Connects an AI tool to the official Buffer hosted MCP endpoint
(`https://mcp.buffer.com/mcp`, Streamable HTTP).

## Tier & Quota Reality

- **Buffer Free Tier:** Up to 3 connected social channels, 10 queued posts per
  channel, and 1,000 API requests per 30 days per channel.
- **Draft-Only Fallback:** Without a Buffer account or token, Social Studio
  continues to work offline in `$0` Draft-Only mode and exports copy-ready
  packages.

## Required Environment Variables

- `BUFFER_API_TOKEN`: Buffer API / OAuth Bearer token injected via shell env or
  OS keychain (never committed to git, `project.json`, or `brands/*.yaml`).

```bash
mkdir -p ~/.config/agent-toolkit/env.d
cat >> ~/.config/agent-toolkit/env.d/buffer.env <<'EOF'
export BUFFER_API_TOKEN="<paste-token-here>"
EOF
chmod 600 ~/.config/agent-toolkit/env.d/buffer.env
# Then: source ~/.config/agent-toolkit/env.d/buffer.env
```

## Usage

1. Copy `config.template.json` into your MCP client config (or use your client's
   native OAuth flow for `https://mcp.buffer.com/mcp`).
2. Before creating or scheduling posts, run `social_studio.py lint-copy` and
   `social_studio.py check-duplicate` against local and external queues to avoid
   double-posting during shadow-mode migrations.
3. Keep all writes gated behind Review Inbox approval (`approval: explicit`).

## Uninstall

Remove the `buffer` entry from your MCP client config, run
`agent-toolkit mcp uninstall buffer` if configured, and delete
`~/.config/agent-toolkit/env.d/buffer.env`. Local drafts and brand profiles are
preserved.
