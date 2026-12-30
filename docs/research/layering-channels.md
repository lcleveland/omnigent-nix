# Do the layering channels merge under the user file?

This file answers [#45](https://github.com/lcleveland/omnigent-nix/issues/45), under map [#38](https://github.com/lcleveland/omnigent-nix/issues/38). It was researched on 2026-12-29 against the versions the flake ships (`nix eval --raw --inputs-from . nixpkgs#<pkg>.version`): claude-code 2.1.358, codex 0.180.0, opencode 2.6.7, antigravity-cli 1.6.2, devin-cli 3000.18.13. omnigent is 0.27.0 as packaged here (`omnigent-env/.../site-packages/omnigent`, paths below are relative to `omnigent/`).

**Method.** Each named channel was tested in a throwaway `HOME`/`XDG_*` under the session scratch dir, with `gh` off `PATH`, `DBUS_SESSION_BUS_ADDRESS` unset, no logins and no model calls. The test: a user file sets `A=1, B=1`, and the channel sets `B=2, C=2`. If the result is `A=1, B=2, C=2`, the channel merges and wins. If `A` disappears, the channel replaces the file. Each harness's own effective-config readout was used where one exists. Where none exists, the result comes from source or a log line, and the text says which.

## Answer

| Harness | Channel | Merge or replace | Who wins over the user file | Lists | Evidence |
|---|---|---|---|---|---|
| claude | `--settings <file\|json>` | **deep merge** | **channel** (below managed only) | concatenated, de-duplicated | experiment (`get_settings`) + docs |
| codex | `-c key=value` | **deep merge** (per dotted key; inline tables merge too) | **channel** | replaced | experiment (`config/read`) + source |
| codex | `/etc/codex/config.toml` | **deep merge** | **user file** (system is the lowest layer) | replaced | experiment (layer list) + source |
| opencode | `OPENCODE_CONFIG_CONTENT` | **merge per domain** (scalars: last wins; agents: per field; mcp: per server) | **channel** (below `/etc/opencode` managed) | `instructions` union; other lists per domain | experiment (`debug config`, `debug agents`) + source |
| antigravity | `agy --settings <json\|file>` | **merge** (top-level keys and object fields) | **channel** | replaced (`permissions.allow` replaced, not appended) | experiment (CLI startup log) + docs |
| devin | `devin --config <path>` | **replace** the user `config.json` | n/a: the user file is not read at all | n/a | experiment (`rules list`) + omnigent source |

**Usable as "Nix defaults, UI overrides" with no extra code:** only codex `/etc/codex/config.toml`. It is a real layer *under* the user file, so a value the UI writes to the user file wins.

**Every other channel sits above the user file.** claude `--settings`, codex `-c`, opencode `OPENCODE_CONFIG_CONTENT` and agy `--settings` all win over the user file. A Nix default sent through one of them would beat what the UI writes to the user file. devin `--config` is worse: it replaces the user file, so anything Nix puts there has to carry the user's whole config with it, which is what omnigent already does.

**Under omnigent the picture changes again.** omnigent 0.27.0 already owns three of these channels (details per harness below):
- **opencode:** it strips `OPENCODE_CONFIG_CONTENT` before starting the session server.
- **devin:** it reserves `--config` for itself.
- **claude:** it collapses every caller `--settings` into a single flag. That is needed because claude honours only the last `--settings`.

## claude: `--settings` (2.1.358)

- **Precedence** (docs, https://code.claude.com/docs/en/settings, "Settings precedence"), highest first: managed, then **command line (`--settings`)**, then `.claude/settings.local.json`, then `.claude/settings.json`, then `~/.claude/settings.json`. The docs say `--settings` is applied "above your user, project, and local files and below managed settings".
- **Merge** (same page, "Lists merge instead of overriding"):
  - Objects merge key by key.
  - List keys such as `permissions.allow` are combined across files.
  - Four model keys have their own rules: `fallbackModel` and `modelPicker` take the whole value from one source; `availableModels` is taken as-is from managed; `modelSettings` is resolved per model.
- **Experiment.** claude has no config-print command, but its stream-json control protocol answers `get_settings` without auth. Command: `claude -p --input-format stream-json --output-format stream-json --verbose --settings '<json>'`, with `{"type":"control_request","request_id":"r1","request":{"subtype":"get_settings"}}` on stdin.
  - User file: `{"model":"user-model","cleanupPeriodDays":11,"env":{"A":"1","B":"1"},"permissions":{"allow":["Bash(ls)"]}}`
  - `--settings`: `{"model":"chan-model","env":{"B":"2","C":"2"},"permissions":{"allow":["Bash(pwd)"]}}`
  - Effective: `model=chan-model`, `cleanupPeriodDays=11`, `env={"A":"1","B":"2","C":"2"}`, `permissions.allow=["Bash(ls)","Bash(pwd)"]`.
  - The `sources` field lists `userSettings`, `flagSettings` and `policySettings`.
  - Repeating an entry already in the user list does not duplicate it.
- **Gotcha: only the last `--settings` counts.** With `--settings '{"model":"one","env":{"X":"1"}}' --settings '{"env":{"Y":"1"}}'`, the effective config was `model=user-model` and `env={A,B,Y}`. The first flag was dropped entirely. omnigent says the same in `harnesses/claude_native/caller_settings.py:422-427` ("Claude Code honours only the LAST `--settings` flag"). Because of this, omnigent pops every caller `--settings`, merges them with its own invocation settings, and passes one file (`_merge_caller_settings`, `caller_settings.py:521`). In that merge:
  - omnigent's own settings are applied last.
  - Hooks and permission lists append.
  - Other maps merge one level deep.
  - Scalars: the last one wins.
- **Another channel, wrong direction:** managed settings, `/etc/claude-code/managed-settings.json` on Linux. They are the top layer and nothing below can override them, so they are not usable for defaults that the UI can override.

## codex: `-c` and `/etc/codex/config.toml` (0.180.0)

- **Layer order** (source, `codex-rs/config/src/loader/README.md` and `loader/mod.rs` at tag `rust-v0.180.0`), highest first:
  1. legacy managed (`managed_config.toml`, MDM)
  2. **SessionFlags (`-c`)**
  3. project `.codex/config.toml`
  4. user profile
  5. **user `$CODEX_HOME/config.toml`**
  6. enterprise cloud
  7. **System `/etc/codex/config.toml`** (`SYSTEM_CONFIG_TOML_FILE_UNIX`, `loader/mod.rs:156`; not relocatable from the CLI)
- **Merge** (`codex-rs/config/src/merge.rs`, `merge_toml_values_at_path`): tables merge recursively, and anything else (scalars, arrays) is replaced by the higher layer. There are a few special cases:
  - `tui.status_line_provider` is replaced whole.
  - `shell_environment_policy` drops the `exclude`/`include_only` fields when a higher layer uses `filters`, and the reverse.
  - Network-domain and filter keys are normalised before merging.
  - `features.*.credentials` providers that share an `env` source displace each other.
- **Experiment.** `codex app-server` over stdio, `initialize`, then `config/read {includeLayers:true}`. It returns the effective config, a per-key `origins` map and the layer list.
  - User: `model="user-model"`, `[tui] notifications=true, animations=true`.
  - `-c model=chan-model -c tui.animations=false -c tui.show_tooltips=false`: effective `model=chan-model` (origin `sessionFlags`), `tui.notifications=true` (origin `user`), `animations=false`, `show_tooltips=false`. That is a deep merge, and the channel wins.
  - `-c 'tui={show_tooltips=false}'` (an inline table): `notifications` and `animations` were kept from user. An inline table merges too; it does not replace the table.
  - Arrays: user `shell_environment_policy.exclude=["A"]` with `-c 'shell_environment_policy.exclude=["B"]'` gave `["B"]`. Arrays are replaced.
  - The layer list, high to low, was `sessionFlags`, then `user`, then `system /etc/codex/config.toml`. So `/etc/codex/config.toml` sits **under** the user file, and the user file wins.
- **Caveat:** in 0.180.0, `codex --help` labels `-c` as "Deprecated. Override a legacy configuration key. Prefer a dedicated flag or set the key in `config.toml`."
- **Under omnigent:** codex-native runs with a per-session `CODEX_HOME` whose `config.toml` is a copy or symlink of the user's. omnigent writes `model` into it (`harnesses/codex_native/app_server.py:455-471`). `/etc/codex/config.toml` is an absolute path, so it still applies underneath.

## opencode: `OPENCODE_CONFIG_CONTENT` (2.6.7)

- **Load order** (source, `packages/core/src/config.ts` at tag `v2.6.7`, `load()` around lines 336-450). Documents are listed in this order, and later ones win:
  - `below`, in order: managed policies, integrations, well-known, global `~/.config/opencode`, the explicit `OPENCODE_CONFIG` file, direct files, then project directories.
  - `above`, in order: `OPENCODE_CONFIG_CONTENT`, then managed settings (the system dir `/etc/opencode`, MDM, registry). The code comment says "Managed settings load last so they override everything".
- **There is no generic deep merge.** Each domain folds the document list itself:
  - Scalar keys use `Config.latest`, so the last document that sets the key wins (`config.ts:35`).
  - Agents merge per id and per field (`config/plugin/agent.ts:74-100`).
  - MCP servers are replaced whole, per name; timeouts merge (`config/plugin/mcp.ts:41-55`).
  - `instructions` are a union across documents (`config/plugin/instruction.ts:171`).
- **Experiment** (`opencode debug config --standalone` lists the sources in order; `opencode debug agents --standalone` shows the folded agents):
  - User: `model`, `small_model`, `instructions:["A.md"]`, `agents.build.model=user-build`.
  - Content: `model=chan-model`, `instructions:["B.md"]`, `agents.plan.model=chan-plan`. The source list was user file, then content (content is later, so it wins). Agents: build kept `user-build`, plan got `chan-plan`, title kept `user-small`. The documents merged; nothing was replaced.
  - Content `agents.build={model:chan-build, description:chan-desc}` gave build `model=chan-build`. The channel wins over the user file.
- **Under omnigent this channel is closed.** `harnesses/opencode_native/app_server.py:103-115` lists `OPENCODE_CONFIG`, `OPENCODE_CONFIG_CONTENT` and `OPENCODE_CONFIG_DIR` in `_ENV_OPENCODE_DENYLIST` and drops them before spawning the per-session `opencode serve`.
  - That server also gets a per-session `XDG_CONFIG_HOME`, which hides `~/.config/opencode`.
  - omnigent copies only the providers, default model, plugins and (optionally) MCP servers from the user file into its synthesized config, and its own entries win (`provider.py:1000-1020`).
  - `/etc/opencode` still applies, as the top layer.

## antigravity: `agy --settings` (1.6.2)

- **Docs** (https://antigravity.google/docs/cli/settings, "Command-line overrides"): "To override arbitrary settings.json keys for a single session without editing the file on disk, pass `--settings` …. Values supplied with `--settings` are validated against the settings.json schema, apply for the current session only, and are never saved back to disk." The docs do not say whether the merge is deep or shallow.
- **Experiment.** agy has no config-print command, and its TUI stops at the sign-in screen. At startup, before sign-in, the CLI logs its resolved permissions to `~/.gemini/antigravity-cli/log/cli-*.log` (`cli_setting_manager.go:119 CLI settings initialized: …`).
  - User: `{"verbosity":"low","showThinking":true,"permissions":{"allow":["Bash(ls)"]}}`.
  - `--settings '{"verbosity":"high","permissions":{"deny":["Bash(rm)"]}}'` logged `permissions={Allow:[Bash(ls)] Deny:[Bash(rm)]}`. The object merges by field, so user `allow` survives.
  - `--settings '{"toolPermission":"strict","permissions":{"allow":["Bash(pwd)"],"deny":["Bash(rm)"]}}'` logged `Allow:[Bash(pwd)] Deny:[Bash(rm)]`, `toolPermission=strict`. The channel wins, and **a list is replaced, not appended**.
  - The user `settings.json` was left unchanged both times.
- **Not verified:** nesting deeper than one level (for example `orchestrator.planner`), and keys that do not show up in that log line. The binary is closed source. The only names seen are `store.(*Manager).applySessionSettings` and `main.parseSessionSettings`.
- **Under omnigent:** the `antigravity` harness uses the Python SDK, not `agy`. `antigravity_native` launches `agy` (`harnesses/antigravity_native/launch.py:263`) and does not pass `--settings`.

## devin: `devin --config` (3000.18.13)

- **Docs** (https://docs.devin.ai/cli/reference/configuration/config-file) list the files: user `~/.config/devin/config.json`, project `.devin/config.json` and `.devin/config.local.json` (only `permissions`, `read_config_from` and `hooks`), and admin `/etc/devin/system.json` (https://docs.devin.ai/cli/enterprise/system-config; enterprise host, account and proxy only, enforced). `devin --help` describes `--config` only as "Configuration file path". Neither says replace or merge.
- **Experiment** (`devin rules list --process-model in-process` needs no auth). `proj/AGENTS.md` exists, the user config sets `read_config_from.agents_standard=false`, and the `--config` file sets only `read_config_from.claude=false`.
  - Without the flag: "No rules found". The user file is honoured.
  - With `--config chan.json`: the AGENTS rule is listed. The user file was **not read**, so `--config` **replaces** it.
  - With a project `.devin/config.json` that sets `agents_standard=false`, plus `--config`: "No rules found". Project config still layers on top.
- **omnigent** agrees, and builds on it:
  - `harnesses/devin_native/bridge.py:385-410` (`write_devin_session_config`) copies the user's `config.json`, adds its hooks and an optional `agent.model`, writes a session file, and passes `--config` to it. Its docstring says "`--config` replaces only the *user* config file, so project-level `.devin/config.json` still applies on top."
  - `--config` is in `_RESERVED_PASSTHROUGH_FLAGS` (`bridge.py:1530`). A Nix or caller `--config` is rejected, because "Devin refuses a repeated flag outright".
- Devin has no layer that sits under the user file. The only per-key overlays are flags and env vars such as `--model` and `DEVIN_MODEL`.

## The other 11 families: is there any overlay channel?

#45 asks which harnesses have no channel at all. These rows were not re-tested here. They come from the #39 inventory (`docs/research/harness-settings-inventory.md` on branch `research/harness-settings-inventory`) and from a `--help` grep of each packaged binary in this session. "Overlay" means a launch-time layer that combines with the user's file without editing it.

| Family | Overlay channel | Notes |
|---|---|---|
| qwen | yes: `/etc/qwen-code/system-defaults.json` (**under** user) and `/etc/qwen-code/settings.json` (over user); env vars and flags on top | per #39; the merge depth was not checked here |
| goose | per key: environment variables override `config.yaml` keys | per #39 |
| jcode | per key: environment variables override `config.toml` (`config/env_overrides.rs`) | per #39; a fixed set of keys only |
| genie | `-p/--profile <name>` layers `$GENIE_HOME/<name>.config.toml` **over** the user config (`genie --help`); the binary names a system layer | codex fork; the system path was not checked |
| pi | **none**: `--agent-dir` / `PI_CODING_AGENT_DIR` relocate the directory (replace) | |
| kimi | **none**: `KIMI_CODE_HOME` relocates; omnigent already uses a private home with a subset of keys | |
| hermes | **none** for config: `-m`/`--provider` flags only; `HERMES_HOME` relocates; omnigent uses a per-session home with a subset of keys | |
| cursor | **none**: `CURSOR_CONFIG_DIR` relocates; a few flags (`--model`, `--sandbox`) | |
| kiro | **none**: `KIRO_HOME` relocates | |
| grok | **none**: `GROK_HOME` relocates | |
| copilot | **none** for the file: `COPILOT_HOME` relocates; per-key env such as `COPILOT_MODEL` | omnigent drives it through the SDK |

## What this means for "Nix defaults, UI overrides"

- **Only codex `/etc/codex/config.toml` and qwen `system-defaults.json` (per #39) sit under the user file.** Each is one NixOS `environment.etc` entry, and the UI's writes to the user file win.
- **The other channels win over the user file.** Using one of them for Nix defaults means the UI cannot override those keys by editing the user file. The flake would have to build the channel content *minus* the keys the user file sets, or write the defaults into the per-session file omnigent already builds (claude caller settings, codex session `config.toml`, opencode synthesized config, devin session config).
- **devin `--config` and opencode `OPENCODE_CONFIG_CONTENT` are owned or blocked by omnigent 0.27.0.** Any Nix layer for those two has to be a patch to omnigent's session-config builders (`devin_native/bridge.py:write_devin_session_config`, `opencode_native/provider.py`).

## Not checked

- Model or auth calls were not made, so these results show what the config loader produced, not what a live turn did.
- antigravity: merging deeper than one level.
- opencode: domains other than model, agents, MCP and instructions.
- The qwen, goose, jcode and genie rows were not re-tested.
