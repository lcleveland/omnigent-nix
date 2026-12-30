# PROTOTYPE findings: smoke-run of the nixpkgs CLI harnesses (issue #16)

Throwaway. omnigent 0.27.0 from this flake (`main` at 7938dda), nixpkgs = the flake's lock (c4761e9), x86_64-linux, 2026-12-29.

## How it was run

- `clis.nix`: the 11 attrs from the flake's nixpkgs, `allowUnfree`, joined into one `bin/`. `nix build --impure -f prototype/harness-smoke/clis.nix -o clis`
- Isolated omnigent on the host. `env -i` with a throwaway `HOME`, `XDG_RUNTIME_DIR` and `TMUX_TMPDIR`, and `PATH=clis/bin:tmux:coreutils:bash` (no `/run/current-system/sw/bin`, which has the owner's `claude`). `omni start --no-open --non-interactive` found 6767 taken and picked a free port (36717). Source: `host/local_server.py:1440` `pick_local_port`.
- Readiness, two sources that agree:
  1. **The server API.** `GET /v1/hosts` → `hosts[0].configured_harnesses`. This is the map the daemon sends in its hello and refreshes.
  2. **`readiness.py`.** Calls `omnigent.onboarding.harness_readiness.configured_harness_map()` from the venv with the same PATH, once with the CLIs on PATH and once without.

  `versioncheck.py` prints `harness_cli_installed()` and each min version.
- Sessions: `omni session create --agent <x> -m "Reply with exactly the word PONG and nothing else."`, then `omni session export`, `summ.py`, and `tmux capture-pane` on the session's terminal. grok and the `pi` subprocess harness have no `--agent` name, so they ran through `omni run --harness <x> -p ...` inside a tmux.
- Ollama turns used only the local `qwen4:35b-a3b`, with config written into the throwaway HOME:
  - goose: `~/.config/goose/config.yaml` with `GOOSE_PROVIDER: ollama`
  - qwen: `~/.qwen/settings.json` with `selectedType: openai` and baseUrl `:11434/v1`
  - pi: `~/.pi/agent/models.json` with an ollama provider

  codex needed no config, because omnigent auto-routed it to Ollama.
- No paid account was used and no credential dir was read.
- `switch-vm.nix` is the systemPackages question as a NixOS VM test. `nix build --impure -f prototype/harness-smoke/switch-vm.nix -L`

## Results

| attr | binary | `--version` | readiness (`/v1/hosts`) | omnigent version gate | session (omnigent) |
|---|---|---|---|---|---|
| claude-code | `claude` | `2.1.358 (Claude Code)` | claude-native `needs-auth` | >= 2.1.161 ok | Launches. TUI up, stops at "Not logged in · Please run /login" |
| codex | `codex` (+`codex-code-mode-host`) | `codex-cli 0.180.0` | codex / codex-native `true` | >= 0.137.0 ok | Launches. omnigent auto-routes to Ollama (`native-codex routing: provider 'ollama'`) but says "qwen4:35b-a3b isn't available on this host; using gpt-6.3-astra". The turn fails: Ollama 0.40.26 rejects `input[0]: unknown input item type: "additional_tools"`. Direct `codex exec --oss --local-provider ollama -m qwen4:35b-a3b` → **PONG** |
| pi-coding-agent | `pi` | `1.12.0` | pi / pi-native `needs-auth` | >= 0.84.2 ok | pi-native **turn via Ollama: PONG** (pi's own models.json). The `pi` subprocess launches but stops at omnigent's default provider: "API key auth failed for provider databricks-completions" |
| qwen-code | `qwen` | `0.30.6` | qwen / qwen-native `true` | >= 0.18.1 ok | Unconfigured: TUI stops at "Connect a Provider". With settings.json: **turn via Ollama: PONG** |
| goose-cli | `goose` | `1.60.2` | goose / goose-native `true` | >= 1.38.0 ok | Unconfigured: TUI exits at once ("Required terminal exited unexpectedly"; it is the first-run telemetry/configure prompt). With config.yaml: **turn via Ollama: PONG** |
| cursor-cli | `cursor-agent` (+`agent`) | `2026.12.15-99da7c2` | cursor-native `needs-auth` | >= 2026.06.02 **ok** | Launches, stops at "Signing in … cursor.com/loginDeepControl" |
| kiro-cli | `kiro-cli` | `kiro-cli 3.13.0` | kiro-native `true` | >= 2.10.0 ok | Launches, stops at "You are not logged in. Login now?" |
| antigravity-cli | `agy` | `1.6.2` | antigravity-native **`false`** (`agy` key: `needs-auth`); `true` with `GEMINI_API_KEY` set | >= 1.1.13 ok | **Refused before spawn**: `412 Harness 'antigravity-native' is not configured on the target host (unconfigured)`. False means no credential, and the launch gate (`_harness_availability_core` → `_FAMILY_CREDENTIAL_CHECK[gemini]`) blocks it. Needs `GEMINI_API_KEY` or one interactive `agy` OAuth first |
| devin-cli | `devin` | `devin 3000.18.13 (ff4183aacc5a)` | devin-native `true` | none | Launches, stops at "How would you like to log in?" (omnigent: "composer did not become ready within 30s") |
| grok-build | `grok` | `grok 1.0.112 (87734434fd21)` | grok `true` | none | Launches (`omni run --harness grok`), stops at "ACP session/new requires authentication, but the agent advertises no headless auth method" |
| opencode | `opencode` | `opencode v2.6.7` | opencode-native **`version-too-low`** | >= 2.0.18, < 2.1.0 **fails** | Refused before spawn: `412 … (version-too-low)` (left to the opencode ticket) |

Without the CLIs on PATH, every row goes to `binary-missing` or `false`. The one exception is claude-sdk, which stays `needs-auth` either way, as the inventory's surprise 8 says.

### Specific checks

- **pi 1.x `--approve`: works.** omnigent's `PiExecutor` (the `pi` subprocess harness) appends `--approve` for pi >= 0.79.0 (`inner/pi_executor.py:2448`).
  - pi 1.12.0 `--help` lists `--approve, -a  Trust project-local files for this run`.
  - `pi --approve --provider ollama --model qwen4:35b-a3b -p …` returned PONG.
  - The omnigent `pi` subprocess session got past argument parsing to provider auth.
  - pi-native never passes `--approve`: its argv is `--extension … --session-dir …`.
  - Caveat: pi silently accepts unknown flags too (`--bogus-flag-xyz` doesn't error). The proof is `--help` plus the real turn, not the absence of an error.
- **cursor-cli date version: passes.** `cursor-agent --version` prints `2026.12.15-99da7c2`, and `harness_cli_installed("cursor")` is True against the min `2026.06.02`. Readiness moves past the binary gate to `needs-auth`. The nix version string `0-unstable-2026-12-15` is never consulted.
- **opencode: `version-too-low`.** As expected, and the launch is refused with 412.

## systemPackages question: does a frozen-PATH daemon see a switch? **Yes.**

`switch-vm.nix`, a NixOS VM test that passed:
- The VM has `programs.omnigent.enable` and a `specialisation.goose` that adds `goose-cli` to `environment.systemPackages`.
- alice runs `omni start` from a login shell. Its daemon PATH is the wrapper prefix (tmux, git, uv, bwrap) followed by `/run/wrappers/bin:…:/etc/profiles/per-user/alice/bin:…/run/current-system/sw/bin`.
- `goose-native` reads `False` before the switch.
- Then `/run/current-system/specialisation/goose/bin/switch-to-configuration test` runs.
- After the switch, `goose-native` is `true` **2.7 s later**, with the **same daemon pid (886)** and no `omni stop`. The quick readiness refresh runs every 5 s (`host/connect.py:381`) and resolves `goose` through the symlink `/run/current-system/sw/bin`, which now points at the new generation.

So harnesses in `environment.systemPackages` need no daemon restart. The map ruling's "Docs: run `omni stop` after toggling" can be relaxed to "not needed for readiness". A session's runner may still carry its own env, but that was not tested.

## Surprises

1. **codex + Ollama through omnigent fails.** Ollama 0.40.26 rejects the `additional_tools` input item that codex 0.180 sends in the app-server/TUI path. omnigent also falls back from the requested Ollama model to `gpt-6.3-astra` ("isn't available on this host"). Plain `codex exec --oss` works, so the cause is the codex/omnigent request shape or model probe, not Nix.
2. **antigravity-native can't reach its login screen through omnigent.** With no `GEMINI_API_KEY` and no prior `agy` OAuth, readiness is `false` and the session is refused (412). Users must run `agy` once by hand. The README should say so.
3. **goose-native, unconfigured, exits instantly** (the first-run prompt kills the TUI) instead of showing a login prompt. It works once `~/.config/goose/config.yaml` names a provider.
4. **The pi subprocess harness ignores `~/.pi/agent`** and uses omnigent's provider (it defaulted to `databricks-completions`). pi-native uses pi's own config.
5. **omnigent spawns harness terminals through the user's login shell**, here `nu -c <binary> …`. Its readiness `--version` probes also run cursor-agent and agy often, which leaves logs in `/tmp/cursor-agent-logs-$UID` and `/tmp/kiro-log`.
6. **State lands outside `~/.omnigent`.** That includes `/tmp/omnigent-$UID/{claude,cursor,devin,goose,kiro,qwen}-native/<hash>`, `/tmp/omnigent-terminal-*`, `/tmp/omnigent-harness-launcher-*` and `/tmp/omnigent_pi_*`. These are tmpfs and per-session, so they don't matter for impermanence.
7. **codex warns when `CODEX_HOME` is under `/tmp`** ("could not create PATH aliases"). It is harmless.
8. **cursor-cli also installs a generic `agent` binary**, and codex adds `codex-code-mode-host`. Both land in systemPackages.

Not checked: claude via Ollama's Anthropic endpoint (omnigent forces `--model claude-opus-5-6`); kiro/devin/cursor/claude/grok/agy past login (paid accounts); a runner's env after a switch mid-session.
