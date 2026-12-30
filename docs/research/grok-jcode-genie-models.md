# Model selection for grok, jcode and genie

This file answers [#47](https://github.com/lcleveland/omnigent-nix/issues/47), under map [#38](https://github.com/lcleveland/omnigent-nix/issues/38). Researched 2026-12-29.

**Sources.**
- omnigent 0.27.0 as this flake builds it: `/nix/store/irbd2hhfknzydb85jzqnajr7jwzjgiyf-omnigent-env/lib/python3.13/site-packages/omnigent`. Paths below are relative to `omnigent/`.
- The omnigent web source at tag `v0.27.0` (`web/src/...`).
- The binaries the flake ships, run with `--help` only, a scratch HOME and an empty environment:
  - grok-build 1.0.112 (nixpkgs, `/nix/store/nkhvskil…-grok-build-1.0.112`)
  - jcode 1.12.0 (`.#jcode`)
  - genie 0.6.0 (`.#genie`)
- Strings in those binaries.
- jcode source at tag `v1.12.0`.
- OpenAI Codex `main` for the app-server protocol that genie forks.

Nothing was logged in and no model was switched live. Statements about runtime behaviour come from reading the code and are marked **unverified live**.

## Answer in short

| | Why omnigent refuses | How to select a model (shipped version) | Smallest patch |
|---|---|---|---|
| grok | No entry in `model_env_keys`, so `harness_supports_model_override("grok")` is False. | `grok agent -m <id> stdio`, `GROK_DEFAULT_MODEL`, `[models] default`, ACP `session/set_model` or `session/set_config_option` (`configId: "model"`) | Add `"grok": "HARNESS_ACP_MODEL"` to `model_env_keys` |
| jcode | Same as grok. | `jcode acp -m <id>` (`-p <provider>`), `JCODE_MODEL`, `[provider] default_model`, ACP `session/set_config_option` / `session/set_model` | Add `"jcode": "HARNESS_ACP_MODEL"` to `model_env_keys` |
| genie | `GenieExecutor` deletes every model on purpose. | No `-m`/`-c` flag. `model` in `$GENIE_HOME/config.toml` or a `-p` profile; app-server `thread/start {model}` / `thread/settings/update {model}` | Delete the `run_turn` override in `inner/genie_executor.py:94-104`, add `"genie"` to `model_env_keys`, and add a UI picker (bigger) |

## How a per-session model reaches a harness in 0.27.0

There are three paths, and they behave differently.

1. **Per-turn override.** `model_override` is forwarded with every turn for every harness:
   - `server/routes/_sessions/orchestration.py:9893-9895,10185-10186`
   - `server/routes/_sessions/helpers.py:10240-10244`
   - `runner/app.py:7555-7560`

   The adapter then turns it into `ExecutorConfig(model=…)` (`runtime/harnesses/_executor_adapter.py:306`). Nothing on this path checks the harness.
2. **Launch override.** At spawn, the runner writes the override into the harness's model env var. It only does this when the harness has one in `model_env_keys` (`runner/app.py:12039-12044`).
3. **Up-front gate.** `harness_supports_model_override` (`models/model_override.py:303-323`) is true only for native CLIs and for harnesses in `_SDK_MODEL_OVERRIDE_HARNESSES = frozenset(model_env_keys())` (`models/model_override.py:44`). Sub-agent dispatch uses it:
   - `runner/tool_dispatch.py:3262-3268` turns `sys_session_send` with a `model` into the error *"harness … has no model-override plumbing. Omit 'model'…"*.
   - `runner/tool_dispatch.py:2257` skips inheriting the parent's model.

`model_env_keys` is declared in `harness_plugins.py:963-976`. It lists `acp, antigravity, claude-sdk, codex, copilot, cursor, goose, hermes, kimi, openai-agents, pi, qwen`. It does **not** list grok, jcode or genie. Checked in the packaged interpreter:

```
grok  grok  False None
jcode jcode False None
genie genie False None
acp   acp   True  HARNESS_ACP_MODEL
```

(columns: harness, canonical, `harness_supports_model_override`, `model_env_keys()[h]`)

## grok and jcode

**Why they reject.**
- Both are "builtin ACP CLI" rows in `acp_cli_harnesses.py:97-133`. The module docstring states the policy outright (`acp_cli_harnesses.py:23-25`): *"Rows own their auth and model selection (`OWN_AUTH`): no Omnigent credential or model override is wired, so a `/model` pick is rejected up front rather than silently dropped."*
- The shared spawn builder `_build_acp_cli_spawn_env` (`runtime/workflow.py:2031-2160`) sets no `HARNESS_ACP_MODEL` and no `HARNESS_ACP_SEND_MODEL`. Its docstring says so at `:2043-2044`.
- The one exception is jcode with a bound inference profile (`:2105-2144`). That path writes a jcode config and sets `HARNESS_ACP_MODEL`.
- Since neither row has a `model_env_keys` entry, the gate in path 3 rejects them, and path 2 never fires.

**A partial surprise (unverified live).** Path 1 is not blocked.
- grok and jcode run on the generic `AcpExecutor`. Before each prompt it calls `_apply_model_override(session_id, config.model)` (`inner/acp_executor.py:2714-2720`), which warm-switches:
  - with `session/set_model` when the agent returned a `models.availableModels` catalog (`:2522-2527`, `:2606-2650`);
  - otherwise with `session/set_config_option` (`:2541-2549`).
- It records models from both shapes: `availableModels` (`:1514-1540`) and a `model` config option (`:2485`).
- It reports them to the server as `ModelOptionsReported` (`:2843-2844`, `runner/acp_model_options.py:48-63`).
- The web UI shows the ACP picker when a builtin ACP row has more than one advertised model (`web/src/lib/composerCapabilities.ts:150-157`).
- So a web `/model` pick on a running grok or jcode session should already switch. What is refused is:
  - the sub-agent `model` argument (and model inheritance);
  - any launch-time model;
  - the New Chat dialog's model field, which shows only for agents with the `modelPicker` capability (`web/src/shell/NewChatDialog.tsx:4312`, `web/src/lib/nativeCodingAgents.ts`). ACP rows have no such agent entry.

**Selecting a model, at the shipped versions.**
- grok-build 1.0.112:
  - `-m/--model` and `--reasoning-effort` are options of `grok agent`, not of `stdio`. So the launch argv is `grok agent -m <id> stdio`. The current row args are `("agent", "stdio")`.
  - `GROK_DEFAULT_MODEL` and `[models] default` also work (docs embedded in the binary: *"Also `GROK_DEFAULT_MODEL`, `--model`, `-m`"*).
  - The binary contains `session/set_model`, `session/set_config_option`, `availableModels` and `currentModelId`.
- jcode 1.12.0:
  - `jcode acp -m/--model <id>` and `-p/--provider <p>` (`jcode acp --help`). `JCODE_MODEL` and `JCODE_PROVIDER` are present in the binary.
  - The ACP dispatcher handles `session/set_config_option` and `session/set_model` (aliases `modelId`/`model`), plus `session/set_reasoning_effort` (`src/cli/acp.rs:459-476` @ v1.12.0).
  - It advertises models via `configOptions` (`acp.rs:129,880-888`).

**Smallest patch (both).** Two lines in `harness_plugins.py` `model_env_keys`:

```python
        "grok": "HARNESS_ACP_MODEL",
        "jcode": "HARNESS_ACP_MODEL",
```

Effects:
- `harness_supports_model_override` becomes True, so sub-agent `model` and model inheritance are accepted.
- The runner writes the override into `HARNESS_ACP_MODEL` at spawn. `AcpExecutor` already falls back to it as the default and reset model (`inner/acp_executor.py:2586-2596`).
- The per-turn warm switch then applies it on the first turn.

No `session/new` `model` field is needed, so `HARNESS_ACP_SEND_MODEL` stays off. Both CLIs would ignore or refuse that field, and the warm switch covers it.

Caveat: when the override is cleared, `_default_model` falls back to the launch value. To reset to the agent's own model, also set `HARNESS_ACP_DEFAULT_MODEL=""` in `_build_acp_cli_spawn_env`, as `runner/app.py:11957-11960` does for `acp`. That is one more line.

## genie

**Why it rejects.** By design. genie owns its model, because Genie Code usage is billed against the model genie's own catalog picks.
- `inner/genie_executor.py:5-17` documents the choice. `:16-17` reads *"a per-turn model pick is dropped, so genie runs its own default."*
- `:38-50,64-67`: `_GENIE_OWNED_SETTINGS` forces `model=None` (plus gateway and provider) on the `CodexExecutor` constructor.
- `:94-104`: `run_turn` replaces `config.model` with `None` on every turn. This line silently drops path 1.
- `runtime/workflow.py:1830-1865`: `_build_genie_spawn_env` resolves no model.
- `onboarding/provider_config.py:1590-1593`: `harness_owns_its_credential("genie")` is True, so the session readout shows no model (`server/routes/_sessions/helpers.py:12344-12349`).
- `server/routes/_sessions/orchestration.py:9995-9999` disables smart routing for genie.
- No `model_env_keys` entry, so path 3 rejects it too.
- Web: genie has no wrapper label and is not an ACP harness, so `modelPickerKindForConv` returns `null` and no picker is drawn (`web/src/lib/composerCapabilities.ts:148-159`).

**Selecting a model, at genie 0.6.0.**
- `genie --help` and `genie exec --help` have no `-m` and no `-c`. omnigent says genie also denies them (`genie_executor.py:14`).
- The only flag is `-p/--profile <CONFIG_PROFILE_V2>`, which layers a profile that can set `model`.
- Config key `model` in `$GENIE_HOME/config.toml` (#39 inventory).
- `genie app-server` (stdio) speaks the Codex app-server protocol. The binary contains `thread/start`, `turn/start`, `thread/settings/update` and `model/list`.
- In upstream Codex, `ThreadStartParams.model` and `ThreadSettingsUpdateParams.model` are `Option<String>` (`codex-rs/app-server-protocol/src/protocol/v2/thread.rs:66-75,269-301`, `main`). omnigent already sends `"model": <value>` in `thread/start` to genie (`inner/codex_executor.py:4397-4420`); today that value is always `null`.
- Not verified: that genie 0.6.0 honours a non-null `model` there. It is a fork with no public source.

**Smallest patch.**
1. `inner/genie_executor.py`: delete the `run_turn` override (`:94-104`), or keep it only for `config.model is None`. `CodexExecutor` then uses `cfg.model` (`inner/codex_executor.py:5923`).
   - The model is part of the app-session signature (`:5944-5949`), so a change starts a fresh thread that replays history. It is not a warm switch.
   - Leave `_GENIE_OWNED_SETTINGS["model"] = None`, so genie's own config stays the default.
2. `harness_plugins.py` `model_env_keys`: add `"genie": "HARNESS_GENIE_MODEL"`, so the path-3 gate accepts sub-agent picks.
   - The env var is never read: `GenieExecutor` forces `model=None` at construction. The per-turn path carries the value.
   - Mark it with a `shortcut:` comment, or add a separate allow-set instead. That is a larger change.
3. A web picker. This is not one line:
   - `modelPickerKindForConv` needs a `genie` case.
   - It needs a model list. Options: a runner `model-options` branch calling genie app-server `model/list` (`runner/model_option_routes.py:368-386` has none for genie), or a static list.
   - Until then genie is backend-only (API, sub-agents).

Decide with the owner whether genie should be opened up at all. omnigent drops the model on purpose so that billing follows genie's catalog. The cheaper alternative is "settings editor only": edit `model` in `~/.genie/config.toml`. That fits #38's raw-editor decision with no executor patch.

## Upstream

- grok and jcode: the 2-line `model_env_keys` change is a natural upstream PR. It reverses the "rejected up front" docstring at `acp_cli_harnesses.py:23-25`, which needs updating in the same change.
- genie: the drop is deliberate policy, so upstream is unlikely to accept it without an opt-in.
