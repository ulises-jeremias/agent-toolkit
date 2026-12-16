# X MCP Template (`xurl mcp`)

Official X CLI & stdio MCP bridge:
[`xdevplatform/xurl`](https://github.com/xdevplatform/xurl), pinned to verified
upstream commit `fd307f8effa803f8f9963faffadd552402847908` (MIT).

Note: `xdevplatform/xurl` bridges stdio JSON-RPC to the hosted X API v2 MCP
endpoint (`https://api.x.com/mcp`) and handles OAuth 2.0 PKCE token caching and
refresh in-process so tokens stay out of LLM prompts. Upstream does not publish
a `server.json` manifest at this commit.

## Prerequisites & Billing Reality

- **X Developer Console App + Pay-Per-Use Prepaid Credits:** Consumer X
  subscriptions (Basic / Premium / Premium+) do **not** include X Developer
  API v2 access.
- Register the OAuth 2.0 redirect URI `http://localhost:8080/callback` on your
  X Developer App (or configure `REDIRECT_URI`).
- Without X API credits, use Social Studio in **Draft-Only** mode (`$0` API
  spend).

## Install (`xurl`)

Install from the pinned commit or official release (verify SHA before running):

```bash
go install github.com/xdevplatform/xurl@fd307f8effa803f8f9963faffadd552402847908
# Or authenticate headless first:
xurl auth oauth2 --headless
```

## Required environment variables

- `CLIENT_ID` — OAuth 2.0 Client ID from your X Developer Console App
- `CLIENT_SECRET` — OAuth 2.0 Client Secret from your X Developer Console App

Keep credentials in your OS keychain or `~/.xurl/auth.yml` — never in repo or
project manifests.

## Usage

1. Copy `config.template.json` into your MCP client config and set `CLIENT_ID`
   and `CLIENT_SECRET` via secure environment / keychain injection.
2. Keep automated unsolicited AI replies disabled (`auto_reply_enabled: false`)
   and run `social_studio.py estimate-x-cost` before batch reads or URL posts.

## Uninstall

Remove the `x` entry from your MCP client config, run `agent-toolkit mcp uninstall x`
if configured, and remove `~/.xurl/auth.yml` and the `xurl` binary if no longer
needed. Local drafts and brand profiles in `~/.ai-workspace` are preserved.
