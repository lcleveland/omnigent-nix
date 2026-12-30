# Per-session homes: which user keys may pass

This answers [#48](https://github.com/lcleveland/omnigent-nix/issues/48), under map [#38](https://github.com/lcleveland/omnigent-nix/issues/38). Researched on 2026-12-29.

**Sources.**
- omnigent 0.27.0 as packaged here: `/nix/store/irbd2hhfknzydb85jzqnajr7jwzjgiyf-omnigent-env/lib/python3.13/site-packages/omnigent`. Paths below are relative to `omnigent/`.
- Upstream `main` at `3c16cfa` (2026-12-30), fetched with `gh api`. These files are byte-identical to 0.27.0: `harnesses/hermes_native/bridge.py`, `inner/kimi_acp_executor.py`, `harnesses/kimi_native/credentials.py` and `harnesses/opencode_native/provider.py`. `opencode_native/app_server.py` differs, but not in its env or config handling.
- Upstream PRs [#16396](https://github.com/omnigent-ai/omnigent/pull/16396), [#16482](https://github.com/omnigent-ai/omnigent/pull/16482) and [#15676](https://github.com/omnigent-ai/omnigent/pull/15676), and issues #16395, #15624 and #16403. All are open, and none has a review.
- The harness builds this flake ships:
  - hermes 1.1.2: `hermes_cli/config_defaults.py` `DEFAULT_CONFIG` and `hermes_cli/config.py:922-944` `_EXTRA_KNOWN_ROOT_KEYS`.
  - kimi-code 2.11.1: the config section of the `dist/main.mjs` zod schema.
  - opencode 2.6.7: `share/config.json`, the JSON Schema it ships.

No user config was read, nothing was logged in, and the running omnigent was not touched.

## Answer in one table

| Harness path | What reaches the session today | Keys the session must own | Allowlist → denylist? |
|---|---|---|---|
| hermes-native TUI and headless `hermes` (both call `write_policy_hook_config`) | 6 keys (`_USER_CONFIG_KEYS`, `harnesses/hermes_native/bridge.py:275`), plus copies of `.env` and `auth.json` | `hooks.pre_tool_call`, `hooks_auto_accept`, `mcp_servers.omnigent`; the messaging and gateway roots must also stay out | **Yes.** The policy gate is a hook that omnigent overwrites after the merge. |
| kimi-native TUI (`harnesses/kimi_native/credentials.py`) | **The whole `config.toml`**, with the Omnigent `[[hooks]]` appended; every other home entry is symlinked | (nothing to filter) | Not needed. It is already a passthrough. |
| headless `kimi -p` (`inner/kimi_executor.py:112-125`) | The whole home is copied, apart from bin, sessions, logs and caches | (nothing to filter) | Not needed. |
| governed `kimi acp`, used when a tool policy may apply (`inner/kimi_acp_executor.py:161,240-262`) | 6 keys (`_CONFIG_KEYS_KEPT`) | Approval mode, permission rules, hooks, MCP, trust, watch, experimental and skill dirs | **No.** This is a deliberate approval boundary, so only add keys that have been reviewed. |
| opencode-native (`runner/native/orchestration.py:2219-2240`, `harnesses/opencode_native/provider.py:1001`) | `providers`, `model` and `plugins` only. User MCP servers are switched off for bridge-owned sessions. | `permission(s)`, `mcp`, `instructions`, `server`, the omnigent plugin, plus `policies` and `automations` until they are checked | **Yes.** The ask-all gate is re-pinned through `OPENCODE_CONFIG_CONTENT`, which is merged last. |

## hermes

**How the session home is built** (`bridge.py:289-430`):
1. `_load_user_hermes_config()` keeps only the six allowlisted keys: `_config_version`, `model`, `providers`, `custom_providers`, `fallback_providers` and `credential_pool_strategies`.
2. Omnigent then writes its own entries on top:
   - `hooks_auto_accept = True`;
   - `hooks.pre_tool_call` set to the omnigent policy wrapper. The user's other `hooks` events are merged, and their `pre_tool_call` list is replaced.
   - `mcp_servers.omnigent`, the bridge `serve-mcp`. The user's other `mcp_servers` entries are merged.
3. It copies `.env` and `auth.json`, and writes `shell-hooks-allowlist.json` with only the omnigent hook in it.

The merge code already expects user `hooks` and `mcp_servers` (`existing_hooks`, `existing_mcp_servers`), but the allowlist stops them from ever arriving.

**Keys the session must own.**
- `hooks.pre_tool_call` is the Omnigent policy gate. It is overwritten after the merge, so a user's value cannot win.
- `hooks_auto_accept` is forced on so the gate never stops at the hook-consent prompt.
- `mcp_servers.omnigent` is the bridge to omnigent's own tools, and the user's servers are merged under it.
- `terminal.cwd` is nested. Its default is `"."`. If a user sets an absolute path, commands would run outside the session workspace, so pop it.

**Keys that must stay out.** These are the messaging and service roots:
- `gateway`, `platforms`, `telegram`, `discord`, `slack`, `whatsapp`, `signal`, `mattermost`, `matrix`;
- `webapp` and `dashboard`.

Upstream reports show why. A session home that starts a messaging gateway competes with the user's running gateway for the same bot token: #16396 reports "Telegram bot token already in use", and #15624 reports an unpaired WhatsApp exiting. #15676 forces WhatsApp off for the same reason.

These keys are only half of that problem. The token itself comes from the `.env` copy, which is separate from this question. #16396 filters `TELEGRAM_*`, and #15676 adds a dotenv override.

**Keys upstream is adding one at a time:**
- `plugins` (#16396, #16482): provider plugins, otherwise "Unknown provider";
- `telemetry` (#16396, #15676): otherwise the first-run consent prompt blocks the TUI.

Both pass automatically under a denylist. `plugins` also needs the `~/.hermes/plugins` directory linked in, which is what #16482 does; a config key cannot carry that.

**Is the flip safe? Yes, with the short denylist above.**
- Omnigent's policy runs as a hook that is written after the merge.
- The hook allowlist file is written fresh each time.
- Other keys change how hermes behaves but do not get around the hook.

**Risks the owner should know about.**
- *User hooks run without asking.* Merged user `hooks` (the other events) would run without hermes's consent prompt, because `hooks_auto_accept` is on. They are the user's own commands. Under the #38 decision, editing them in the UI already sits behind a confirm step.
- *Possibly unverified: delegation.* `delegation.backend` / `backends` can send subagents to another backend, and this research did not check whether those children fire `pre_tool_call`. The default is `backend: default` with `subagent_auto_approve: false`. If the check fails, `delegation` joins the denylist.
- *Files, not keys.* Skills, memories, `SOUL.md` and similar files under `~/.hermes` still do not reach the session, because only `.env` and `auth.json` are copied. That is a separate follow-up.

**Smallest patch** (one file, `harnesses/hermes_native/bridge.py`):

```python
# User keys a session must not inherit: the hook gate is omnigent's, and a
# messaging gateway in the session home fights the user's own for bot tokens.
_SESSION_DENIED_KEYS = frozenset({
    "hooks_auto_accept", "gateway", "platforms", "telegram", "discord", "slack",
    "whatsapp", "signal", "mattermost", "matrix", "webapp", "dashboard",
})

def _load_user_hermes_config() -> _ConfigObject:
    ...
        full = yaml.safe_load(user_config.read_text()) or {}
        kept = {k: v for k, v in full.items() if k not in _SESSION_DENIED_KEYS}
        if isinstance(kept.get("terminal"), dict):
            kept["terminal"] = {k: v for k, v in kept["terminal"].items() if k != "cwd"}
        return kept
```

Delete `_USER_CONFIG_KEYS`. The `hooks` and `mcp_servers` merges below it already do the right thing.

For tests, extend the upstream `tests/test_hermes_native_bridge.py` `write_policy_hook_config` cases to check four things:
- an unrelated key passes;
- a denied key is dropped;
- a user `pre_tool_call` loses to the wrapper;
- a user MCP server survives next to `omnigent`.

This makes the `plugins` / `telemetry` lines in #16396 and #16482 unnecessary, but the plugin-directory symlink is still needed.

## kimi

There are three paths, and only one of them filters.

1. **kimi-native** (`kimi_native/credentials.py:174-229`) symlinks every user home entry except `config.toml`, `sessions` and `session_index.jsonl`. It writes `config.toml` as the user's text unchanged, with two Omnigent `[[hooks]]` appended (`PreToolUse` and `PermissionRequest`). Every user setting already reaches the session.
2. **Headless `kimi -p`** (`inner/kimi_executor.py:112-125,756-775`) seeds a private home from the user's whole home, minus `bin`, `sessions`, logs and caches. That covers config, `mcp.json`, plugins, skills and trust. Every setting reaches it.
3. **Governed `kimi acp`** (`inner/kimi_acp_executor.py`) takes over from `kimi -p` whenever a TOOL_CALL policy may apply (`kimi_executor.py:1025-1035`). It is the only allowlist. The module docstring (`kimi_acp_executor.py:10-31`) says why:
   - `kimi -p` auto-approves every tool;
   - kimi's own config can approve ahead of omnigent: `default_permission_mode` auto/yolo, allowlists, project rules, hooks, MCP servers, experimental features and trust overrides.

   So this path keeps only the model and provider keys. It pins `default_permission_mode = "manual"`, `watch.enabled = false`, `workspace.require_trust = true`, an ask-all `permission.rules`, `extra_skill_dirs`, and an empty `mcp.json`, and makes those files read-only inside the sandbox.

**Keys the governed session must own:**
- `default_permission_mode`, `yolo`, `plan_mode` / `default_plan_mode`, `permission` and `hooks`;
- `mcp` (and `mcp.json`), `workspace` (trust), `watch`, `experimental`, `extra_skill_dirs`;
- the agent-spawning sections `subagent`, `swarm`, `background` and `services`, because omnigent already treats `Agent` / `AgentSwarm` as calls it cannot bind (`_KIMI_UNBOUND_TOOLS`).

**Is the flip safe? No.**
- A denylist here fails open. Kimi 2.x adds config sections often, and the docs say "an invalid section is ignored as a whole", so a new or renamed approval key would silently reach a process omnigent treats as governed.
- "Unavailable over broken" points the same way: keep the allowlist.

**Smallest patch: widen the allowlist one reviewed key at a time.** Candidates that only affect the model, UX or telemetry:
- `secondary_model`, `model_overrides`, `provider_registries` (this one can hold `api_key`, as `providers` already does);
- `loop_control`, `auto_session_title`;
- `telemetry`, `disable_feedback_survey`.

Each is a one-line addition to `_CONFIG_KEYS_KEPT`. Every governed key in the table above stays excluded.

For the settings editor this matters less than it looks. The kimi-native TUI and ungoverned `kimi -p` already see every setting. Only policy-governed headless turns see the reduced set, and that is the intended behaviour.

## opencode

**How the session is built** (`orchestration.py:2219-2240`):
1. `opencode serve` runs with per-session `XDG_CONFIG_HOME`, `XDG_DATA_HOME` and `XDG_STATE_HOME`. The parent's `OPENCODE_CONFIG`, `OPENCODE_CONFIG_CONTENT` and `OPENCODE_CONFIG_DIR` are dropped (`app_server.py:107-116,385-439`).
2. `build_opencode_config` synthesizes `permissions` (ask-all), `providers`, `model`, `mcp.servers`, `plugins` (omnigent's policy plugin) and `instructions`.
3. `maybe_merge_user_provider_config(..., include_user_mcp_servers=False)` adds the user's providers, model (only when the session has none) and plugins (`provider.py:1001-1068`). It reads `config.json`, `opencode.json` and `opencode.jsonc`, deep-merged. Ambient MCP servers are left out on purpose: "the agent spec plus the Omnigent relay … are the complete task-scoped tool allowlist".
4. The ask-all gate is pinned again in `OPENCODE_CONFIG_CONTENT`, which opencode merges after the repo and global config. It also replaces each agent's `permission` / `permissions` (`provider.py:165-227`).

The user's global `AGENTS.md` is prepended separately (`provider.py:363-405`).

**Keys the session must own.** The 2.6.7 schema accepts both v1 and v2 spellings, so deny both.
- `$schema`.
- `permission` / `permissions`. These are re-pinned through the content layer anyway; denying them as well is defence in depth.
- `mcp`: the task-scoped tool list.
- `instructions`: owned, and opencode 2.x ignores it.
- `server`: omnigent passes `--hostname`, `--port` and `--stdio` (`app_server.py:329-348`).
- `provider` / `providers`, `model` and `plugin` / `plugins`. These are already merged with the session's own entries winning, so leave them to the existing code.

**Deny until checked.** The schema describes `policies` as "Ordered policies controlling access to providers, tools, and integrations". It describes `automations` as able to "Run prompts, shell commands … on a timer, on a cron schedule, or on push events". Nobody has checked whether either goes through `permission.asked`, which is the hook omnigent's forwarder gates on.

**Everything else can pass:**
- `agent(s)`, `command(s)`, `default_agent`, `small_model`;
- `compaction`, `snapshot(s)`, `watcher`, `formatter`, `lsp`, `tools`, `tool_output`, `skills`;
- `shell`, `share`, `autoshare`, `autoupdate`, `update`, `username`, `layout`, `logLevel`, `timezone`;
- `worktree`, `media`, `warming`, `reference(s)`, `subagent_depth`, `experimental`;
- `enabled_providers` / `disabled_providers`, `identities`, `enterprise`, `websearch`, `attachment`, `mode`.

Per-agent permissions inside `agent(s)` are overridden by the session's ask-all rules (`provider.py:169-175`).

**Is the flip safe? Yes, for the top-level keys,** with the owned set above.

**Risks the owner should know about.**
- *Mixed v1/v2 shapes in one file.* A user's v1-shaped `agent` or `command` may now sit in the same file as omnigent's v2 keys. The schema allows both spellings; whether opencode migrates a mixed file cleanly is **unverified**.
- *`disabled_providers` can break the model.* It can turn off the provider the session pinned, which is the user's own choice but will show up as a model error.
- *Files, not keys.* Agents, commands and plugins defined as files under `~/.config/opencode/{agent,command,plugin}/` are still hidden by the per-session `XDG_CONFIG_HOME`. That is a separate follow-up.

**Smallest patch** (`harnesses/opencode_native/provider.py`, at the end of `maybe_merge_user_provider_config`):

```python
# Keys the session owns (or merges above); mcp stays out so the agent spec is the whole tool list.
# shortcut: policies/automations denied until checked against the permission.asked gate.
_SESSION_OWNED_KEYS = frozenset({
    "$schema", "provider", "providers", "model", "plugin", "plugins", "mcp",
    "permission", "permissions", "instructions", "server", "policies", "automations",
})
...
    for key, value in user.items():
        if key not in _SESSION_OWNED_KEYS:
            result.setdefault(key, value)
```

The other caller, `onboarding/opencode_auth.py:189-191`, reads only `providers` from the result, so it is unaffected. For tests, check that an unrelated key passes, `mcp` and `permission` do not, and a synthesized key wins.

## Upstream state

- No upstream PR or issue proposes flipping either list to a denylist. Searches for `HERMES_HOME`, kimi `config.toml` and opencode user config turn up only:
  - piecemeal hermes widenings: #16396 (`plugins` and `telemetry`, Telegram `.env` filter, MCP `TMPDIR`, 90 s first-input gate), #16482 (plugins with tests), #15676 (telemetry, WhatsApp off);
  - merged #1516 "use opencode user config", the origin of `maybe_merge_user_provider_config`.
- #16396 has no maintainer review. An `omni-resolve-agent` bot split its plugin part into #16482, and the author has proposed splitting the rest one issue per PR.
- A hermes denylist PR would overlap all three PRs in `write_policy_hook_config`. Land it after #16482, or describe it as superseding the key lines in #16396 and #15676.

## What this means for #38

| Harness | Recommendation |
|---|---|
| hermes | Flip to a denylist: one flake patch, one upstream PR. After that, settings written to `~/.hermes/config.yaml` reach every session, apart from the messaging and gateway roots. |
| kimi | No flip. The editor writes `~/.kimi-code/config.toml`, and native and ungoverned sessions see all of it. Governed ACP sessions see only the reviewed allowlist, and the UI should say so for that path. |
| opencode | Flip the top-level keys to a denylist: one flake patch, one upstream PR. File-based config directories stay a known gap. |
