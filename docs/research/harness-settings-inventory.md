# Per-harness settings and model inventory

This file answers [#39](https://github.com/lcleveland/omnigent-nix/issues/39), under map [#38](https://github.com/lcleveland/omnigent-nix/issues/38). It was researched on 2026-12-29 against the harness versions this flake ships and against omnigent 0.27.0 as packaged here.

**Sources.** Every claim comes from one of these:
- the upstream docs or source, pinned to the release tag or commit where one exists;
- the packaged binary's `--help` or bundled files in `/nix/store`;
- omnigent's own source. That is the omnigent 0.27.0 tree this flake builds (`/nix/store/irbd2hhfknzydb85jzqnajr7jwzjgiyf-omnigent-env/lib/python3.13/site-packages/omnigent`, paths below are relative to `omnigent/`), with this flake's `patches/` applied.

**How it was checked.** Binaries were run only with `--help`/`--version`, with a scratch HOME. No model-listing command was run, because each one needs auth or network. Where something could not be confirmed, it says **unknown**.

## Summary table

"Live list" means a command or API that returns the model list without prompting. Almost every live list needs auth and usually network, so the "no auth" column flags the few that do not.

| Family | Version | Harness config (format) | Schema | Model: config key / flag / env | Mid-session switch | List models non-interactively | No auth? | Settings writable by a tool |
|---|---|---|---|---|---|---|---|---|
| claude | 2.1.358 | `~/.claude/settings.json` + project `.claude/settings*.json` (JSON) | schemastore (lags) | `model` / `--model` / `ANTHROPIC_MODEL` | yes (`/model`; SDK `set_model`) | no CLI; Agent SDK `supportedModels()` over stream-json | unknown | stream-json `apply_flag_settings` (session); no file setter |
| codex | 0.180.0 | `$CODEX_HOME/config.toml` + project + profiles (TOML) | `config.schema.json` at tag | `model` / `-m` / `-c model=` | yes (`/model`; app-server `thread/settings/update`) | `codex debug models [--bundled]` (JSON); app-server `model/list` | `--bundled` offline | app-server `config/value/write`, `config/batchWrite` |
| pi | 1.12.0 | `~/.pi/agent/settings.json` + `models.json` (JSON) | pi.dev schema | `defaultModel` / `--model` / none | yes (`/model`; RPC `set_model`) | `pi --list-models` (text); RPC `get_available_models` (JSON) | no (lists authed providers) | no setter (file edit) |
| opencode | 2.6.7 | `~/.config/opencode/opencode.json(c)` + project (JSON/JSONC) | opencode.ai/config.json | `model` / `--model` (docs) / none (inline config via `OPENCODE_CONFIG_CONTENT`) | yes (`/models`; ACP config option; HTTP) | `opencode models`; HTTP server | models.dev catalog, unknown | `OPENCODE_CONFIG_CONTENT`; `opencode reload` |
| qwen | 0.30.6 | `~/.qwen/settings.json` + project + `/etc` (JSON) | JSON Schema at tag | `model.name` / `-m` / `OPENAI_MODEL` | yes (`/model`; ACP) | no CLI; ACP `session/new` `availableModels` (from settings) | yes (from settings) | no setter (file edit) |
| goose | 1.60.2 | `~/.config/goose/config.yaml` (YAML) | none | `providers.<id>.model` + `active_provider` / `--model` / `GOOSE_MODEL` | yes (`/model`; ACP) | no CLI; ACP `_goose/unstable/providers/*` | inventory: unknown; live: no | ACP `_goose/unstable/config/upsert` |
| kimi | 2.11.1 | `~/.kimi-code/config.toml` (TOML) | none (zod) | `default_model` (alias) / `-m` / `KIMI_MODEL_NAME` | yes (`/model`; ACP) | **`kimi provider list --json`** (configured models) | **yes** | `kimi provider add/remove`; no generic setter |
| hermes | 1.1.2 | `~/.hermes/config.yaml` + `.env` + `auth.json` (YAML) | none (in code) | `model.default` + `model.provider` / `-m`, `--provider` / `HERMES_INFERENCE_MODEL` | yes (`/model`, `--global` persists; ACP) | **no CLI**; ACP `session/new` models; dashboard REST; JSON caches in `$HERMES_HOME` | caches/static catalog yes; live no | **`hermes config get/set/unset`** |
| cursor | 2026.12.15 | `~/.cursor/cli-config.json` (JSON) | none (zod in bundle) | `selectedModel` / `--model id[params]` / none | likely (`/model`, ACP); undocumented | `cursor-agent models` (text) | no | no setter |
| kiro | 3.13.0 | `~/.kiro/settings/cli.json` + workspace (JSON) | none | `chat.defaultModel` / `--model` / none | yes (`/model`, `/effort`) | `kiro-cli chat --list-models --format json` | no | **`kiro-cli settings KEY VALUE`** |
| antigravity | 1.6.2 | `~/.gemini/antigravity-cli/settings.json` (JSON) | antigravity.google schema | `model` / `--model` / none | yes (`/model`) | `agy models` (text) | no | `agy --settings '<json>'` (session only) |
| devin | 3000.18.13 | `~/.config/devin/config.json` + project (JSONC) | none | `agent.model` / `--model` / `DEVIN_MODEL` | yes (`/model`) | `devin models list --format json` | no | no setter |
| genie | 0.6.0 | `$GENIE_HOME/config.toml` (TOML, Codex fork) | none | `model` / **no flag** / none | likely (`/model`); unverified | no CLI; app-server `model/list` | no | app-server `config/value/write` |
| grok | 1.0.112 | `~/.grok/config.toml` + project (TOML) | none | `[models] default` / `-m` / `GROK_DEFAULT_MODEL` | yes (`/model`; ACP) | `grok models` (text) | no | no setter |
| jcode | 1.12.0 | `~/.jcode/config.toml` (TOML) | none (template in source) | `[provider] default_model` / `-m` / `JCODE_MODEL` | yes (`/model`; ACP) | **`jcode model list --json`** | falls back to cache, errors without credentials | no setter |
| copilot | 1.0.112 (pinned) | `~/.copilot/settings.json` + repo (JSONC) | none | `model` / `--model` / `COPILOT_MODEL` | yes (`/model`; SDK `set_model`) | SDK `list_models()` (JSON-RPC `models.list`) | no | **`copilot config KEY VALUE`** |

### What omnigent 0.27.0 already exposes

Notes on the columns:
- **Picker**: whether `runner/model_option_routes.py:368` (`/v1/sessions/{id}/model-options`) returns rows for the harness. Every other harness gets `[]`.
- **Model override**: whether `models/model_override.py:303` `harness_supports_model_override()` accepts a per-session model. Native harnesses get it as `--model` (or a family equivalent) at terminal launch. SDK and headless harnesses get it as `HARNESS_<H>_MODEL` (`harness_plugins.model_env_keys()`).
- **Startup config**: every harness gets the same thing, namely `harness.<id>.command` / `args` in omnigent's user `config.yaml`, plus `OMNIGENT_<NAME>_PATH` (`harness_startup_config.py`). That is the read-only "Startup configuration" panel.
- **Credential form**: the web UI can write a credential only for claude, codex and pi (`onboarding/harness_install.py`, `ui_credential_configurable_harnesses()`). Every other harness is "own auth": the UI shows a host command or nothing.
- **User config reaching the harness**: whether omnigent runs the harness against the user's own config, or against a per-session config it builds itself. "User config" means a grep of every env assignment in `harnesses/`, `inner/`, `runner/` and `runtime/` found no per-session config home for that harness.

| Family | Harness ids (capabilities, from `harness_plugins._BUILTIN_CAPABILITIES`) | Picker | Model override | Credential form | User config reaching the harness |
|---|---|---|---|---|---|
| claude | claude-native (tui), claude-sdk | yes (`claude_launch_catalog` probe) | yes | yes | user settings (the model probe uses a scratch `CLAUDE_CONFIG_DIR`, `inner/claude_model_access.py:510`) |
| codex | codex-native (tui), codex (cli) | yes (app-server `model/list`, throwaway `CODEX_HOME`) | yes | yes | native: user config plus `-c` overrides; headless SDK: private `CODEX_HOME` (`inner/codex_executor.py:2533`) |
| pi | pi-native (tui), pi (cli) | no | yes (RPC `set_model` warm switch in pi-native) | yes | user agent dir; headless points `PI_CODING_AGENT_DIR` at a generated `models.json` for Databricks-gateway models (`inner/pi_executor.py:17-20`) |
| opencode | opencode-native (server) | yes (opencode server) | yes (`POST /api/session/{id}/model`) | no (host `opencode auth login`) | per-session `XDG_CONFIG_HOME`; omnigent layer via `OPENCODE_CONFIG_CONTENT`; user config files read separately (`opencode_native/bridge.py:627`) |
| qwen | qwen-native (tui), qwen (acp) | no | yes | no (`omni setup` signpost) | user settings; native bridge rewrites `model` (`qwen_native/bridge.py:650`) |
| goose | goose-native (tui), goose (acp) | no | yes (`GOOSE_MODEL` env, `goose_native/bridge.py:731`) | no | user config.yaml |
| kimi | kimi-native (tui), kimi (cli/acp) | no | yes | no | **private `KIMI_CODE_HOME`** that keeps only `providers, models, default_model, default_provider, thinking, model_catalog` (`inner/kimi_acp_executor.py:161`) |
| hermes | hermes-native (tui), hermes (cli) | no | yes (`-m`) | no | **per-session `HERMES_HOME`** that keeps only `_config_version, model, providers, custom_providers, fallback_providers, credential_pool_strategies` (`harnesses/hermes_native/bridge.py:276`) |
| cursor | cursor-native (tui), cursor (SDK) | yes (`cursor-agent models` text parse) | yes | no | user config |
| kiro | kiro-native (tui) | yes (`--list-models --format json`) | yes | no | user config |
| antigravity | antigravity-native (tui), antigravity (in-process `google-antigravity` SDK) | no | yes | no | user config |
| devin | devin-native (tui) | yes (`models list --format json`) | yes | no | user config (`--config` per session) |
| genie | genie (cli, app-server) | no | **no** (genie executor drops per-turn picks) | no | user config |
| grok | grok (acp row) | no | **no** (ACP row is `OWN_AUTH`; `/model` rejected up front, `acp_cli_harnesses.py`) | no (host `grok login`) | user config |
| jcode | jcode (acp row) | no | **no** | no | user config |
| copilot | copilot (in-process SDK) | no (SDK `list_models()` unused) | yes (`HARNESS_COPILOT_MODEL`) | no | user settings (not verified) |

omnigent's generic ACP executor can already switch the model while a session is running. It uses `session/set_config_option`, or `session/set_model` when the agent offers only that (`inner/acp_executor.py:162-173,2493`). The ACP harnesses in omnigent (goose, qwen, kimi, grok, jcode) therefore share one code path for switching mid-session.

## Facts later decisions depend on

1. **Most harnesses can list models without prompting, but almost none can do it without auth or network.**
   - **Machine-readable and non-interactive:**
     - CLI commands: `codex debug models`, `kiro-cli chat --list-models --format json`, `devin models list --format json`, `jcode model list --json`, `kimi provider list --json`.
     - Programmatic interfaces: pi RPC `get_available_models`, copilot SDK `list_models()`, codex/genie app-server `model/list`, ACP `session/new` for qwen, kimi, hermes, grok, jcode and goose.
   - **Plain text only:** `pi --list-models`, `cursor-agent models`, `agy models`, `grok models`, `opencode models`.
   - **No list command at all:** hermes (ACP, dashboard REST and on-disk caches only), qwen (the list comes from its own settings) and claude (Agent SDK only).
   - **Offline:** only `codex debug models --bundled` and `kimi provider list --json` are certain to work without network. Hermes has a built-in static catalog plus JSON caches under `$HERMES_HOME`.
2. **Every harness can switch model during a session through its own UI.** Cursor and genie are documented less well (likely, but unverified).
   - **Programmatically**, a switch is possible over:
     - ACP: qwen, goose, kimi, hermes, kiro, antigravity, devin, grok, jcode, cursor, opencode, copilot. Devin, goose and opencode accept only `session/set_config_option`, not `session/set_model`.
     - JSON-RPC or SDK: codex and genie (`thread/settings/update`), pi (RPC `set_model`), copilot (`session.model.switchTo`), claude (stream-json `set_model`), opencode (HTTP).
3. **Only four harnesses have a supported way to set config from outside:** `hermes config set`, `kiro-cli settings`, `copilot config`, and the codex/genie app-server `config/value/write`. Goose's ACP `config/upsert` also works but is marked unstable. Everything else means editing the file: JSON for claude, pi, opencode, qwen, cursor, kiro, antigravity, devin and copilot; TOML for codex, genie, grok, jcode and kimi; YAML for goose and hermes. Published schemas exist only for claude, codex, pi, opencode, qwen and antigravity.
4. **For hermes and kimi, omnigent ignores most of the user's own harness config.** Both run against a per-session home that keeps only about six model and provider keys. Opencode runs on a per-session XDG layout, and the headless codex/pi paths use private homes. To make "every setting" reach these harnesses, a setting has to be injected at the point where omnigent builds that per-session config (`_USER_CONFIG_KEYS` in hermes, `_CONFIG_KEYS_KEPT` in kimi). Writing `~/.hermes/config.yaml` alone is not enough.
5. **Some of omnigent's assumptions are stale or limited at these versions:**
   - goose's config.yaml now uses `active_provider` + `providers.<id>.model`; the flat `GOOSE_MODEL` is legacy, but still works as an env override.
   - hermes stores the model as `model.default`, not `model`.
   - cursor's docs URLs now redirect to Grok Build docs, so the cursor-agent bundle is the only reliable reference.
   - grok, jcode and genie take no model override from omnigent at all.
   - Secrets sit beside settings in claude `env`, grok `[model.*] api_key`, kimi `providers.*.api_key`, qwen `security.auth.apiKey` and hermes `model.api_key`. Hermes, goose, codex and pi keep them in separate files or the keyring.

## Per-harness notes
### claude: Claude Code 2.1.358

Sources:
- https://code.claude.com/docs/en/settings, settings-reference, model-config and agent-sdk/typescript (live docs, which cite versions up to v2.1.354)
- Schema: https://json.schemastore.org/claude-code-settings.json (unversioned, and it lags the CLI)
- `claude --help`, and a grep of the packaged `.claude-wrapped`

**Config**
- The settings files are strict JSON. Precedence, highest first:
  1. managed settings
  2. `--settings <file|json>`
  3. `.claude/settings.local.json`
  4. `.claude/settings.json`
  5. `~/.claude/settings.json`
- `~/.claude.json` is a separate file. The CLI writes it with account details, MCP servers, per-project trust and the keys set by `/config`.
- `CLAUDE_CONFIG_DIR` relocates the config directory.
- The Nix wrapper sets `DISABLE_AUTOUPDATER=1`.

**Settings**: the schema has 142 top-level keys.
- **Model**: `model`, `availableModels`, `modelOverrides`, `effortLevel`, `fastMode`, `fallbackModel`, `advisorModel`, `alwaysThinkingEnabled`, … The docs also list `modelSettings`, `deniedModels` and `maxEffortLevel`, which the schema does not have yet.
- **Permissions**: `permissions`, `sandbox`, `autoMode`, …
- **Extensions**: `hooks`, `enabledPlugins`, `extraKnownMarketplaces`, and the MCP allow and deny keys.
- **UI**: `theme`, `tui`, `outputStyle`, `statusLine`, `language`, …
- **Housekeeping**: `cleanupPeriodDays`, `autoCompactEnabled`, `autoMemoryEnabled`, `worktree`, `attribution`, …
- **Secret-bearing**:
  - `env`, which can hold `ANTHROPIC_API_KEY`
  - `apiKeyHelper`, `awsCredentialExport`, `awsAuthRefresh`, `gcpAuthRefresh` and `otelHeadersHelper`, which are commands that print credentials

**Model choice**
- Precedence, highest first: `/model`, `--model`, `ANTHROPIC_MODEL`, settings `model`, `ANTHROPIC_DEFAULT_MODEL`.
- Aliases: `default`, `best`, `opus`, `sonnet`, `haiku`, `opus[1m]`, `opusplan`, … The `ANTHROPIC_DEFAULT_{OPUS,SONNET,HAIKU,FABLE}_MODEL` variables remap them.
- **Mid-session: yes.** `/model` switches immediately and saves to user settings. Pressing `s` in the picker applies the model to this session only.
- Effort is set by `--effort low…max`, `/effort`, `effortLevel` or `CLAUDE_CODE_EFFORT_LEVEL`.

**Listing models**
- There is no `models` subcommand.
- Programmatic route: the Agent SDK's `supportedModels()` and `initializationResult().models` (`ModelInfo[]`). These work over stream-json, and whether they need auth is unknown.
- omnigent runs its own probe (`claude_launch_catalog`, cached in a shared catalog store).

**Machine interface**
- `--input-format/--output-format stream-json` carries a control protocol with `set_model`, `set_permission_mode`, `apply_flag_settings` (accepts any settings key) and `get_settings`. All four strings are in the binary.
- No ACP.
- `/config key=value` works only inside the TUI.

### codex: Codex CLI 0.180.0 (tag `rust-v0.180.0`)

Sources:
- At the tag: `docs/config.md`, `codex-rs/core/config.schema.json`, `codex-rs/app-server-protocol/src/protocol/v2/{model,thread}.rs`, `codex-rs/tui/src/slash_command.rs`
- https://learn.chatgpt.com/docs/config-file/config-basic, which is unversioned and newer than 0.180.0
- `codex --help`, `codex exec --help` and `codex debug models --help`

**Config**
- TOML. Precedence, highest first:
  1. flags and `-c key=value`
  2. project `.codex/config.toml` (trusted projects only)
  3. `-p` profile `$CODEX_HOME/<name>.config.toml`
  4. `~/.codex/config.toml`
  5. cloud-managed config
  6. `/etc/codex/config.toml`
  7. defaults
- `requirements.toml` holds admin constraints.
- `CODEX_HOME` relocates the directory. Codex warns when `CODEX_HOME` is under the system temp dir.
- **Schema**: `codex-rs/core/config.schema.json` (106 top-level properties). `--strict-config` rejects unknown keys.

**Settings**
- **Model**: `model`, `model_provider`, `model_providers`, `model_reasoning_effort`, `plan_mode_reasoning_effort`, `model_reasoning_summary`, `model_verbosity`, `model_context_window`, `model_auto_compact_token_limit`, `model_catalog_json`, `review_model`, `service_tier`, `oss_provider`, `openai_base_url`.
- **Behaviour**: `approval_policy`, `approvals_reviewer`, `sandbox_mode`, `sandbox_workspace_write`, `permissions`, `shell_environment_policy`, `web_search`, `tools`, `features`, `instructions`, `developer_instructions`.
- **Profiles and projects**: `profile(s)`, `projects`, `project_doc_*`.
- **Integrations**: `mcp_servers`, `plugins`, `skills`, `hooks`, `notify`, `otel`, `history`, `memories`, `agents`, `tui`, `experimental_*`.
- **Secret-bearing**:
  - `model_providers.*`: `experimental_bearer_token`, `http_headers`, `auth`, `credential_file`
  - `mcp_servers.*` env and headers
  - Auth itself lives in `CODEX_HOME`.

**Model choice**
- Set by the `model` key, `-m/--model`, `-c model_reasoning_effort=…`, or `--effort` (on `exec`).
- **Mid-session: yes.** `/model` chooses both the model and the reasoning effort.

**Listing models**
- **`codex debug models [--bundled]`** prints the raw model catalog as JSON. With `--bundled` it skips the refresh and dumps the catalog built into the binary, so it works offline.
- The binary contains `models_cache.json`; where that cache lives is unverified.
- App-server `model/list` returns `Model{id, displayName, supportedReasoningEfforts, defaultReasoningEffort, serviceTiers, isDefault, hidden}` and checks provider auth.
- omnigent already uses `model/list`, through a throwaway `CODEX_HOME` (`harnesses/codex_native/app_server.py:1825-1840`).

**Machine interface**
- `codex app-server` speaks JSON-RPC over stdio, unix or ws (experimental).
- `thread/settings/update` changes `model`, `effort`, `summary`, `service_tier`, `approval_policy`, `sandbox_policy`, … for future turns.
- **`config/read`, `config/value/write`** (keyPath, value, mergeStrategy, expectedVersion) and `config/batchWrite`.
- No ACP.

### pi: pi-coding-agent 1.12.0 (github.com/earendil-works/pi, tag v1.12.0)

Sources: the docs shipped inside the package (`lib/node_modules/pi-monorepo/docs/{configuration,settings,models,rpc-commands,slash-commands}.md`), `schemas/*.json` and `pi --help`.

**Config**
- JSON files in the agent dir `~/.pi/agent`, which `PI_CODING_AGENT_DIR` or `--agent-dir` relocates:
  - `settings.json`
  - `models.json` (custom endpoints)
  - `mcp.json`
  - `auth.json`
- Project `.pi/` files load only after the project is trusted. Project settings override user settings.
- **Schema**: https://pi.dev/schemas/settings.schema.json, also shipped in the package.
- The Nix wrapper sets `PI_SKIP_VERSION_CHECK=1`.

**Settings**: 62 top-level keys.
- **Model**: `defaultProvider`, `defaultModel`, `defaultThinkingLevel` (off…max), `modelThinkingLevels`, `thinkingBudgets`, `enabledModels`, `transport`.
- **Interaction**: `steeringMode`, `followUpMode`, `defaultProjectTrust`.
- **Tools and resources**: `defaultTools`, `packages`, `extensions`, `skills`, `prompts`, `themes`.
- **Behaviour**: `compaction`, `retry`, `shellPath`, `sessionDir`, `httpProxy`.
- **UI**: `theme`, `tuiMode`, `markdown`, `images`, `hideThinkingBlock`, …
- **Secret-bearing**: `auth.json`, and the `models.json` apiKey and headers fields, which accept `$ENV` or `!command`.

**Model choice**
- Set by `--provider`, `--model <provider/id[:thinking]>`, `--thinking`, or the settings `defaultProvider`, `defaultModel` and `defaultThinkingLevel`.
- No env var selects the model.
- **Mid-session: yes.** Switch with `/model`, cycle with Ctrl+P, and use `/thinking` and `/scoped-models`.

**Listing models**
- **`pi --list-models [search]`** prints a plain-text table of the models whose provider has usable auth.
- The catalog is built into the package, overlaid from pi.dev and cached. `PI_OFFLINE=1` disables the startup fetches. The cache path is unknown.

**Machine interface**
- `--mode rpc` (JSONL) accepts `set_model`, `get_available_models` (full Model objects), `set_thinking_level`, `get_state`, …
- A TypeScript SDK exists.
- No ACP, and no settings setter.
- omnigent's pi-native bridge uses the RPC `set_model` so a model change takes effect without a relaunch (`harnesses/pi_native/bridge.py:325`).

### opencode: opencode 2.6.7 (v2 config shape)

Sources: https://opencode.ai/docs/config, /docs/models, /docs/acp; the packaged `share/config.json` and `share/cli.json` schemas; `opencode --help` and `opencode models --help`.

**Config**
- `opencode.json` or `opencode.jsonc`. Order, lowest first:
  1. global `~/.config/opencode/`
  2. project files, from the filesystem root down
  3. `/etc/opencode`
  4. managed
- The env vars `OPENCODE_CONFIG`, `OPENCODE_CONFIG_CONTENT` (inline JSON) and `OPENCODE_CONFIG_DIR` add or relocate config. `{env:VAR}` and `{file:path}` substitution is supported.
- **Schema**: https://opencode.ai/config.json, also shipped as `share/config.json`.
- The TUI has its own `tui.json`/`cli.json`, with schema `share/cli.json`.

**Settings**
- **Model**: `model` (`provider/model` or `{providerID, model, variant}`), `small_model`, `providers` (env, headers, models, variants), `enabled_providers`, `disabled_providers`.
- **Agents and permissions**: `default_agent`, `agents`, `permissions`, `policies`, `tools`.
- **Integrations**: `shell`, `mcp`, `lsp`, `formatter`, `skills`, `commands`, `instructions`, `plugins`.
- **Session behaviour**: `compaction`, `snapshots`, `watcher`, `worktree`.
- **Server and admin**: `server`, `share`, `autoupdate`, `experimental`.
- v1 keys (`provider`, `agent`, `permission`, `mode`) remain as legacy.
- **Secret-bearing**: `providers.*.env` and `headers`, `identities`, `mcp.*` headers and oauth. Credentials go through `opencode auth`.

**Model choice**
- Set by the `model` key, per-agent and per-command models, and `--model provider/model#variant` per the docs (not checked against the 2.6.7 help).
- **Mid-session: yes.** `/models` changes the model for the session only.
- Effort is a model variant.

**Listing models**
- **`opencode models`** lists the available models. It goes through the background service (`--standalone` runs a private one).
- The catalog comes from models.dev with a cache. `OPENCODE_MODELS_PATH` points at a local catalog file, and `OPENCODE_DISABLE_MODELS_FETCH` turns the fetch off.
- The output format is unknown (not run).
- omnigent lists models through its per-session `opencode serve`.

**Machine interface**
- `opencode acp` has `session/set_config_option` with `model`, `effort` and `mode`, and sends `config_option_update`. **It has no `session/set_model`.**
- `opencode serve` exposes an HTTP API. omnigent uses `POST /api/session/{id}/model` (`harnesses/opencode_native/client.py:571`).
- `opencode reload` reloads the config.
- omnigent runs opencode with a per-session `XDG_CONFIG_HOME`, and pins its own layer through `OPENCODE_CONFIG_CONTENT` (`harnesses/opencode_native/app_server.py:427-435`).
### qwen: Qwen Code 0.30.6

Sources: the docs at tag v0.30.6 (https://github.com/QwenLM/qwen-code/blob/v0.30.6/docs/users/configuration/settings.md and model-providers.md), `qwen --help`, and the bundled `share/qwen-code/chunks/acpAgent-*.js`.

- **Config:**
  - Qwen reads JSON `settings.json` in this order, lowest to highest: system-defaults (`/etc/qwen-code/system-defaults.json`), user (`~/.qwen/settings.json`), project (`.qwen/settings.json`), system (`/etc/qwen-code/settings.json`). Environment variables override those, and CLI flags override everything.
  - `QWEN_HOME` relocates `~/.qwen`.
  - **Schema:** draft-07 JSON Schema at https://github.com/QwenLM/qwen-code/blob/v0.30.6/packages/vscode-ide-companion/schemas/settings.schema.json, generated from `packages/cli/src/config/settingsSchema.ts`.
  - Some keys are read only from operator scopes, not from the workspace file: `review.*`, `model.catalogRefresh`, `ui.brand`.
- **Settings:**
  - **Model:**
    - `model{name, reasoningEffort, baseUrl, catalogRefresh, generationConfig, maxSessionTurns, sessionTokenLimit, chatCompression, …}`
    - `modelProviders{<authType|id>: ModelConfig[]}` and `providerProtocol`
    - Extra model roles: `fastModel`, `advisorModel`, `visionModel`, `compactionModel`, `imageModel`, `voiceModel`, `modelFallbacks`, `batch{}`
  - **Behaviour:**
    - `general`, `output`, `context`, `memory`
    - `tools{approvalMode, sandbox, …}`, `permissions{allow, ask, deny, autoMode}`, `policy`
    - `skills`, `slashCommands`, `mcp`, `mcpServers`, `hooks`, `agents`, `goals`, `worktree`
  - **Security and environment:** `security{folderTrust, auth{selectedType, enforcedType, apiKey, baseUrl}}`, `advanced`, `experimental`, `env{}`, `proxy`.
  - **Interface and integrations:** `ui`, `ide`, `privacy`, `telemetry`, `serve{newSessionModel, …}`, `channels`, `review`, …
  - **Secrets:**
    - `security.auth.apiKey`, `env{}`, `mcpServers.*.env/headers`, and the `--openai-api-key` flag carry secrets.
    - `modelProviders[].envKey` only names an environment variable ("Credentials are never persisted in settings").
- **Model choice:**
  - Settings: `model.name`, plus `modelProviders`.
  - Flags: `-m/--model`, `--auth-type`, `--fallback-model`, `--openai-base-url`.
  - Environment: `OPENAI_MODEL` (per provider).
  - **Mid-session: yes.** The `/model` picker (with `--fast` and `--image` variants) saves `model.name`.
  - Reasoning effort: `model.reasoningEffort` takes `low|medium|high|xhigh|max`; `/effort` changes it in a session.
- **Listing models:**
  - There is no CLI list command.
  - The picker shows the `modelProviders` entries plus the built-in models for the auth type. For providers, the docs say "No GET /models … list the models you want explicitly".
  - A models.dev catalog is cached for 24 hours.
  - Over ACP, `session/new` returns `availableModels` and `configOptions`.
- **Machine interface:**
  - `qwen --acp` supports `unstable_setSessionModel` (a `_meta` flag persists the choice), `setSessionConfigOption` with ids `model`, `mode`, `reasoning_effort` (thought_level) and `workflow_mode`, and `setSessionMode`.
  - `qwen serve` runs an HTTP daemon.
  - `--output-format stream-json` gives machine-readable output.
  - There is no `config set` command.

### goose: goose-cli 1.60.2

Sources: tag v1.60.2 (github.com/block/goose): `documentation/docs/guides/config-files.md`, `environment-variables.md`, `crates/goose/src/config/paths.rs`, `crates/goose/src/acp/server/dispatch.rs`, `crates/goose-sdk-types/src/custom_requests.rs`, `crates/goose-cli/src/session/input.rs`; and `goose --help`.

- **Config:**
  - Files: `config.yaml` (YAML), `permission.yaml`, `secrets.yaml` (plain text, used only when there is no keyring or `GOOSE_DISABLE_KEYRING` is set), `permissions/tool_permissions.json`, `prompts/`.
  - Location: `~/.config/goose` (XDG). `GOOSE_PATH_ROOT` relocates it.
  - Environment variables override `config.yaml`, which overrides the defaults.
  - No schema. The project-level inputs are `.goosehints` and recipes.
- **Settings:**
  - **Structured:** `active_provider`, `providers.<id>{enabled, model, configured}`, `extensions.<name>{type, enabled, bundled, timeout, …}`, `otel_exporter_*`.
  - **Env-style keys** in the same file:
    - Model limits: `GOOSE_TEMPERATURE`, `GOOSE_MAX_TOKENS`, `GOOSE_CONTEXT_LIMIT`
    - Agent behaviour: `GOOSE_MODE` (auto|approve|smart_approve), `GOOSE_MAX_TURNS`, `GOOSE_SUBAGENT_MODEL/_PROVIDER`
    - Tools and compaction: `GOOSE_TOOLSHIM*`, `GOOSE_AUTO_COMPACT_*`
    - Display and security: `GOOSE_CLI_*`, `SECURITY_PROMPT_*`, `GOOSE_ALLOWLIST`, `GOOSE_TELEMETRY_ENABLED`, …
  - **Thinking:** `GOOSE_THINKING_EFFORT` (off|low|medium|high|max; found in the source, not in the env docs), `CLAUDE_THINKING_*`, `GEMINI3_THINKING_LEVEL`.
  - **Secrets:** API keys are never stored in `config.yaml`. They go to the keyring or `secrets.yaml`, or come from environment variables. `GOOSE_SERVER__SECRET_KEY` secures the server.
- **Model choice:**
  - Settings: `active_provider` and `providers.<id>.model`. **The flat `GOOSE_PROVIDER`/`GOOSE_MODEL` keys in `config.yaml` are legacy:** goose still reads and migrates them. As environment variables they still override the file, and that is how omnigent's goose-native sets them (`harnesses/goose_native/bridge.py:731`).
  - Flags: `goose session|run --provider P --model M`.
  - **Mid-session: yes**, with `/model [name] [--provider P]`.
- **Listing models:**
  - The CLI has no list command (`goose local-models list` shows local GGUF/MLX models only).
  - ACP unstable methods do list them:
    - `_goose/unstable/providers/list` returns an inventory with models.
    - `_goose/unstable/providers/supported-models/list {providerId}` asks the provider's live API, so it needs auth.
    - `.../inventory/refresh` refreshes the inventory.
- **Machine interface:**
  - `goose acp` (stdio) and `goose serve` (HTTP/WebSocket on port 3284).
  - `session/set_config_option` ids: `provider`, `mode`, `model`, `thinking_effort`. **There is no `session/set_model`.**
  - `_goose/unstable/config/read|upsert|remove|read-all` and `providers/config/*` give a full config read/write over RPC.

### kimi: Kimi Code CLI 2.11.1

Sources: `pkgs/kimi-code.nix` (npm `@moonshot-ai/kimi-code`); docs at tag `@moonshot-ai/kimi-code@2.11.1` (github.com/MoonshotAI/kimi-code, `docs/en/configuration/config-files.md`, `env-vars.md`, `reference/slash-commands.md`, `reference/kimi-acp.md`); `kimi --help`; the bundle `lib/kimi-code/dist/main.mjs`.

- **Config:**
  - Files: `~/.kimi-code/config.toml` (TOML) and `~/.kimi-code/tui.toml`.
  - `KIMI_CODE_HOME` relocates the directory.
  - Project files: `.kimi-code/local.toml` (legacy, read-only) and `.kimi-code/mcp.json` (used once the workspace is trusted). An organisation `policy.toml` also exists.
  - No published schema: it is zod in the code, and `kimi doctor config` validates the file.
  - An invalid section is ignored as a whole.
- **Settings:**
  - **Top level:** `default_model`, `default_permission_mode` (manual|yolo|auto), `default_plan_mode`, `extra_skill_dirs`, `telemetry`, `update_channel`, …
  - **Providers and models:**
    - `providers.<n>{type, api_key, api_key_env, base_url, oauth, env{}, custom_headers, …}`
    - `provider_registries.<id>`
    - `models.<alias>{provider, model, max_context_size, capabilities, support_efforts, default_effort, …}`
    - `secondary_model`, `model_overrides`
  - **Thinking and agent loop:** `thinking{enabled, effort, keep}`, `loop_control`, `auto_review`.
  - **Agents, tools and integrations:** `task`, `subagent`, `swarm`, `mcp`, `skills`, `tools`, `permission`, `hooks[]`, …
  - **Secrets:** `providers.*.api_key`, `providers.*.env`, `provider_registries.*.api_key`, the `credentials/` directory (OAuth), and `KIMI_MODEL_API_KEY`. Shell environment variables are not used as a fallback, apart from `api_key_env` and `KIMI_MODEL_*`.
- **Model choice:**
  - Settings: `default_model`, which must be an alias defined in `models`.
  - Flag: `-m/--model <alias>`.
  - Environment: `KIMI_MODEL_NAME`, `KIMI_MODEL_PROVIDER_TYPE`, `KIMI_MODEL_BASE_URL`, `KIMI_MODEL_THINKING_EFFORT`, … build a temporary provider.
  - **Mid-session: yes**, with `/model`.
  - Thinking: `[thinking] effort`, plus each model's `support_efforts`. No `/effort` command was found.
- **Listing models:**
  - **`kimi provider list --json` prints the configured providers and models from local config**, without network.
  - `kimi provider catalog` and `/provider refresh` fetch remote lists.
  - Over ACP, `configOptions` includes a `model` select.
- **Machine interface:**
  - `kimi acp` supports `session/set_config_option` (`model`, `thinking` (thought_level), `mode`), `session/set_mode`, `session/set_model` as an extension, and `config_option_update` notifications.
  - `kimi provider add|remove|list|catalog`.
  - `kimi web`.
  - There is no generic `config set` command.
- **omnigent:** the governed process gets a private `KIMI_CODE_HOME` whose `config.toml` keeps only `providers`, `models`, `default_model`, `default_provider`, `thinking` and `model_catalog` from the user's file (`inner/kimi_acp_executor.py:161-168,243-262`). It forces `default_permission_mode="manual"` and adds an ask-everything permission rule.

### hermes: Hermes Agent 1.1.2 (commit d8778557)

Sources: the Python source the wrapper runs, `/nix/store/8pn46i1yxg2mndnldhz6kmvclz9maa8k-hermes-agent-unwrapped-1.1.2/lib/python3.14/site-packages` (SRC); the docs at that commit (DOCS = https://github.com/NousResearch/hermes-agent/blob/d8778557d325ba4ad5c7da02ec9717c7e7b72e66/apps/docs/content/en); `hermes --help` and `hermes chat --help`. There is no v1.1.2 tag, and the packaged dist-info still says 1.0.6 (stale; `install-stamp.json` gives the commit).

- **Config:**
  - Files: `~/.hermes/config.yaml` (YAML, no secrets), `~/.hermes/.env` (secrets), `~/.hermes/auth.json` (OAuth).
  - Precedence, highest first: CLI flags, `config.yaml`, `.env`, defaults (DOCS/user-guide/configuration.mdx).
  - `HERMES_HOME` relocates the directory. Profiles live under `<root>/profiles/<name>`.
  - No published schema. The schema is in code: `SRC/hermes_cli/config_defaults.py` (`DEFAULT_CONFIG`, `_config_version: 61`) and `SRC/hermes_cli/config_schema.py`.
  - No project-level config file. A project contributes AGENTS.md, SOUL.md and .cursorrules; `--ignore-rules` skips them.
- **Settings** (top-level keys of `DEFAULT_CONFIG`; full reference DOCS/user-guide/configuration.mdx, 3,666 lines, and configuring-models.md):
  - **Models:**
    - `model{provider, default, base_url, api_mode, api_key, context_length, aliases, switch_context_confirm_tokens, persist_switch_by_default}` (a plain string `""` on a fresh install)
    - `providers{}`, `fallback_providers[]`, `fallback{}`, `credential_pool_strategies{}`, `model_overrides{}`, `model_aliases{}`
    - `model_catalog{enabled, url, ttl_minutes, providers}`, `models_dev{}`
    - Per-provider sections: `openrouter{}`, `bedrock{}`, `vertex{}`, `nous{}`, `local_runtime{}`, `prompt_caching{}`
    - `auxiliary{vision, compression, approval, review, mcp, title_generation, …}`, each with its own provider, model, base_url, api_key and reasoning_effort
    - `delegation{model, provider, …}`, `moa{}`
  - **Agent:**
    - `agent{max_turns, reasoning_effort, reasoning_overrides, service_tier, text_verbosity, disabled_toolsets, …}` (about 50 keys)
    - `toolsets[]`, `compression{}`, `context{}`, `memory{}`, `skills{}`, `checkpoints{}`, `tools{}`, `lsp{}`, `mcp{}`, …
  - **Execution and safety:** `terminal{backend, cwd, timeout, env_passthrough, …}`, `approvals{mode, timeout}`, `command_allowlist[]`, `security{}`, `browser{}`, `web{}`, `proxy{}`, `worktrees{}`, `hooks{}`, `hooks_auto_accept`, `plugins{}`.
  - **UI and other:**
    - Display and sessions: `display{}`, `streaming{}`, `sessions{}`, `logging{}`, `privacy{}`, `telemetry{}`, `updates{}`
    - Voice: `tts{}`, `stt{}`, `voice{}`
    - Apps and services: `dashboard{}`, `webapp{}`, `gateway{}`, `cron{}`, `kanban{}`
    - Messaging platforms: `slack`, `discord`, `telegram`, …
    - Secret stores: `vault{}`, `secrets{}`
  - **Secrets:** `.env`, `auth.json`, `model.api_key`, `providers.*.api_key`, `auxiliary.*.api_key`, `delegation.api_key`, `vault` and `secrets`. Hermes writes the values to `.env` and puts only `${VAR}` references in `config.yaml`.
- **Model choice:**
  - Settings: **`model.provider` + `model.default`**.
  - Flags: `-m/--model`, `--provider`, `--reasoning LEVEL`; `hermes chat` also takes `--base-url` and `--api-key`.
  - Environment: `HERMES_INFERENCE_MODEL`.
  - `hermes model` is an interactive setter.
  - **Mid-session: yes.**
    - `/model X --provider P` switches for the session; `--global` also saves it; `--once` applies to one turn.
    - A large context asks for confirmation first (`model.switch_context_confirm_tokens`, default 100000).
    - Switching resets the prompt cache.
  - Reasoning: `agent.reasoning_effort` and `/reasoning`. Levels are none/minimal/low/medium/high/xhigh/max/ultra (SRC/hermes_constants.py).
- **Listing models:**
  - **There is no non-interactive CLI list.** The docs say to use the dashboard or REST: `GET /api/model/options` with `X-Hermes-Session-Token`, served by a running dashboard.
  - Over ACP, `session/new` returns `models`, with ids `provider:model`, up to 200 per provider.
  - **JSON caches under `$HERMES_HOME`:** `cache/model_catalog.json`, `provider_models_cache.json`, `models_dev_cache.json`, plus others.
  - An offline static catalog ships in `SRC/hermes_cli/models_catalog_static.py`.
  - Live lists come from each provider's `/v1/models` (with credentials). `hermes model --refresh` re-fetches.
- **Machine interface:**
  - **`hermes config get [--json] KEY | set KEY VAL | unset | show | path | check | migrate`.** It routes UPPER_SNAKE keys to `.env` and dotted keys to `config.yaml`.
  - `hermes acp` supports:
    - `session/set_model`
    - `session/set_config_option` with ids `edit_approval_policy`, `model`, `reasoning_effort`, `service_tier`
    - `session/set_mode` (default|accept_edits|dont_ask)
    - An ACP model pick does not change the global default.
  - The TUI gateway JSON-RPC offers `model.options`, `config.get` and `config.set`.
- **omnigent:**
  - Both hermes harnesses run with a per-session `HERMES_HOME`. Its `config.yaml` keeps **only** `_config_version`, `model`, `providers`, `custom_providers`, `fallback_providers` and `credential_pool_strategies` from `~/.hermes/config.yaml` (`harnesses/hermes_native/bridge.py:276-285`), and adds the policy hook and omnigent MCP server.
  - **Any other user setting (agent.*, terminal.*, approvals.*, …) does not reach omnigent-driven hermes today.**
  - The headless harness passes `-m <model>` per turn (`inner/hermes_executor.py:205`).
### cursor: cursor-cli 0-unstable-2026-12-15 (`cursor-agent`, build `2026.12.15-99da7c2`)

Sources: the packaged bundle (`share/cursor-agent/*.js`) and `cursor-agent --help`. **Caveat:** cursor.com's CLI docs pages (`/docs/cli/reference/configuration`, `/docs/cli/acp`) now 308-redirect to docs.grok.com (Grok Build), and the binary also accepts `GROK_BUILD_API_KEY`. The bundle is therefore the only version-exact source.

- **Config:**
  - `cli-config.json` (JSON) in `$CURSOR_CONFIG_DIR`, else `$XDG_CONFIG_HOME/cursor`, else `~/.cursor`.
  - The project file `.cursor/cli.json` holds only `permissions{allow,deny}` (inferred from the code).
  - No published schema; the zod schema is in the bundle.
- **Settings** (top level):
  - **UI:** `editor{vimMode,defaultBehavior}`, `display{…}`, `notifications`, `hints`, `modelSlashCommands`, `steering`, `rewind`, `statusLine{…}`, `channel`.
  - **Model:** `selectedModel{modelId,parameters[]}`, `modelParameters`, `maxMode`, `subagentModels{explore}`.
  - **Safety:** `permissions{allow,deny}`, `approvalMode` (allowlist|unrestricted|auto-review), `autoAcceptWebSearch`, `sandbox{mode,networkAccess,networkAllowlist[],readBoundary}`, `webFetchDomainAllowlist[]`, `attribution{…}`.
  - **Network and auth:** `network{useHttp1ForAgent}`, `bedrock{…}`, `tokenCommand`, `awsAuthRefresh`.
  - **Internal caches:** `authInfo`, `serverConfigCache`, …
  - **Secrets:**
    - `tokenCommand` and `awsAuthRefresh` run commands that produce credentials.
    - The API key comes from `--api-key`, `CURSOR_API_KEY` or `CURSOR_API_KEY_FILE`.
- **Model choice:**
  - Flag `--model <id>`, with parameters in brackets, e.g. `claude-opus-4-8[context=1m,effort=high,fast=false]`.
  - Config `selectedModel` and `modelParameters`.
  - No env var.
  - `/model` exists in the bundle. A mid-session change is likely (`/model`, ACP `session/set_model`) but not documented.
- **Listing:**
  - `cursor-agent models` and `--list-models` print plain text.
  - They call the server's `AvailableModels` RPC, so they need auth and network.
  - Omnigent parses that output (`harnesses/cursor_native/main.py:306`).
- **Machine interface:**
  - Hidden `cursor-agent acp`: `session/set_mode` (agent|plan|ask), `session/set_model` (unstable), `session/set_config_option`, and `configOptions`.
  - `--print --output-format json|stream-json`.
  - No `config set` command.

### kiro: kiro-cli 3.13.0

Sources:
- https://kiro.dev/docs/reference/settings/ (updated 2026-12-17)
- https://kiro.dev/docs/reference/cli-commands/
- https://kiro.dev/docs/cli/chat/model-selection/
- https://kiro.dev/docs/cli/acp/
- `--help` of the unwrapped binary (the store's `bin/kiro-cli` is an FHS wrapper)

Details:
- **Config:**
  - Global `~/.kiro/settings/cli.json` and workspace `.kiro/settings/cli.json` (JSON; workspace wins except for global-only keys).
  - An optional defaults file named by `KIRO_DEFAULT_SETTINGS`.
  - `KIRO_HOME` relocates the directory.
  - No schema.
  - Agent configs are separate JSON files with a `model` field.
- **Settings** (dotted keys):
  - `telemetry.enabled`
  - **`chat.*`:** `defaultModel`, `defaultAgent`, `agentEngine` (v3|v2|v1), `ui`, `historyMode`, `modelDefaults` (per-model effort), `enableThinking`, `enableKnowledge`, `disableAutoCompaction`, appearance, notifications, `keybindings.*`
  - `compaction.*`, `knowledge.*`
  - `api.{timeout,streamIdle*,subagentTimeout}`
  - `mcp.*`, `toolSearch.*`
  - `app.{disableAutoupdates,…}`
  - `auth.portalUrl`
  - `acp.agentEngine`
  - No documented secrets.
  - The full list comes from `kiro-cli settings list --all` (not run).
- **Model choice:**
  - Config `chat.defaultModel` or the agent's `model`.
  - Flags `--model` and `--effort`.
  - No env var.
  - **Mid-session: yes** (`/model`, `/effort`, `/model fallback`).
- **Listing:**
  - `kiro-cli chat --list-models --format json|json-pretty|plain`.
  - It calls the `ListAvailableModels` API, so it needs sign-in and network.
  - Omnigent already uses it (`harnesses/kiro_native/main.py:139`).
- **Machine interface:**
  - **A real settings CLI:** `kiro-cli settings [KEY] [VALUE] [--global|--workspace] [-d] [-f json]`, plus `settings list`.
  - `kiro-cli acp [--model --effort --agent --agent-engine]`:
    - `session/set_model` works on engine v2 only.
    - v3 uses `session/set_config_option`.
    - v3 `session/new` takes `_meta.kiro.modelId`.

### antigravity: antigravity-cli 1.6.2 (`agy`)

Sources:
- https://antigravity.google/docs/cli/settings
- schema https://antigravity.google/schemas/v1/settings.json
- https://antigravity.google/docs/cli/reference
- https://antigravity.google/docs/cli/acp
- `agy --help` and `agy acp --help`

The docs are unversioned but mention 1.6.0+ features.

- **Config:**
  - `~/.gemini/antigravity-cli/settings.json` (JSON, 0600; unknown keys are kept).
  - MCP: `~/.gemini/config/mcp_config.json` or `<ws>/.agents/mcp_config.json`. Hooks: `~/.gemini/config/hooks.json`.
  - No project settings file.
  - `agy --settings '<json>'` applies a per-session override that is never saved.
- **Settings** (from the schema):
  - **Model:** `model`, `modelProvider`, `customModelsConfig`, `orchestrator{planner,executor}`.
  - **Safety:** `agentMode` (accept-edits|auto|plan), `toolPermission` (request-review|proceed-in-sandbox|always-proceed|strict), `artifactReviewPolicy`, `enableTerminalSandbox`, `allowNonWorkspaceAccess`, `permissions{allow,ask,deny}`, `sandboxProxy`, `trustedWorkspaces[]`.
  - **Display:** `colorScheme`, `verbosity`, `showThinking`, `statusLine`, `title`.
  - **Editor:** `editor`, `editorMode`, `notifications`.
  - **Sessions:** `sharedServer`, `historySize`, `queuedMessages`.
  - **Misc:** `gcp{project,location}`, `voice{…}`.
  - **Secrets:** `sandboxProxy.http.username/password`; `GEMINI_API_KEY` comes from the environment.
- **Model choice:**
  - Config `model`.
  - `--model` (session only) and `--effort none…max`.
  - `/model` persists the choice; `/model <m> <prompt>` is a one-shot override.
  - **Mid-session: yes.**
  - No env var.
- **Listing:**
  - `agy models` prints plain text and calls `FetchAvailableModels` (Cloud Code), so it needs Google sign-in.
  - Omnigent uses `agy models` only as an auth probe.
- **Machine interface:** `agy acp` (ACP v1): config options `model` and `thought_level`, `session/set_mode`; the binary also has `session/set_model` and `session/set_config_option`.
- **Omnigent's in-process `antigravity` harness** imports the `google-antigravity` Python SDK (`inner/antigravity_executor.py`), not the CLI.

### devin: devin-cli 3000.18.13

Sources:
- https://docs.devin.ai/cli/reference/configuration/config-file
- https://docs.devin.ai/cli/models
- https://docs.devin.ai/sdk/reference/interfaces/SessionConfigOption.md
- `--help` of `devin`, `devin acp` and `devin models list`

The docs are unversioned.

- **Config:**
  - User `~/.config/devin/config.json` (JSON with comments).
  - Project `.devin/config.json` and `.devin/config.local.json` (`permissions`, `read_config_from`, `hooks` only).
  - MCP `~/.config/devin/mcp_config.json`.
  - An admin `system.json` and org settings always win.
  - No schema. `--config <path>` picks the file.
- **Settings:**
  - `agent{model (default swe-1-6-fast), subagent_model, pinned_models[], show_history_on_continue}`
  - `permission_mode` (normal|accept-edits|smart|dangerous)
  - `permissions{allow,deny,ask}`
  - Display: `theme_mode`, `show_path`, `show_timestamps`, `show_hints`, `unicode_mode`
  - Behaviour: `local_tools_bypass_permissions`, `include_gitignored_files`, `respect_gitignore`, `attribution`, `subagents_enabled`, `auto_update`
  - `notify`, `keymap`
  - `read_config_from{…}`
  - `proxy{mode,url,no_proxy}`
  - `sandbox{allowed_domains,denied_domains,network_mode}`
  - `hooks`
  - **Secrets:** `mcpServers.*.env`, and `proxy.url` if it embeds credentials. Auth is `devin auth`.
- **Model choice:**
  - Config `agent.model`.
  - Flag `--model <uid|family>`.
  - Env `DEVIN_MODEL`.
  - **Mid-session: yes** (`/model opus`; Alt+N cycles pinned models; Alt+T sets reasoning).
- **Listing:**
  - `devin models list --format json|text` needs auth and network.
  - Omnigent uses it (`harnesses/devin_native/main.py:147`).
- **Machine interface:**
  - `devin acp`: `session/set_config_option`, `session/set_mode`, `configOptions`, `thought_level`. **No `session/set_model`** in the binary.
  - No `config set` command.
### genie: Databricks Genie Code CLI 0.6.0

Sources:
- `pkgs/genie.nix`. The binaries come from github.com/databricks/genie-code-cli releases; that repo has no source.
- https://docs.databricks.com/aws/en/genie-code/genie-code-cli
- `genie --help`
- Strings in `libexec/genie/bin/genie`
- omnigent's `inner/genie_executor.py` and `onboarding/genie_app_server.py`

**Genie is a fork of OpenAI Codex.** The binary carries Codex prompts, `CODEX_HOME` and Codex's `ConfigToml` (111 fields). The key meanings below are inferred from Codex.

- **Config:**
  - The file is `$GENIE_HOME/config.toml` (TOML; default home `~/.genie`).
  - `-p/--profile <name>` layers `$GENIE_HOME/<name>.config.toml` on top.
  - The binary names these layers: system, enterprise-managed, user, project `.genie/config.toml`, and `requirements.toml` constraints.
  - `--strict-config` makes unknown keys an error.
  - No schema is published.
- **Settings** (from strings in the binary):
  - **Model:** `model`, `review_model`, `model_provider(s)`, `databricks_profile`, `model_context_window`, `model_auto_compact_token_limit`, `model_reasoning_effort`, `plan_mode_reasoning_effort`, `model_reasoning_summary`, `model_verbosity`, `model_catalog_json`, `service_tier`.
  - **Approval and sandbox:** `approval_policy`, `approvals_reviewer`, `sandbox_mode`, `sandbox_workspace_write`.
  - **Instructions:** `developer_instructions`, `model_instructions_file`.
  - **Extensions:** `mcp_servers`, `hooks`, `plugins`, `skills`, `tools`, `web_search`.
  - **Other:** `features`, `profiles`, `tui`, `history`, `notify`, `projects.<path>.trust_level`.
  - **Secrets:** the Databricks OAuth profile is in `~/.databrickscfg` (OAuth U2M only).
- **Model choice:**
  - Set the model with the config key `model`.
  - **There is no `-m` flag and no `-c` flag.** omnigent says "genie denies `-c` and every `app-server` flag".
  - In a session, use `/model <id> --reasoning=<level> --speed=<tier>`.
  - Changing the model mid-session is likely possible, through `/model` and the app-server's `thread/settings/update`. This is not verified.
  - **omnigent drops per-turn model picks for genie** (`inner/genie_executor.py:16-17,101-102`).
- **Listing models:**
  - No CLI command lists them.
  - The app-server's JSON-RPC `model/list` does, backed by a `models_cache.json` cache.
  - Listing needs a signed-in Databricks workspace.
- **Machine interface:**
  - `genie app-server` speaks the Codex app-server protocol: `config/read`, `config/value/write`, `config/batchWrite`, `model/list`, plus `account/databricks/*`.
  - No ACP.

### grok: Grok Build 1.0.112

Sources:
- The docs embedded in the binary. These match the packaged version exactly.
- https://docs.grok.com/build/settings/reference. This describes newer 2.x builds.
- `grok --help`, `grok models --help`, `grok inspect --help`

Details:
- **Config:**
  - The file is `$GROK_HOME/config.toml` (TOML; default home `~/.grok`).
  - A project's `.grok/config.toml` may hold only `[mcp_servers]`, `[plugins]` and `[permission]`.
  - Other files: `sandbox.toml`, `keybindings.toml`, and an enterprise `requirements.toml`.
  - `grok inspect --json` prints the config it found.
  - No schema is published.
- **Settings:**
  - **Models:**
    - `[models]`: `default`, `default_reasoning_effort`, `web_search`, allow and hide lists.
    - `[model.<id>]` entries for your own keys: `base_url`, `api_backend`, `api_key`, `env_key`, `extra_headers`, …
    - `[endpoints] models_base_url`.
  - **Tools and MCP:** `[mcp_servers.<n>]`, `[tools]`, `[toolset.*]`, `[sandbox]`.
  - **Session and UI:** `[session]`, `[cli]`, `[ui.*]`, `[voice]`.
  - **Permissions and features:** `[permission]`, `[features]`, `[subagents]`, `[memory]`, `[goal]`.
  - **Extensions:** `[skills]`, `[plugins]`, `[compat.*]`, `[auth]`.
  - **Secrets:** `[model.<id>] api_key`, `extra_headers`, MCP `env` and `headers`, and the variables `XAI_API_KEY` and `GROK_AUTH`.
- **Model choice:**
  - Config: `[models] default`.
  - Flags: `-m/--model` and `--reasoning-effort`.
  - Environment: `GROK_DEFAULT_MODEL`.
  - **Mid-session: yes**, with `/model` or Ctrl+M.
- **Listing models:**
  - `grok models` prints plain text; there is no `--json` flag.
  - It fetches from the xAI proxy or from `GROK_MODELS_LIST_URL`, so it needs auth and network.
  - A `models_cache.json` exists; its location is not confirmed.
- **Machine interface (ACP, via `grok agent stdio`):**
  - It supports `session/set_config_option` and `session/set_model`.
  - Its `configOptions` are `model` and `reasoning_effort` (category `thought_level`).
  - Boolean options are "not implemented yet".
  - There is no `config set` command.
- **omnigent:** omnigent's ACP row for grok passes no model, so a `/model` pick is rejected (`acp_cli_harnesses.py`).

### jcode: jcode 1.12.0

Sources:
- Source at tag v1.12.0 (github.com/1jehuang/jcode): `crates/jcode-base/src/config.rs`, `config/default_file.rs`, `config/env_overrides.rs`, `src/cli/acp.rs`, `src/cli/commands/model_listing.rs`
- `jcode --help`

Details:
- **Config:**
  - The file is `$JCODE_HOME/config.toml` (TOML; default home `~/.jcode`).
  - Environment variables override the file.
  - MCP servers come from `~/.jcode/mcp.json`, plus the project's `.jcode/mcp.json`, `.mcp.json` and `.claude/mcp.json`.
  - No schema is published. The commented template is in `default_file.rs`.
- **Settings:**
  - Top-level tables: `session`, `server`, `keybindings`, `display`, `features`, `websearch`, `tools`, `acp{profile,tool_profile}`, `auth`, `provider`, `providers.<n>`, `agents`, `hooks`, `safety`, `notifications`, `gateway`, `compaction`, `autoreview`, `autojudge`, …
  - `[provider]`: `default_model`, `default_provider`, `openai_reasoning_effort`, `anthropic_reasoning_effort`, `openai_service_tier`, `cross_provider_failover`, `model_picker_providers`, …
  - **Secrets:**
    - `providers.<n>.api_key_env` names an environment variable rather than holding the key.
    - OAuth credentials are in `~/.jcode/auth.json`.
- **Model choice:**
  - Config: `[provider] default_model`.
  - Flags: `-m/--model` and `-p/--provider`.
  - Environment: `JCODE_MODEL`, `JCODE_PROVIDER`, `JCODE_*_REASONING_EFFORT`.
  - **Mid-session: yes**, with `/model` and `/effort`.
- **Listing models:**
  - `jcode model list --json [--efforts]` prints `{provider, selected_model, available_efforts, models[], routes[]}`.
  - It fetches from the providers first, falls back to a cached or built-in list, and errors when there are no credentials.
- **Machine interface:**
  - `jcode acp` supports `session/set_config_option`, plus `session/set_model` and `session/set_reasoning_effort` as aliases.
  - Its `configOptions` are `model` and `reasoning_effort`.
  - It ignores `mcpServers`.
  - `jcode api-bridge` serves an API on a Unix socket.
  - There is no `config set` command.
- **omnigent:** omnigent's ACP row for jcode passes no model.

### copilot: GitHub Copilot CLI 1.0.112

The flake pins 1.0.112 to match github-copilot-sdk 1.0.35; nixpkgs has 1.0.129.

Sources:
- `copilot help config`, `copilot help environment`, `copilot config --help`
- The bundled `lib/github-copilot-cli/schemas/api.schema.json`
- The SDK's `copilot/client.py` and `copilot/session.py`
- https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-config-dir-reference

Details:
- **Config:**
  - **Settings live in `$COPILOT_HOME/settings.json`** (JSONC; default home `~/.copilot`).
  - `config.json` is state the CLI manages itself: "Put settings in settings.json, not here".
  - A repo's `.github/copilot/settings(.local).json` may hold only the keys a repository is allowed to override.
  - Other files: `mcp-config.json`, and `providers.json` for your own keys (path set by `COPILOT_PROVIDERS_CONFIG`).
  - No settings schema is published.
- **Settings:** about 190 dotted keys, listed by `copilot help config`.
  - **Model:** `model`, `modelProviderId`, `effortLevel`, `contextTier`, `plan*`, `subagents.agents.<n>.*`.
  - **Permissions:** `allowedUrls`, `deniedUrls`, `trustedFolders`, `defaultPermissionMode`, `sandbox.*`.
  - **Extensions:** `enabledMcpServers`, `disabledMcpServers`, `hooks`, `enabledPlugins`, `skillDirectories`.
  - **UI:** `theme`, `footer.*`, `statusLine`, `showReasoning`.
  - **Other:** `autoUpdate`, `logLevel`, `proxyUrl`, `telemetry.*`.
  - **Secrets:**
    - In settings: `storeTokenPlaintext`, `sandbox.userPolicy.network.proxy.password`.
    - In the environment: `COPILOT_GITHUB_TOKEN` or `GH_TOKEN`, `COPILOT_PROVIDER_API_KEY(_COMMAND)`, `COPILOT_PROVIDER_BEARER_TOKEN`.
- **Model choice:**
  - Config: `model`.
  - Flags: `--model <id|auto>` and `--reasoning-effort`.
  - Environment: `COPILOT_MODEL`.
  - In a session: `/model`.
  - **Mid-session: yes.** The SDK's `CopilotSession.set_model()` sends `session.model.switchTo`, which "takes effect for the next message. Conversation history is preserved".
- **Listing models:**
  - No CLI subcommand.
  - **The SDK's `CopilotClient.list_models()` sends JSON-RPC `models.list`.** It returns `ModelInfo{id, name, capabilities, policy, billing, supported_reasoning_efforts, default_reasoning_effort}`. It needs auth and is cached per client.
  - omnigent already ships this SDK.
- **Machine interface:**
  - **`copilot config [key] [value] [--list --json] [--rm] [--repo|--local]`** reads and writes settings and checks their types.
  - `copilot --acp` supports `session/set_model`, `session/set_config_option` and `thought_level`.
  - The SDK exposes the `session.model.*` methods.
- **omnigent:** the in-process SDK harness takes the model from `HARNESS_COPILOT_MODEL` and passes effort only at `create_session` (`inner/copilot_executor.py:319`).
