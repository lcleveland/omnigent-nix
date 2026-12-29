# How does the host find harness CLIs and tmux?

Research for [#8](https://github.com/lcleveland/omnigent-nix/issues/8). Every claim cites
omnigent-ai/omnigent at tag `v0.27.0` (commit `243ad3ceda26e43f6de6c960dba7e2333c029199`)
unless stated otherwise. Paths are relative to that repo.

## Answer

- **Everything resolves against the daemon's own `PATH`, which is the `PATH` of the shell
  that ran `omni` when the daemon was first spawned.** There are no fixed Nix paths. The
  only fixed fallbacks are `~/.local/bin`, `/usr/local/bin`, `/opt/homebrew/bin`,
  `~/.npm-global/bin` and nvm dirs.
- **`OMNIGENT_<NAME>_PATH` only changes which binary gets launched.** For most harnesses the
  picker's readiness check ignores it and looks only at `PATH`. Readiness honours the
  override only for `pi` and `genie`. So `PATH` must carry the harness CLIs. An override
  alone still leaves `binary-missing` on the picker.
- **tmux is resolved only through `PATH`.** It must report a version of at least 3.3 from
  `tmux -V`. There is no `OMNIGENT_TMUX_PATH`.
- **The pilot's `tmux-unavailable` came from the tuios shim.** The daemon's environment is
  allowlisted and drops `$TMUX`. Without `$TMUX`, the shim answers `tmux -V` with exit 1
  because no real tmux follows it on `PATH`. Omnigent reads that as "could not determine
  the tmux version". This was reproduced on this machine (see section 4).
- **What the wrapper must do:** `--prefix PATH : ${lib.makeBinPath [ tmux git uv bubblewrap ]}`.
  The prefix puts a real tmux ahead of the shim. Harness CLIs come from the user's profile,
  which is already on the inherited `PATH`. Optional: `OMNIGENT_OPENCODE_SKIP_VERSION_CHECK`
  for a nixpkgs opencode outside 2.0.x.

## 1. What the daemon inherits

- `_ensure_host_daemon` spawns `sys.executable -P -m omnigent.host._daemon_entry --local`
  with `env=_build_host_daemon_env(...)` (`omnigent/cli.py:4018-4023`,
  `omnigent/cli.py:3517-3547`).
- That environment is an allowlist of the CLI's `os.environ` (`omnigent/cli.py:4143-4165`).
  It keeps:
  - `_RUNNER_ENV_ALLOWLIST`, which includes `PATH`, `HOME`, `USER`, `SHELL`, `TMPDIR`,
    `XDG_RUNTIME_DIR`, `TERM`, `LANG` and so on (`omnigent/host/connect.py:705-742`);
  - provider keys (`omnigent/cli.py:789-827`);
  - any variable with a prefix in `_LOCAL_DAEMON_ENV_PREFIXES`, which includes
    `OMNIGENT_` (`omnigent/cli.py:828-834`). So every `OMNIGENT_*_PATH` and
    `OMNIGENT_OPENCODE_SKIP_VERSION_CHECK` reaches the daemon;
  - `DO_NOT_TRACK` and `DISABLE_TELEMETRY` (`omnigent/cli.py:4150-4153`).
- **`TMUX` is not on any of these lists** (no match for `"TMUX"` in `omnigent/cli.py` or
  `omnigent/host/connect.py`), so the daemon never sees it.
- `PATH` is frozen once the daemon is running. A running daemon is reused unless the
  server-config signature drifts. That signature covers only auth, features, title
  instructions, package version, base path and frame-ancestors
  (`omnigent/host/local_server.py:230-300`). A changed `PATH` or `OMNIGENT_*_PATH` takes
  effect only after `omni stop`. A wrapper rebuild that changes the package version does
  force a respawn. `resolve_cli_binary`'s own docstring calls this "the host daemon's frozen
  `PATH`" (`omnigent/_platform.py:110-112`).
- Readiness runs inside the daemon (`omnigent/host/connect.py:4697` calls
  `configured_harness_map()`). Its `shutil.which` therefore uses the daemon's `PATH`.

## 2. How each harness binary is resolved

### The common resolver

`resolve_cli_binary(name, env_var=None)` (`omnigent/_platform.py:100-153`) tries, in order:

1. `env_var`, if the caller passed one (as a name on `PATH` or as an executable file);
2. `shutil.which(name)` on the process `PATH`;
3. `_cli_fallback_dirs()`: `~/.local/bin`, `/usr/local/bin`, `/opt/homebrew/bin`,
   `~/.npm-global/bin` and `~/.nvm/versions/node/*/bin` (`omnigent/_platform.py:44-57`).

No Nix location appears in that list: neither `/etc/profiles/per-user/$USER/bin` nor
`/run/current-system/sw/bin`.

### Readiness (the picker states the pilot saw)

- `configured_harness_map()` (`omnigent/onboarding/harness_readiness.py:1126-1201`) calls
  `_harness_availability` (`:1016-1067`) for each harness.
- CLI-backed harnesses then go through `_binary_availability_reason` (`:954-973`), which
  calls `harness_cli_installed` and then `harness_cli_binary`
  (`omnigent/onboarding/harness_install.py:1065-1075`, `:1099-1132`).
- **`harness_cli_binary` calls `resolve_cli_binary(spec.binary)` without an `env_var`.** It
  checks an `OMNIGENT_*_PATH` override only for `pi` and `genie`, through
  `resolve_harness_path` (`harness_install.py:1071-1074`).
- Codex readiness uses `_find_codex_cli()`, which also does `resolve_cli_binary("codex")`
  with no `env_var` (`omnigent/harnesses/codex_native/main.py:237-246`, `:301-302`).
- So for claude, codex, opencode, cursor, goose, qwen, kimi, kiro, hermes and devin,
  readiness looks only at `PATH` and the fallback dirs.
- Outcomes: a missing binary gives `binary-missing`. A binary outside the version range
  gives `version-too-low`. A `--version` call that times out gives `cli-unresponsive`
  (`harness_readiness.py:954-973`). The goose, kiro, hermes, devin and cursor native
  harnesses report a bare `False` instead of `binary-missing` (`:940-951`, `:257-270`).

### Version gate

- `_harness_cli_version_satisfies` (`harness_install.py:988-1040`) runs `<binary> --version`.
  A non-zero exit or output it cannot parse counts as "not satisfied"
  (`harness_install.py:1202-1228`).
- Minimum versions (`harness_install.py:136-145`):

| key | binary (`harness_install.py`) | min version |
|---|---|---|
| claude (`anthropic`) | `claude` (:286-299) | 2.1.161 |
| codex (`openai`) | `codex` (:300-313) | 0.137.0 |
| pi | `pi` (:314-321) | 0.84.2 |
| opencode | `opencode` (:325-333) | **≥ 2.0.18, < 2.1.0** |
| qwen | `qwen` (:334-347) | 0.18.1 |
| cursor | `cursor-agent` (:348-360) | 2026.06.02 |
| kimi | `kimi` (:373-382) | 0.7.0 |
| kiro | `kiro-cli` (:383-389) | 2.10.0 |
| antigravity | `agy` (:399-409) | 1.1.13 |
| goose | `goose` (:410-416) | 1.38.0 |
| hermes | `hermes` (:417-424) | 0.17.0 |
| devin / genie | `devin` / `genie` | none |

- OpenCode is pinned to 2.0.x: `OPENCODE_MIN_VERSION = "2.0.18"` and
  `OPENCODE_MAX_VERSION_EXCLUSIVE = "2.1.0"`
  (`omnigent/harnesses/opencode_native/client.py:36-37`). Setting
  `OMNIGENT_OPENCODE_SKIP_VERSION_CHECK` to any non-empty value accepts any version
  (`client.py:41-46`, `harness_install.py:1012-1014`).
- Note that the cursor CLI is `cursor-agent`, not `cursor`.

### Launch (after readiness says yes)

- `resolve_harness_command` applies this precedence: `--command`, then
  `OMNIGENT_<NAME>_PATH` (through `resolve_harness_path`), then config
  `harness.<id>.command`, then the default (`omnigent/harness_startup_config.py:16-22`,
  `:352-365`).
- The env-var name is `OMNIGENT_` + the harness id with `-native` stripped, upper-cased,
  with `-` turned into `_`. `claude-sdk` maps to `claude`
  (`harness_startup_config.py:100-114`).
- Each native main resolves the result through `resolve_cli_binary`, for example
  `omnigent/harnesses/goose_native/main.py:137` and
  `omnigent/runner/native/orchestration.py:11316`, `:11433` for claude.
- Exact names found in the source:
  - `OMNIGENT_CLAUDE_PATH`, also used by claude-sdk (`omnigent/inner/claude_sdk_executor.py:1125`, `:1870`);
  - `OMNIGENT_CODEX_PATH` (`omnigent/inner/codex_executor.py:627-632`);
  - `OMNIGENT_PI_PATH`;
  - `OMNIGENT_CURSOR_PATH` (`omnigent/cli_native.py:804`);
  - `OMNIGENT_GOOSE_PATH` (`omnigent/onboarding/goose_auth.py:30`);
  - `OMNIGENT_QWEN_PATH`;
  - `OMNIGENT_KIMI_PATH`;
  - `OMNIGENT_KIRO_PATH`;
  - `OMNIGENT_HERMES_PATH`;
  - `OMNIGENT_DEVIN_PATH`;
  - `OMNIGENT_GENIE_PATH` (`omnigent/onboarding/genie_app_server.py:35`).
- The deprecated `HARNESS_{CODEX,PI,KIMI,GOOSE,QWEN,HERMES}_PATH` names are still read
  (`harness_startup_config.py:59-66`).
- **opencode is the exception: it is `PATH` only.** `OMNIGENT_OPENCODE_PATH` appears only
  in a comment (`omnigent/cli_native.py:570-574`).
  - Both runtime call sites build `OpenCodeNativeServer` with no `opencode_path`
    (`omnigent/runner/native/orchestration.py:2270-2275`,
    `omnigent/harnesses/opencode_native/http_transport.py:190-193`).
  - So `find_opencode_cli(None)` falls back to `shutil.which("opencode")`, with no
    override and no fallback dirs (`omnigent/harnesses/opencode_native/app_server.py:139-159`,
    `:514`).

## 3. How tmux is resolved

- `tmux_unavailable_reason()` (`omnigent/util/tmux_compat.py:63-94`) does
  `shutil.which("tmux")` on the current `PATH` every call. There is no env override and no
  fixed path. It then calls `tmux_version()`.
- `tmux_version()` (`tmux_compat.py:29-60`) runs `[tmux, "-V"]` and takes
  `(\d+)\.(\d+)` from stdout **only when the exit code is 0**. Anything else returns
  `None`.
- The minimum is 3.3, for `allow-passthrough` (`tmux_compat.py:23-24`).
- There are no socket checks and no `$TMUX` checks in this path. Managed terminals later
  run tmux on their own `-S <socket>` (for example `omnigent/terminals/control_bridge.py:689`).
- `configured_harness_map` probes tmux once per call. If tmux is unusable, every native
  harness whose state is otherwise `True` becomes `"tmux-unavailable"`
  (`harness_readiness.py:1111-1123`, `:1188-1199`). `needs-auth` and `binary-missing`
  take precedence over it.

## 4. Why the tuios shim reads as `tmux-unavailable`

- `/run/user/1000/tuios/tmux/bin/tmux` is a symlink to the `tuios` binary itself
  (`/nix/store/…-tuios-0.13.3/bin/tuios`). It is not a script.
- What it does, observed here on 2026-12-29:
  - **Inside a tuios pane (`TMUX=/run/user/1000/tuios/tmux/socket,…`):** `tmux -V` prints
    `tmux 3.4` and exits 0.
  - **With `TMUX` unset (`env -u TMUX …`):** `tmux -V` prints
    `tmux: this is the tuios tmux shim, and the call is not for it (TMUX does not name it); no tmux on PATH other than the tuios shim`
    and **exits 1**.
  - **With `TMUX` unset and a real tmux later on `PATH`:** the shim hands off, and
    `tmux -V` prints `tmux 3.8` and exits 0.
- The daemon drops `TMUX` (section 1), so its probe gets exit 1, which gives
  `tmux_version() == None` and then "Could not determine the installed tmux version"
  (`tmux_compat.py:50-59`, `:83-87`). That turns native-claude from `True` into
  `tmux-unavailable`.
- Reproduced by loading `omnigent/util/tmux_compat.py` from the v0.27.0 checkout and
  calling `tmux_unavailable_reason()`:

| environment | result |
|---|---|
| tuios pane, `TMUX` set | `None` (usable) |
| `env -u TMUX` (as the daemon sees it) | `'Could not determine the installed tmux version; managed terminals require tmux 3.3 or newer'` |
| `env -u TMUX PATH=<nixpkgs tmux 3.8>/bin:$PATH` | `None` (usable) |

- Inference: the pilot ran `omni` inside a tuios pane with no real tmux installed
  (`/run/current-system/sw/bin/tmux` and `/etc/profiles/per-user/$USER/bin/tmux` do not
  exist on this machine). That matches exactly.

## 5. What the Nix wrapper or module must provide

1. **`makeWrapper … --prefix PATH : ${lib.makeBinPath [ tmux git uv bubblewrap ]}`**
   (already ruled).
   - It must be `--prefix`, not `--suffix`. With a prefix, `shutil.which("tmux")` finds
     nixpkgs tmux (3.8 on unstable, well above 3.3) before the tuios shim.
   - A suffix would also pass the version probe, because the shim hands off to it, but
     every managed-terminal tmux call would then go through the shim.
   - The prefixed `PATH` is what the CLI passes to the daemon, because `PATH` is
     allowlisted.
2. **Harness CLIs need nothing from the wrapper** as long as the user has them in
   `home.packages`, `users.users.<name>.packages` or `environment.systemPackages`.
   - The CLI-spawned daemon inherits the login shell's `PATH`, which includes
     `/etc/profiles/per-user/$USER/bin` and `/run/current-system/sw/bin`, and
     `--prefix` keeps that `PATH`.
   - Do **not** rely on `OMNIGENT_*_PATH` alone. Readiness ignores it for everything
     except pi and genie, so the picker would still show `binary-missing`. Use it only to
     pick a specific binary when several are on `PATH`.
   - A wrapped CLI that is not on `PATH` (the pilot's opencode) must be put on `PATH`.
     For opencode no env override exists at all.
3. **opencode:** readiness needs `2.0.18 ≤ v < 2.1.0`. If the nixpkgs opencode falls outside
   that range, either pin it or document `OMNIGENT_OPENCODE_SKIP_VERSION_CHECK=1`. It is an
   `OMNIGENT_*` variable, so it survives the daemon allowlist. Leave it to the user rather
   than setting it in the wrapper, since it disables a real compatibility guard.
4. **Cursor's binary is `cursor-agent`**, and the other version floors are listed in
   section 2. Write these down where we tell users to install harnesses.
5. **Document that a running daemon keeps its old `PATH`.** After adding a harness, or
   when starting `omni` from a different environment, run `omni stop` so the next `omni`
   respawns the daemon. A flake bump respawns it anyway, because the version is in the
   config signature.
6. **Nothing is needed for `$TMUX` or sockets.** Omnigent never reads `$TMUX` when it
   detects tmux, and it runs its own `-S` sockets.

## 6. claude-sdk and the SDK's bundled `claude` binary

v0.27.0's `uv.lock` pins `claude-agent-sdk` 0.2.190 (`uv.lock:750-752`). `pyproject.toml:113`
only asks for `>=0.1.62`. The SDK citations below are from
anthropics/claude-agent-sdk-python tag `v0.2.190` (commit
`ffa7c116e4b18aefad5c3683b2222df2b5094277`). That wheel bundles Claude Code 2.1.337
(`src/claude_agent_sdk/_cli_version.py:3`).

### The order the claude-sdk harness uses (`omnigent/inner/claude_sdk_executor.py`)

1. **`_find_system_claude()`** (`:1860-1870`): `resolve_cli_binary("claude", env_var="OMNIGENT_CLAUDE_PATH")`
   (`:1125`). That means `OMNIGENT_CLAUDE_PATH` first, then `PATH`, then the fallback dirs
   from section 2. The executor calls this first. Its comment says it prefers the system
   CLI because "the bundled CLI may be older" (`:3038-3043`).
2. **Only if nothing was found and the spec is sandboxed** (`sandbox.type != "none"`), it
   uses `_find_bundled_claude()`, which is `claude_agent_sdk/_bundled/claude`
   (`:3045-3051`, `:1873-1880`). If that is missing too, it raises `OSError`.
3. When a path was found, it is passed as `options.cli_path`, possibly through a sandbox
   launcher (`:3069-3111`, `:4938-4939`). Compaction uses the same `options`
   (`omnigent/inner/claude_compaction.py:148-166`).
4. **Otherwise (no system claude, not sandboxed) `cli_path` is left unset and the SDK picks
   the binary itself.** `SubprocessCLITransport._find_cli` tries **the bundled binary
   first**, then `shutil.which("claude")`, then `~/.npm-global/bin`, `/usr/local/bin`,
   `~/.local/bin`, `~/node_modules/.bin`, `~/.yarn/bin` and `~/.claude/local`
   (`src/claude_agent_sdk/_internal/transport/subprocess_cli.py:320-391`). Because omnigent
   has already done step 1, the SDK reaching `PATH` here can only find something in the
   rare case that omnigent's lookup missed it.

The SDK's `cli_path` option has no omnigent config knob of its own. `OMNIGENT_CLAUDE_PATH`
is how you set it. The SDK only **warns** about an old CLI, below a minimum of 2.0.0
(`subprocess_cli.py:43`, `:1244-1250`). Picker readiness for `claude-sdk` checks only
credentials and never a binary (`omnigent/onboarding/harness_readiness.py:903-937`).

### The bundled binary does not run on NixOS as shipped

The pilot's uv install has `claude_agent_sdk` **0.2.205**: `uv tool install` ignores
upstream's lock. Its `_bundled/claude` is 326 MB and reports Claude Code 2.1.358 in
`claude.version`. Its ELF interpreter is `/lib64/ld-linux-x86-64.so.2`, and running
`--version` fails with NixOS's stub-ld error, exit 127. This was observed on 2026-12-29.
Unless our build runs autoPatchelf on it, the bundled CLI is already unusable on the
target hosts.

### Can the package drop it?

**Yes, as long as a real `claude` is reachable.**

- With nixpkgs `claude-code` on the daemon's `PATH`, or `OMNIGENT_CLAUDE_PATH` pointing
  at it, step 1 always wins. In that case the bundled file is never consulted, sandboxed
  or not. nixpkgs-unstable has `claude-code` 2.1.358 today, which is above omnigent's
  native floor of 2.1.161.
- Without any system claude:
  - Today, the SDK picks the bundled binary, which dies with stub-ld.
  - After removal, the SDK raises `CLINotFoundError`. omnigent maps that to a
    non-retryable error (`omnigent/runtime/harnesses/_executor_adapter.py:1671-1680`),
    and sandboxed specs raise `OSError("Sandboxed Claude requires a system or SDK-bundled CLI")`.
  - Either way it fails; the removal just makes the error clearer.

So deleting `claude_agent_sdk/_bundled/claude` (about 313 MiB) is safe and loses nothing
that works. The module should then document that claude-sdk needs `claude` on `PATH`. The
optional alternative is to set `OMNIGENT_CLAUDE_PATH=${claude-code}/bin/claude` in the
wrapper. But that would force our pinned claude-code over the user's own, so leaving it to
`PATH` is better. Not checked: whether a uv2nix build would autoPatchelf the bundled
binary into something that works.
