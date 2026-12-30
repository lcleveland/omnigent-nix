# Per-harness sensitive keys: secrets and command-running settings

This file answers [#46](https://github.com/lcleveland/omnigent-nix/issues/46), under map [#38](https://github.com/lcleveland/omnigent-nix/issues/38). It lists, for each of the 16 bundled harnesses, the config key paths that hold **secrets** and the key paths that **run commands**. These lists drive three things: the editor's write-only redaction, the confirm-before-save step, and the eval-time refusal of secrets in Nix `settings`.

Researched 2026-12-29 against the versions this flake ships (see [harness-settings-inventory.md](https://github.com/lcleveland/omnigent-nix/blob/research/harness-settings-inventory/docs/research/harness-settings-inventory.md) for versions, file paths and formats). No user config or credential was read, and nothing that logs in was run. The only binary run was `copilot help <topic>` with a scratch `HOME`.

## Notation

- `a.b.c` is a key path inside the named file. TOML tables and YAML maps use the same dots.
- `*` is any map key (a server name, a provider id, an event name).
- `[]` is any array element.
- `**` is any depth.
- **File** says which file the path lives in when it is not the harness's main settings file.
- ⚠ marks a path that could not be pinned to a version-exact primary source, or whose shape is inferred. The reason is given beside it.

## Rules that apply to every harness

1. **Some fields are both secret and command.** pi's `apiKey`, `headers.*`, MCP `env.*`, `headers.*` and `oauth.clientSecret` accept `!command`, which runs a shell command and uses its output. Those paths need redaction *and* the confirm step.
2. **Indirection is not a secret.** Many keys name an environment variable instead of holding the key: `env_key`, `api_key_env`, `envKey`, `key_env`, `bearer_token_env_var`, `*_env`. They are safe to show. A value written as `$VAR`, `${VAR}`, `{env:VAR}` or `${env:VAR}` in a secret path is a reference, not the secret. The editor can show such a value if it matches the reference syntax exactly, but redacting every value in a secret path is the safer and simpler rule.
3. **Free-form `env` and `headers` maps hold secrets in practice** (`GITHUB_PERSONAL_ACCESS_TOKEN`, `Authorization: Bearer …`). Every harness's own docs put tokens in them. Treat every value under those maps as secret, not just keys whose names look secret.
4. **Several files are secrets from top to bottom.** Never show them in an editor:
   - claude `~/.claude/.credentials.json` (Linux; [authentication docs](https://code.claude.com/docs/en/authentication))
   - codex `$CODEX_HOME/auth.json` (codex schema, `AuthCredentialsStoreMode`)
   - pi `auth.json`
   - goose `secrets.yaml`
   - kimi `credentials/`
   - hermes `.env` and `auth.json`
   - jcode `~/.jcode/auth.json`
   - copilot `providers.json`, whose keys the GitHub BYOK docs say are stored as plain text

   The sources for these are in the per-harness sections and the inventory doc.
5. **MCP servers and hooks often live outside the main settings file.** An editor that covers only the main file misses them. The file is named in each table below.
6. **Harnesses read each other's files.** grok loads hooks from `~/.claude/settings.json` and `~/.cursor/hooks.json` (grok embedded docs, `10-hooks.md`). devin's `read_config_from` imports Cursor, Claude Code, Copilot, Codex, Kiro and OpenCode config ([devin config-file](https://docs.devin.ai/cli/reference/configuration/config-file.md)). A command you change in claude's settings can therefore run under grok.
7. **Plugin, extension and marketplace keys load code**, but they do not name a command, so they are not in the command lists. They are listed under "Loads code" where they exist, in case the confirm step should also cover them.

## Summary

| Harness | Secrets inline in the main settings file? | Command-running keys in the main settings file | Other files with secrets or commands |
|---|---|---|---|
| claude | yes (`env.*`) | hooks, statusLine, credential helpers, fileSuggestion, processWrapper | `~/.claude.json`, `.mcp.json` (MCP) |
| codex | yes (`experimental_bearer_token`, MCP env/headers, OAuth secrets) | hooks, notify, MCP, auth/credential commands, headers helpers | `auth.json` |
| pi | no (settings) / yes (`models.json`, `mcp.json`) | `shellCommandPrefix`, `npmCommand`, `selfUpdateCommand`, `shellPath` | `models.json`, `mcp.json` (secrets that can also run `!command`) |
| opencode | yes | MCP, LSP, formatter, identities, shell, command templates | none |
| qwen | yes (`security.auth.apiKey`, `env`, MCP, channels) | hooks, MCP, statusLine, tool discovery/call, artifact upload | none |
| goose | no (by design), except `SECURITY_PROMPT_CLASSIFIER_TOKEN` and extension `envs`/`headers` | stdio extensions | `secrets.yaml` |
| kimi | yes (`providers.*.api_key`, `services.*.api_key`, …) | hooks, environments | `tui.toml` (editor, status line), `mcp.json` |
| hermes | yes (`model.api_key`, `providers.*.api_key`, …; hermes moves them to `.env` when it writes them itself) | hooks, MCP, quick_commands, secrets helper, TTS/STT command providers | `.env`, `auth.json` |
| cursor | no | `tokenCommand`, `awsAuthRefresh`, `statusLine.command` | `mcp.json`, `hooks.json` |
| kiro | no | none | `mcp.json`, agent JSON, `.kiro/hooks/*.json` |
| antigravity | yes (`sandboxProxy.http.password`) | `statusLine.command`, `title.command`, `editor` | `mcp_config.json`, `hooks.json` |
| devin | only if `proxy.url` embeds credentials | `hooks` | `mcp_config.json`, `.devin/hooks.v1.json` |
| genie | ⚠ assumed to match codex | ⚠ assumed to match codex | `~/.databrickscfg` |
| grok | yes (`model.*.api_key`, MCP env/headers, telemetry keys) | hooks, notification hooks, status line, auth provider, MCP, headers helper | `lsp.json`, `.mcp.json`, `hooks/*.json` |
| jcode | yes (`providers.*.api_key`, safety tokens, …) | hooks, spawn/focus hooks, dictation | `mcp.json`, `auth.json` |
| copilot | yes (`sandbox.userPolicy.network.proxy.password`) | `hooks`, `statusLine.command` | `providers.json`, `mcp-config.json`, `lsp-config.json`, `.github/hooks/*.json` |

## Per harness

### claude (Claude Code 2.1.358)

Sources:
- **[S]** Settings schema https://json.schemastore.org/claude-code-settings.json, fetched 2026-12-29. It is unversioned; the descriptions cite features up to v2.1.2xx, so it may lag 2.1.358 slightly.
- **[MCP]** https://code.claude.com/docs/en/mcp (live docs).
- **[SET]** https://code.claude.com/docs/en/settings (live docs).

Files: `~/.claude/settings.json`, `.claude/settings.json`, `.claude/settings.local.json`, managed settings; MCP in `~/.claude.json` and `.mcp.json`.

**Secrets**

| Path | File | Notes | Source |
|---|---|---|---|
| `env.*` | settings | Every value. The schema names `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`, `ANTHROPIC_AWS_API_KEY`, `ANTHROPIC_FOUNDRY_API_KEY`, `ANTHROPIC_FOUNDRY_AUTH_TOKEN`, `AWS_BEARER_TOKEN_BEDROCK`, `CLAUDE_CODE_OAUTH_TOKEN`, `CLAUDE_CODE_OAUTH_REFRESH_TOKEN`, `CLAUDE_CODE_CLIENT_KEY_PASSPHRASE`, `MCP_CLIENT_SECRET`, `ANTHROPIC_CUSTOM_HEADERS` and `OTEL_EXPORTER_OTLP_HEADERS` | [S] `env.properties` |
| `hooks.*[].hooks[].headers.*` | settings | `type: "http"` hooks | [S] `$defs.hookCommand` |
| `pluginConfigs.*.mcpServers.*.*` | settings | ⚠ "User configuration values for MCP servers". Values marked sensitive go to secure storage, so these should be non-secret, but nothing enforces that | [S] `pluginConfigs` |
| `mcpServers.*.env.*`, `mcpServers.*.headers.*` | `.mcp.json`, `~/.claude.json` | stdio env and remote headers | [MCP] |
| `projects.*.mcpServers.*.env.*`, `projects.*.mcpServers.*.headers.*` | `~/.claude.json` | Local-scope servers, stored "under that project's path" | [MCP] "Local scope" |

The MCP OAuth client secret (`--client-secret`) goes to secure storage, not to a file ([MCP]).

**Commands**

| Path | Notes | Source |
|---|---|---|
| `hooks.*[].hooks[].command`, `.args`, `.shell` | `type: "command"`. A `type: "mcp_tool"` hook calls an MCP tool instead (`server`, `tool`) | [S] `$defs.hookCommand` |
| `statusLine.command`, `subagentStatusLine.command` | | [S] |
| `fileSuggestion.command` | | [S] |
| `apiKeyHelper` | "Path to a script that outputs authentication values" | [S] |
| `awsCredentialExport`, `awsAuthRefresh`, `gcpAuthRefresh` | | [S] |
| `otelHeadersHelper` | | [S] |
| `processWrapper` | "Corporate launcher command placed in front of the background processes"; user, managed and `--settings` only | [S] |
| `policyHelper` | Managed settings only | [S] |
| `env.CLAUDE_CODE_SHELL_PREFIX`, `env.CLAUDE_CODE_PROCESS_WRAPPER`, `env.CLAUDE_CODE_SHELL` | Env vars in `env` that wrap or replace the shell | [S] `env.properties` |
| `mcpServers.*.command`, `.args`, `.headersHelper` | `.mcp.json`, `~/.claude.json` (also `projects.*.mcpServers.*`). `headersHelper` "executes … as an arbitrary shell command" | [MCP] "Use dynamic headers" |

Loads code: `enabledPlugins`, `extraKnownMarketplaces` ([S]).

### codex (Codex CLI 0.180.0)

Source **[S]**: https://github.com/openai/codex/blob/rust-v0.180.0/codex-rs/core/config.schema.json. File: `$CODEX_HOME/config.toml` (also project `.codex/config.toml` and profiles). Profiles (`profiles.*`) cannot set any of the keys below; checked against `definitions.ConfigProfile`.

**Secrets**

| Path | Notes |
|---|---|
| `model_providers.*.experimental_bearer_token` | |
| `model_providers.*.http_headers.*` | |
| `mcp_servers.*.env.*` | |
| `mcp_servers.*.http_headers.*` | |
| `mcp_servers.*.oauth.client_secret` | |
| `mcp_enterprise_managed_auth.idp.client_secret` | |
| `otel.exporter.*.headers.*`, `otel.trace_exporter.*.headers.*`, `otel.metrics_exporter.*.headers.*` | `*` is `otlp-http` or `otlp-grpc` |
| `features.multi_agent_v2.message_board_remote.bearer_token` | |
| `features.network_proxy.credentials.*` | ⚠ the fields have no descriptions; the shape suggests credential injection |
| `shell_environment_policy.set.*` | Env values given to tool subprocesses |
| `model_providers.*.credential_file` | A path to a Google ADC file, not the secret itself; show it |

All of these are from [S]. The indirection keys are safe to show: `env_key`, `env_http_headers`, `bearer_token_env_var`, `env_vars`, `http_headers_helper_env_vars`.

**Commands**

| Path | Notes |
|---|---|
| `hooks.*[].hooks[].command`, `.commandWindows` | `type: "command"` (`definitions.HookHandlerConfig`) |
| `notify` | argv array |
| `mcp_servers.*.command`, `.args` | |
| `mcp_servers.*.http_headers_helper` | "Local shell command that prints a JSON object of HTTP headers" |
| `otel.headers_helper` | |
| `model_providers.*.auth.command`, `.args` | "Command-backed bearer-token configuration" |
| `model_providers.*.aws.credential_export.command`, `.args` | |
| `model_providers.*.aws.auth_refresh.command`, `.args` | |
| `model_providers.*.gateway_oauth.credential_export` | "Command that prints a gateway access token" |

All from [S]. Loads code: `plugins`, `marketplaces`.

### pi (pi-coding-agent 1.12.0)

Source **[S]**: the JSON Schemas shipped in the package, `lib/node_modules/pi-monorepo/schemas/{settings,models,mcp}.schema.json`. These are the schemas behind https://pi.dev/schemas/settings.schema.json, at this version. Files: `~/.pi/agent/settings.json`, `models.json`, `mcp.json` (project `.pi/` equivalents after trust); `auth.json` is secret in full.

**Secrets** (every one also runs a command when its value starts with `!`)

| Path | File | Schema description |
|---|---|---|
| `providers.*.apiKey` | `models.json` | "Literal key, "$NAME" environment interpolation, or "!command" output." |
| `providers.*.headers.*`, `providers.*.models[].headers.*`, `providers.*.modelOverrides.*.headers.*`, `providers.*.imageModelOverrides.*.headers.*`, `providers.*.classifierModelOverrides.*.headers.*` | `models.json` | "Values resolve like apiKey." |
| `mcpServers.*.env.*`, `mcpServers.*.headers.*` | `mcp.json` | "may reference environment variables (${NAME}) or run a command (!cmd)" |
| `mcpServers.*.oauth.clientSecret` | `mcp.json` | same |

**Commands**

| Path | File | Notes |
|---|---|---|
| any value above starting with `!` | `models.json`, `mcp.json` | see above |
| `mcpServers.*.command`, `.args` | `mcp.json` | |
| `shellCommandPrefix` | settings | "Prefix prepended to every bash command" |
| `shellPath` | settings | the shell binary |
| `npmCommand` | settings | argv used for package installs |
| `selfUpdateCommand` | settings | argv `pi update` runs |

`mcpServers.*.auth` sends a pi provider's credential and is not itself a secret. Loads code: `packages`, `extensions` (settings).

### opencode (opencode 2.6.7)

Sources: **[S]** the packaged schema `share/config.json` (same as https://opencode.ai/config.json at 2.6.7); **[CMD]** https://opencode.ai/docs/commands (live). File: `opencode.json(c)` at every config layer. Both the v2 keys and the legacy v1 keys (`provider`, `agent`, `mcp` without `servers`) are listed, because both are accepted.

**Secrets**

| Path | Notes |
|---|---|
| `provider.*.options.apiKey` | v1 |
| `provider.*.models.*.headers.*` | v1 |
| `providers.*.headers.*`, `providers.*.models.*.headers.*`, `providers.*.models.*.variants[].headers.*` | v2 |
| `providers.*.settings.tls.key` | "PEM private key, usually `{file:/path/to/client.key}`" |
| `identities.*.client_secret` | `type: "oidc"` identities |
| `mcp.*.environment.*`, `mcp.*.headers.*`, `mcp.*.oauth.clientSecret` | v1 |
| `mcp.servers.*.environment.*`, `mcp.servers.*.headers.*`, `mcp.servers.*.oauth.client_secret` | v2 |
| `agents.*.request.headers.*` | |
| `lsp.*.env.*`, `formatter.*.environment.*` | env given to spawned tools |

All from [S]. `providers.*.env` and `provider.*.env` are arrays of env var *names* and are safe to show. Credentials from `opencode auth` live outside the config.

**Commands**

| Path | Notes | Source |
|---|---|---|
| `mcp.*.command`, `mcp.servers.*.command` | argv array | [S] |
| `lsp.*.command`, `formatter.*.command` | | [S] |
| `identities.*.command` | `type: "command"`: "Program and arguments that print a token" | [S] |
| `shell` | "Default shell to use for terminal and shell tool execution" | [S] |
| `command.*.template`, `commands.*.template` | ⚠ the schema only says "Command configuration". [CMD] says a template's ``!`cmd` `` blocks run "outside the agent's tool permission flow" | [S], [CMD] |

Loads code: `plugin` (deprecated), `plugins` ([S]). `automations` (a boolean) turns on timed prompts and shell commands, but it names no command.

### qwen (Qwen Code 0.30.6)

Sources at tag v0.30.6: **[S]** `packages/vscode-ide-companion/schemas/settings.schema.json`; **[D]** `docs/users/configuration/settings.md`; **[CH]** `docs/users/features/channels/overview.md`; **[M]** `docs/users/features/mcp.md`. File: `settings.json` at every scope.

**Secrets**

| Path | Notes | Source |
|---|---|---|
| `security.auth.apiKey` | "API key for OpenAI compatible authentication." | [S] |
| `experimental.liveVoice.apiKey` | DashScope key | [S] |
| `env.*` | fallback environment variables; holds keys in practice | [S] |
| `hooks.*[].hooks[].env.*`, `hooks.*[].hooks[].headers.*` | | [S] |
| `mcpServers.*.env.*`, `mcpServers.*.headers.*` | the schema says only `additionalProperties: true`; fields from [D] "mcpServers" | [D] |
| `mcpServers.*.oauth.clientSecret` | | [M] |
| `modelProviders.*[].generationConfig.customHeaders.*` | ⚠ schema is `additionalProperties: true`; documented in `model-providers.md` | [D] |
| `channels.*.token`, `channels.*.clientSecret`, `channels.*.secret` | bot tokens and app secrets; the docs advise `$ENV` references | [CH] |

`modelProviders.*[].envKey`, `memory.mem0.envKey` and `omni.delivery.upload.apiKeyEnv` only name a variable ("Credentials are never persisted in settings").

**Commands**

| Path | Notes | Source |
|---|---|---|
| `hooks.*[].hooks[].command`, `.args`, `.shell` | `type: "command"` | [S] |
| `mcpServers.*.command`, `.args` | | [D] |
| `mcp.serverCommand` | "Command to start an MCP server." | [S] |
| `tools.discoveryCommand`, `tools.callCommand` | | [S] |
| `ui.statusLine.command` | `type: "command"` | [S], [D] |
| `artifact.host.uploadCommand` | "run with execFile (no shell)" | [S] |

`advanced.bugCommand` is a URL template, not a command ([D]).

### goose (goose-cli 1.60.2)

Sources at tag v1.60.2 (github.com/block/goose): **[X]** `crates/goose-agent/src/extension.rs` (`enum ExtensionConfig`); **[XC]** `crates/goose/src/agents/extension_config.rs`; **[CF]** `documentation/docs/guides/config-files.md`; **[ENV]** `documentation/docs/guides/environment-variables.md`. File: `~/.config/goose/config.yaml`.

goose does not read provider API keys from `config.yaml` ("A key placed there is ignored", [CF]). They go to the keyring or to `secrets.yaml`, which is secret in full.

**Secrets**

| Path | Notes | Source |
|---|---|---|
| `extensions.*.envs.*` | literal env values for stdio and HTTP extensions | [X] |
| `extensions.*.headers.*` | `type: streamable_http` | [X] |
| `SECURITY_PROMPT_CLASSIFIER_TOKEN` | listed as a root-level `config.yaml` setting | [CF] |

`extensions.*.env_keys` and `extensions.*.client_secret_key` name keyring entries and are safe to show ([X]: they are resolved through `merge_environments`).

**Commands**

| Path | Notes | Source |
|---|---|---|
| `extensions.*.cmd`, `extensions.*.args` | `type: stdio` | [X], [CF] |
| `GOOSE_SEARCH_PATHS` | prepended to the PATH that extension commands are looked up in | [CF] |
| `GOOSE_PROMPT_EDITOR`, `GOOSE_SHELL` | ⚠ documented as env vars only ([ENV]); [CF] says "Additional environment variables may also be supported in config.yaml" | [ENV], [CF] |

`slash_commands[]` points at recipe files and runs no command by itself ([CF]). `builtin` and `platform` extensions run in-process ([XC]).

### kimi (Kimi Code CLI 2.11.1)

Sources at tag `@moonshot-ai/kimi-code@2.11.1` (github.com/MoonshotAI/kimi-code): **[C]** `docs/en/configuration/config-files.md`; **[M]** `docs/en/customization/mcp.md`; **[H]** `docs/en/customization/hooks.md`. Files: `~/.kimi-code/config.toml`, `tui.toml`, `mcp.json` (user and project).

**Secrets**

| Path | File | Notes | Source |
|---|---|---|---|
| `providers.*.api_key` | config.toml | "written in plain text in the config file" | [C] |
| `providers.*.env.*` | config.toml | e.g. `KIMI_API_KEY = "sk-xxx"` | [C] |
| `providers.*.custom_headers.*` | config.toml | | [C] |
| `provider_registries.*.api_key` | config.toml | | [C] |
| `services.*.api_key`, `services.*.custom_headers.*` | config.toml | `moonshot_search`, `moonshot_fetch` | [C] |
| `environments.*.env.*` | config.toml | e.g. `SANDBOX_TOKEN` | [C] |
| `mcpServers.*.env.*`, `mcpServers.*.headers.*` | mcp.json | | [M] |

`providers.*.oauth` is a reference (`storage`, `key`) to the `credentials/` store, not a secret. `api_key_env` and `bearerTokenEnvVar` name variables.

**Commands**

| Path | File | Notes | Source |
|---|---|---|---|
| `hooks[].command` | config.toml | "The shell command to run when triggered" | [H], [C] |
| `environments.*.command`, `.args` | config.toml | launcher executable | [C] |
| `environments.*` with `type = "ssh"` or `"docker"` | config.toml | runs the system `ssh` or `docker exec … sh -c`; `remoteBin` is what runs on the target | [C] |
| `editor.command` | tui.toml | external editor | [C] "tui.toml" |
| `status_line.command` | tui.toml | | [C] "tui.toml" |
| `mcpServers.*.command`, `.args` | mcp.json | | [M] |

omnigent's private `KIMI_CODE_HOME` copies only `providers`, `models`, `default_model`, `default_provider`, `thinking` and `model_catalog` (inventory doc). So `providers.*.api_key` and `providers.*.env.*` do reach omnigent sessions.

### hermes (Hermes Agent 1.1.2, commit d8778557)

Sources: **[SRC]** `hermes_cli/config_defaults.py` (`DEFAULT_CONFIG`) in the packaged source; docs at commit d8778557 under `apps/docs/content/en/user-guide/`: **[CFG]** `configuration.mdx`, **[HK]** `features/hooks.md`, **[MCP]** `features/mcp.md`, **[SEC]** `secrets/command.md`, **[TTS]** `features/tts.md`. Files: `~/.hermes/config.yaml`; `.env` and `auth.json` are secret in full.

When hermes writes a secret itself (`hermes config set`, the dashboard), it stores the value in `.env` and leaves a `${VAR}` reference in `config.yaml` ([CFG], lines 69–84). A hand-written `config.yaml` can still hold literal keys.

**Secrets**

| Path | Notes | Source |
|---|---|---|
| `model.api_key` | | [CFG] |
| `providers.*.api_key` | | [CFG] |
| `custom_providers[].api_key` | | [CFG] |
| `fallback_providers[].api_key` | ⚠ by analogy with `providers`; not listed explicitly | [CFG] |
| `auxiliary.*.api_key` | | [SRC], [CFG] |
| `delegation.api_key` | | [SRC], [CFG] |
| `dashboard.basic_auth.password`, `.password_hash`, `.secret` | | [SRC] |
| `mcp_servers.*.env.*`, `mcp_servers.*.headers.*`, `mcp_servers.*.oauth.client_secret` | | [MCP] |
| `terminal.docker_env.*` | "literal `KEY=value` pairs … the values live in your `config.yaml`" | [CFG] |

`custom_providers[].key_env`, `secrets.*.access_token_env` and `secrets.*.service_account_token_env` name variables.

**Commands**

| Path | Notes | Source |
|---|---|---|
| `hooks.*[].command` | "runs via shlex.split, shell=False" | [HK] |
| `mcp_servers.*.command`, `.args` | | [MCP] |
| `quick_commands.*.command` | e.g. `systemctl status hermes-agent` | [CFG] |
| `secrets.command.command` | "Helper run via `/bin/sh -c`" | [SEC] |
| `tts.providers.*.command` | `type: command` | [TTS] |
| `stt.providers.*.command` | `type: command` | [CFG] (STT section) |
| `browser.executable_path`, `browser.chromium_args` | | [SRC] |
| `terminal.shell_init_files` | sourced into the terminal shell | [SRC] |
| `terminal.backend` (`ssh`, `docker`, `modal`, …), `terminal.docker_extra_args` | changes where every tool command runs | [CFG], [SRC] |

hermes asks before running a new `(event, command)` hook pair, but only in a foreground `hermes chat`. "The gateway, cron, … `hermes acp` and CI never prompt", and `hooks_auto_accept: true` skips the prompt everywhere ([HK] "Consent model"). Under omnigent the omnigent confirm step may be the only one. Loads code: `plugins`.

omnigent's per-session `HERMES_HOME` copies only `_config_version`, `model`, `providers`, `custom_providers`, `fallback_providers` and `credential_pool_strategies` (inventory doc). So of the keys above, only the model and provider API keys reach omnigent sessions today.

### cursor (cursor-agent 2026.12.15)

Source **[B]**: the zod schemas in the packaged bundle `share/cursor-agent/index.js` (the `cli-config.json` object, the MCP server object, and the `hooks.json` loader). cursor.com's CLI docs now redirect to docs.grok.com, so the bundle is the only version-exact source. Files: `~/.cursor/cli-config.json`, `~/.cursor/mcp.json` and `.cursor/mcp.json`, `~/.cursor/hooks.json` and `.cursor/hooks.json`.

**Secrets**

| Path | File | Notes |
|---|---|---|
| `mcpServers.*.env.*`, `mcpServers.*.headers.*`, `mcpServers.*.auth.CLIENT_SECRET` | mcp.json | `envFile` is a path to an env file; show the path |

`cli-config.json` holds no secret key. The API key comes from `--api-key`, `CURSOR_API_KEY` or `CURSOR_API_KEY_FILE`. `bedrock.teamExternalId` is borderline; treat it as non-secret.

**Commands**

| Path | File | Notes |
|---|---|---|
| `tokenCommand` | cli-config.json | also `CURSOR_TOKEN_COMMAND`: "Command that prints trusted issuer credentials" |
| `awsAuthRefresh` | cli-config.json | |
| `statusLine.command` | cli-config.json | `type: "command"` |
| `mcpServers.*.command`, `.args` | mcp.json | |
| `hooks.*[].command` | hooks.json | ⚠ shape inferred: the bundle reads `hooks.json` from these paths and builds handlers with `command`, `timeout`, `failClosed` and `loop_limit`, but the outer `{version, hooks}` layout was not pinned |

### kiro (kiro-cli 3.13.0)

Sources (live, unversioned): **[SET]** https://kiro.dev/docs/reference/settings/ (updated 2026-12-17); **[AG]** https://kiro.dev/docs/custom-agents/configuration-reference/; **[HK]** https://kiro.dev/docs/hooks/. Files: `~/.kiro/settings/cli.json` (main settings), `~/.kiro/settings/mcp.json` and `<cwd>/.kiro/settings/mcp.json`, agent JSON files, `.kiro/hooks/*.json`.

**Secrets**

| Path | File | Notes | Source |
|---|---|---|---|
| `mcpServers.*.env.*`, `mcpServers.*.headers.*` | mcp.json, agent JSON | the docs advise `${VAR}` "keeping secrets out of the config file" | [AG] |

`cli.json` documents no secret settings ([SET]). `mcpServers.*.oauth.clientId` is not a secret.

**Commands**

| Path | File | Notes | Source |
|---|---|---|---|
| `mcpServers.*.command`, `.args` | mcp.json, agent JSON | | [AG] |
| `hooks[].action.command` | agent JSON | `action.type: "command"` | [AG] "Hooks field" |
| standalone hook files | `.kiro/hooks/*.json` | ⚠ the field layout of standalone files was not pinned; [AG] says they hold the same hooks | [AG], [HK] |

`cli.json` documents no command-running setting ([SET]).

### antigravity (antigravity-cli 1.6.2, `agy`)

Sources: **[S]** https://antigravity.google/schemas/v1/settings.json; **[M]** https://antigravity.google/docs/cli/mcp; **[H]** https://antigravity.google/docs/cli/hooks. These are unversioned but describe 1.6.x. Files: `~/.gemini/antigravity-cli/settings.json`, `~/.gemini/config/mcp_config.json` and `<ws>/.agents/mcp_config.json`, `~/.gemini/config/hooks.json` and `<ws>/.agents/hooks.json`.

**Secrets**

| Path | File | Source |
|---|---|---|
| `sandboxProxy.http.password` (and `username`) | settings | [S] |
| `mcpServers.*.env.*`, `mcpServers.*.headers.*`, `mcpServers.*.oauth.clientSecret` | mcp_config.json | [M] "MCP configuration properties" |

`GEMINI_API_KEY` comes from the environment only.

**Commands**

| Path | File | Notes | Source |
|---|---|---|---|
| `statusLine.command` | settings | "run, through sh -c" | [S] |
| `title.command` | settings | same | [S] |
| `editor` | settings | "Any other value is run as the editor command" (anything except `auto`) | [S] |
| `mcpServers.*.command`, `.args` | mcp_config.json | | [M] |
| `**.command` where the handler's `type` is `"command"` | hooks.json | Tool events wrap handlers in `{matcher, hooks}` groups; SessionStart, PreInvocation, PostInvocation and Stop list handlers directly | [H] |

`settings.json` `hooks` is "Not read from settings.json" ([S]).

### devin (devin-cli 3000.18.13)

Sources (live, unversioned): **[C]** https://docs.devin.ai/cli/reference/configuration/config-file.md; **[M]** https://docs.devin.ai/cli/extensibility/mcp/configuration.md; **[H]** https://docs.devin.ai/cli/extensibility/hooks/overview.md. Files: `~/.config/devin/config.json` and project `.devin/config.json`; `mcp_config.json` (user, project); `.devin/hooks.v1.json`.

**Secrets**

| Path | File | Notes | Source |
|---|---|---|---|
| `mcpServers.*.env.*`, `mcpServers.*.headers.*`, `mcpServers.*.oauthClientSecret` | mcp_config.json (older versions: config.json) | | [M], [C] |
| `proxy.url` | config.json | ⚠ only when it embeds `user:pass@` | [C] |

**Commands**

| Path | File | Source |
|---|---|---|
| `hooks.*[].hooks[].command` | config.json, `.devin/hooks.v1.json` (`<Event>[].hooks[].command` at the top level) | [H], [C] |
| `mcpServers.*.command`, `.args` | mcp_config.json | [M] |
| `read_config_from` | imports other harnesses' MCP servers and hooks | [C] |

### genie (Databricks Genie Code CLI 0.6.0)

Source: none version-exact. Genie is a closed-source fork of Codex (inventory doc). These are the codex paths above, kept only where the key name appears as a string in `libexec/genie/bin/genie`: `http_headers_helper`, `headers_helper`, `experimental_bearer_token`, `bearer_token_env_var`, `credential_export`, `auth_refresh`, `env_http_headers`, `client_secret`, `notify`, `hooks`, `commandWindows`, `mcp_servers` and `shell_environment_policy` were all found.

- **Secrets** ⚠: the codex secret list, in `$GENIE_HOME/config.toml`. Databricks OAuth lives in `~/.databrickscfg`, outside the config.
- **Commands** ⚠: the codex command list.

Treat every genie path as uncertain until a schema or docs appear.

### grok (Grok Build 1.0.112)

Source **[G]**: the docs embedded in the 1.0.112 binary. Their file names are `02-authentication.md`, `05-configuration.md`, `07-mcp-servers.md`, `10-hooks.md`, `11-custom-models.md`, `25-status-line.md` and `26-config-reference.md`. docs.grok.com describes 2.x and was not used. Files: `~/.grok/config.toml` (also project `.grok/config.toml` for `[mcp_servers]`, `[plugins]` and `[permission]` only), `.mcp.json`, `~/.grok/lsp.json`, `~/.grok/hooks/*.json`.

**Secrets**

| Path | Notes |
|---|---|
| `model.*.api_key` | "API key for this provider" |
| `model.*.extra_headers.*` | "sent verbatim", e.g. Anthropic's `x-api-key` |
| `mcp_servers.*.env.*`, `mcp_servers.*.headers.*` | |
| `telemetry.events_api_key`, `telemetry.mixpanel_token` | |

`model.*.env_key`, `model.*.env_http_headers`, `mcp_servers.*.bearer_token_file` (a path) and the OAuth `clientSecretEnvVar` are references.

**Commands**

| Path | Notes |
|---|---|
| `hooks.*[].hooks[].command`, `.args` | also in `~/.grok/hooks/*.json`, plus grok's reading of `~/.claude/settings.json` and `~/.cursor/hooks.json` (`10-hooks.md`) |
| `ui.notifications.hooks[].command` | "Shell command to run" |
| `ui.status_line.command` | `type = "command"` |
| `auth.auth_provider_command` | also `GROK_AUTH_PROVIDER_COMMAND` |
| `mcp_servers.*.command`, `.args` | also in `.mcp.json` |
| `mcp_servers.*.headers_helper` | `headersHelper` in `.mcp.json`; "runs through `sh -c`" |
| `lspServers.*.command` | ⚠ in `lsp.json`; the field name follows the plugin `.lsp.json` format and was not pinned |

All from [G].

### jcode (jcode 1.12.0)

Sources at tag v1.12.0 (github.com/1jehuang/jcode): **[T]** `crates/jcode-config-types/src/lib.rs`; **[W]** `crates/jcode-config-types/src/web_search.rs`; **[D]** `crates/jcode-base/src/config/default_file.rs` (the commented template); **[P]** `crates/jcode-base/src/mcp/protocol.rs`. Files: `~/.jcode/config.toml`, `~/.jcode/mcp.json` (also the project's `.jcode/mcp.json`, `.mcp.json` and `.claude/mcp.json`); `~/.jcode/auth.json` is secret in full.

The inventory doc said jcode keeps no key inline; that is wrong. `NamedProviderConfig` has `api_key` beside `api_key_env` ([T]).

**Secrets**

| Path | Source |
|---|---|
| `providers.*.api_key`, `providers.*.headers.*` | [T] `NamedProviderConfig` |
| `websearch.bing_api_key`, `websearch.custom.headers.*` | [W] |
| `safety.email_password`, `safety.telegram_bot_token`, `safety.discord_bot_token`, `safety.jade_relay_token`, `safety.jade_relay_token_id` | [T] `SafetyConfig` |
| `safety.ntfy_topic` | ⚠ the template calls it "your-secret-topic": anyone who knows it can read the notifications ([D]) |
| `mcpServers.*.env.*`, `mcpServers.*.headers.*` | [P] `McpServerConfig` (mcp.json) |

`providers.*.env_file` is a path; `*_api_key_env` and `websearch.custom.header_env` name variables.

**Commands**

| Path | Notes | Source |
|---|---|---|
| `hooks.turn_start`, `.turn_end`, `.session_start`, `.session_end`, `.pre_tool`, `.post_tool`, `.post_tool_feedback` | each a command or list of commands (`HookCommands`) | [T] `HooksConfig`, [D] |
| `hooks.pre_tool_transform` | | [T], [D] |
| `terminal.spawn_hook`, `terminal.focus_hook` | | [T] `TerminalConfig`, [D] |
| `dictation.command` | "External speech-to-text command" | [D] |
| `dictation.recorder` | ⚠ the template shows a recorder command (`arecord …`) beside `[dictation]`; the exact table was not pinned | [D] |
| `mcpServers.*.command`, `.args` | mcp.json | [P] |

### copilot (GitHub Copilot CLI 1.0.112)

Sources: **[HC]** `copilot help config`, **[HM]** `copilot help mcp`, **[HL]** `copilot help lsp` (1.0.112, scratch `HOME`); **[BYOK]** https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/use-byok-models; **[HK]** https://docs.github.com/en/copilot/reference/hooks-configuration (both live). Files: `~/.copilot/settings.json` (and repo `.github/copilot/settings(.local).json`), `mcp-config.json`, `.mcp.json` and `.github/mcp.json`, `providers.json`, `lsp-config.json`, `.github/hooks/*.json`.

**Secrets**

| Path | File | Notes | Source |
|---|---|---|---|
| `sandbox.userPolicy.network.proxy.password` | settings.json | "redacted by /settings show" | [HC] |
| `hooks.*[].env.*`, `hooks.*[].headers.*` | settings.json, `.github/hooks/*.json` | `type: "http"` hooks take `headers` | [HK] |
| `mcpServers.*.env.*`, `mcpServers.*.headers.*` | mcp-config.json, `.mcp.json` | | [HM] |
| `providers[].apiKey`, `providers[].bearerToken` | providers.json | "Credentials entered in this file are stored as plain text" | [BYOK] |

`storeTokenPlaintext` is a boolean, not a secret ([HC]).

**Commands**

| Path | File | Notes | Source |
|---|---|---|---|
| `hooks.*[].bash`, `.powershell`, `.command`, `.exec`, `.args` | settings.json ("same schema as .github/hooks/*.json"), `.github/hooks/*.json` (`{version: 1, hooks: {…}}`) | | [HC], [HK] |
| `statusLine.command` | settings.json | "run with the platform shell" | [HC] |
| `powershellFlags` | settings.json | Windows only | [HC] |
| `mcpServers.*.command`, `.args` | mcp-config.json, `.mcp.json` | | [HM] |
| `lspServers.*.command`, `.args` (or a `bash`/`powershell` script) | lsp-config.json, `.github/lsp.json` | | [HL] |

## Open items

- **genie**: no schema and no source. Every path is inferred from codex.
- **cursor `hooks.json`**: the outer layout is inferred.
- **kiro standalone hook files**: the field layout was not pinned.
- **grok `lsp.json`**: the field name was not pinned.
- **claude**: the schemastore schema is unversioned and may lag 2.1.358 by a few keys. Rerun the extraction against the schema at each bump.
- **Live, unversioned docs**: kiro, antigravity, devin, the copilot web docs and opencode's commands page may already describe newer builds than the ones shipped. Each bump should recheck them.
