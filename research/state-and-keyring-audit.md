# State and keyring audit (omnigent v0.27.0)

Answers [#5](https://github.com/lcleveland/omnigent-nix/issues/5).

Sources, all read at a fixed revision:

- omnigent `v0.27.0` (commit `243ad3ceda26e43f6de6c960dba7e2333c029199`), cited as `omnigent:<path>:<line>`
- keyring `v25.7.0` (the version pinned in omnigent's `uv.lock:2487-2488`), cited as `keyring:<path>:<line>`
- nixpkgs at itera's locked rev `c4761e97`, cited as `nixpkgs:<path>:<line>`
- itera at commit `980daea4`, cited as `itera:<path>:<line>`

## Answer

1. **Durable state.** Everything omnigent itself must keep across a reboot lives under `~/.omnigent`. The one exception is `~/omnigent-projects`, the folder where the web UI creates new projects.
2. **The `omnigent` entry.** Nothing in 0.27.0 writes `~/omnigent`. Upstream only *reads* it, in the uninstaller and the install ledger.
3. **Correct `persistedHomePaths`:** `[ ".omnigent" "omnigent-projects" ]`. Keeping `"omnigent"` does no harm, but no omnigent code uses it.
4. **Temp state.** Everything under `/tmp/omnigent-<uid>/` and `$TMPDIR` is transient on purpose and must **not** be persisted.
5. **itera has a secret service by default.** `itera.keyring.enable` defaults to `true`, and it turns on gnome-keyring, which is D-Bus-activatable. So from a desktop session, omnigent's keyring picks the **SecretService** backend, not the file.
6. **The file fallback.** omnigent writes `~/.omnigent/secrets.json` (mode 0600) only when a keyring call raises `KeyringError`. That happens when there is no session bus (for example over SSH), when `itera.keyring.enable = false`, when the keyring stays locked, or when `OMNIGENT_DISABLE_KEYRING=1` is set. `.omnigent` is persisted, so the file is covered.
7. **Keyring storage is persisted.** gnome-keyring's store, `~/.local/share/keyrings`, survives reboots through itera's default `homes.directories` entry `.local/share`.
8. **Gotcha: secrets can split between two stores.** If a secret is saved while the keyring is unreachable, it goes to `secrets.json`. Later, when the keyring *is* reachable, omnigent returns the keyring's `None` and never looks in the file.

## Paths written in local-only use

`†` marks paths pinned to `~/.omnigent` even if `OMNIGENT_DATA_DIR` is set. The flake does not set that variable (charting ruling), so `†` doesn't matter here.

### Under `~/.omnigent`: must survive a reboot (persist the whole directory)

The root is `data_dir()`: `$OMNIGENT_DATA_DIR` if set, else `~/.omnigent` (`omnigent:omnigent/process_logging.py:367-370`). Config and `secrets.json` resolve to the same directory through `$OMNIGENT_CONFIG_HOME`, else `~/.omnigent` (`omnigent:omnigent/onboarding/secrets.py:106-127`). Upstream's own inventory is `omnigent:docs/DATA_DIR_LAYOUT.md:36-162`. In summary:

| Path | Survive reboot? | Why |
|---|---|---|
| `config.yaml`, `secrets.json` | yes | user config and file-backed API keys (`DATA_DIR_LAYOUT.md:40`; `secrets.py:121-166`) |
| `chat.db` (+`-wal`, `-shm`), `artifacts/`, `attachments/` | yes | conversations; Alembic-migrated DB (`DATA_DIR_LAYOUT.md:41,56-57`) |
| `auth_tokens.json`/`.lock`, `telemetry.json`, `install_ledger.json`, `runners/runner_id` | yes | identity and tokens (`DATA_DIR_LAYOUT.md:42,45,47,59`) |
| `claude-native/`, `opencode-native/`, `codex-native/`†, `pi-native/`†, `antigravity-native/`† | yes | `launch.json` used to resume native sessions (`DATA_DIR_LAYOUT.md:135-157`). The code says this is deliberately *not* in /tmp because "tmpfs gets cleared on reboot" (`omnigent:omnigent/harnesses/claude_native/state.py:21-28`). |
| `agents/`†, `models/`† | yes | user agents and downloaded dictation models (`DATA_DIR_LAYOUT.md:64-65`) |
| `logs/`, `crashes/`, `debug/`†, `cache/`, `profiles/` | nice to have | diagnostics and derived caches (`DATA_DIR_LAYOUT.md:55,62-63,66-67`) |
| `local_server.pid`/`.sig`, `host.pid`, `daemons/`, `session-env/`, `omnigent-terminal-files/` | no (harmless) | runtime registries; stale after a reboot and swept or overwritten (`DATA_DIR_LAYOUT.md:43-44,58,60-61`) |
| `.update_check.json`† | no | not written, because the flake sets `OMNIGENT_NO_UPDATE_CHECK=1` (`omnigent:omnigent/update_check.py:62-63`) |
| `admins`, `allowed_domains`, `sharing_mode`, … | n/a | server-operator files, which local-only use doesn't need (`DATA_DIR_LAYOUT.md:48-49`) |

The volatile entries are a small, scattered set inside the directory. Persisting the whole of `.omnigent` is right; carving them out isn't worth it.

### Under `$HOME`, outside `~/.omnigent`

| Path | Written by 0.27.0? | Survive reboot? |
|---|---|---|
| `~/omnigent-projects/<slug>` | **yes**: the web UI's "new project" creates the default working folder here on the host (`omnigent:web/src/lib/projectFolder.ts:1-2,22-30`; used by `web/src/shell/NewProjectButton.tsx:362` and `web/src/shell/newSessionHome/HomeProjectControls.tsx:139`) | **yes**: it holds the user's project checkouts |
| `~/omnigent` | **no**. Only recorded by the install ledger (`omnigent:omnigent/install_ledger.py:180,552`) and offered for removal by the uninstaller if it exists (`omnigent:scripts/uninstall_oss.sh:602-603`; `omnigent:omnigent/cli.py:6142`). README calls it "your workspace" (`omnigent:README.md:275`), but no code creates it. | only if the user keeps files there |
| `~/.config/omnigent/azure-devops/token.json` | no. Read-only, "Reserved for a future credential part that writes this file" (`omnigent:omnigent/runner/azure_devops_client.py:97-99`) | n/a |
| `$XDG_{CONFIG,CACHE,STATE}_HOME/Omnigent` | Electron desktop app only (`omnigent:omnigent/install_ledger.py:420-433`), which is out of scope | n/a |
| Shell profiles, `~/.claude.json` / `~/.codex/config.toml` MCP entries | Only `install_oss.sh` and setup flows write these. The ledger just *observes* them (`omnigent:omnigent/install_ledger.py:337-345,460-466`). The Nix wrapper replaces the installer. | n/a |
| Harness homes: `~/.claude`, `~/.codex`, `~/.qwen`, `~/.pi/agent`, `~/.config/goose`, `~/.local/share/opencode`, `~/.databrickscfg` | Written by the harness CLIs and their `setup` login flows, not by omnigent core (e.g. `omnigent:omnigent/session_import/local.py:793-877` only reads them) | the harness's problem. On itera, `.claude`, `.config` and `.local/share` are already persisted (`itera:modules/nixos/core/impermanence.nix:209-220`); `.codex`, `.qwen` and `.pi` are not (the map already says to document `.codex`). |

### Under `/tmp` and `$TMPDIR`: must NOT survive (and on itera, `/` is tmpfs anyway)

| Path | Source |
|---|---|
| `/tmp/omnigent-<uid>/` harness socket root (override: `OMNIGENT_HARNESS_TMP_PARENT`) | `omnigent:omnigent/runtime/harnesses/paths.py:12-23` |
| `$TMPDIR/omnigent-<uid>/claude-native/` bridge (hooks, tmux, bearer token) | `omnigent:omnigent/harnesses/claude_native/bridge.py:258-262` |
| `$TMPDIR/omnigent-<uid>/{qwen,hermes,cursor}-native/` per-session bridge dirs | `omnigent:omnigent/harnesses/qwen_native/bridge.py:61`, `hermes_native/bridge.py:53`, `cursor_native/bridge.py:39`; `DATA_DIR_LAYOUT.md:159-162` |
| Assorted `tempfile.mkdtemp`/`NamedTemporaryFile` scratch files (sandbox, codex executor, tools) | about 40 modules under `omnigent/`; all scratch files |

Caveat: qwen, hermes and cursor keep their *per-session bridge dirs* in tmp, so after a reboot those three harnesses can't resume the native session. Upstream did this on purpose, and persisting `/tmp` would be wrong. It's an upstream limitation to note, not something to fix.

### Anywhere else

The `keyring` library reads, but never writes, `$XDG_CONFIG_HOME/python_keyring/keyringrc.cfg` (`keyring:keyring/util/platform_.py:33-35`; `keyring:keyring/core.py:159-168`). When gnome-keyring is in use, secrets land in its store, `~/.local/share/keyrings` (see below). No system-level paths are written in local-only use.

## Keyring: which backend on an itera host

**How omnigent decides** (`omnigent:omnigent/onboarding/secrets.py:10-26,169-222`):

- It tries `keyring.set/get_password("omnigent", name)` unless `OMNIGENT_DISABLE_KEYRING` is truthy (`:56,63-88`).
- On `keyring.errors.KeyringError` it falls back to `~/.omnigent/secrets.json`, created 0600 (`:47,147-166,180-190`).
- Reading: if the keyring *works*, its answer is returned, even when that answer is `None` (`:206-209`). The file is consulted only after a keyring error (`:210-212`). If the keyring errors and the file has no entry, omnigent raises an error telling the user to check `DBUS_SESSION_BUS_ADDRESS`/`XDG_RUNTIME_DIR` (`:213-221`).

**How keyring 25.7.0 picks a backend.** It takes the highest-priority viable backend, else `fail.Keyring()` (`keyring:keyring/core.py:96-112`).

- `SecretService` is viable only if secretstorage ≥ 3.2 imports *and* the Secret Service is "running or activatable through D-Bus" (`keyring:keyring/backends/SecretService.py:33-50`). secretstorage and jeepney are Linux deps of keyring in omnigent's lock (`omnigent:uv.lock:2494,2496`), so the import succeeds.
- `KWallet` needs `dbus-python` (`keyring:keyring/backends/kwallet.py:40-42`). omnigent's lock doesn't include it, so KWallet is never viable, even with kwallet running.
- `keyrings.alt` isn't in the lock either, so no plaintext alternative backend gets picked.
- `fail.Keyring` raises `NoKeyringError` (`keyring:keyring/backends/fail.py:21-30`), which subclasses `KeyringError` (`keyring:keyring/errors.py:25`). So omnigent falls back to the file.
- A locked collection whose unlock prompt is dismissed raises `KeyringLocked`, also a `KeyringError` (`keyring:keyring/backends/SecretService.py:65-68`; `keyring/errors.py:21`), so omnigent falls back to the file here too.

**What itera enables:**

- `itera.keyring.enable` defaults to `true` (`itera:modules/nixos/core/keyring.nix:44-48`). It sets `services.gnome.gnome-keyring.enable` and the PAM unlock for `login` (plus `dankshell` when DMS is on) (`:50-55,75-79`).
- The battery is auto-imported (`itera:modules/nixos/default.nix:51-52`).
- The nixpkgs gnome-keyring module puts `gnome-keyring` in `services.dbus.packages` (`nixpkgs:nixos/modules/services/desktops/gnome/gnome-keyring.nix:31-34`), so `org.freedesktop.secrets` is D-Bus-activatable. That satisfies the `SecretService` priority check.
- KWallet and KeePassXC are not configured anywhere in itera (grep for `kwallet|keepassxc` over `*.nix` finds nothing).

**Persistence of the keyring store.** gnome-keyring keeps its data in `~/.local/share/keyrings`. itera persists `.local/share` for every normal user by default (`itera:modules/nixos/core/impermanence.nix:195-210`; `homes.enable` defaults to `true` at `:197-198`). The only explicit mention of `.local/share/keyrings` is an option *example* (`:291-292`), and it's redundant with the default.

**Result per situation:**

| Situation on an itera host | Backend | Where the secret lives |
|---|---|---|
| `omni` run from the desktop session (default) | SecretService (gnome-keyring) | `~/.local/share/keyrings` (persisted through `.local/share`) |
| No session bus (SSH, or a TTY without D-Bus), or `itera.keyring.enable = false` | `fail.Keyring` → `NoKeyringError` → file | `~/.omnigent/secrets.json` (persisted through `.omnigent`) |
| Keyring locked and unlock prompt dismissed | `KeyringLocked` → file | `~/.omnigent/secrets.json` |
| `OMNIGENT_DISABLE_KEYRING=1` | file | `~/.omnigent/secrets.json` |

So on a host with **no** secret service, omnigent does fall back to `~/.omnigent/secrets.json`. But itera hosts have one by default.

## Implications for the module

- Set `persistedHomePaths = [ ".omnigent" "omnigent-projects" ]`.
  - `omnigent-projects` is new: without it, projects created from the web UI vanish on reboot while `chat.db` still points at them.
  - `omnigent` can be dropped, because 0.27.0 never writes it. Keeping it costs nothing if the owner wants a hand-made workspace there.
- Don't persist anything under `/tmp` or `$TMPDIR`.
- Don't set `OMNIGENT_DISABLE_KEYRING` by default. Both backends end up on persisted storage on itera.
  - Document the split-store gotcha: a secret saved over SSH (file) is invisible from the desktop (keyring), and the reverse is also true.
  - The fix is to run `omni setup` in the session you use, or set `OMNIGENT_DISABLE_KEYRING=1` everywhere for one consistent store.
- A non-itera tmpfs host that doesn't persist `.local/share` will lose keyring-stored secrets. That's for the host to persist (`.local/share/keyrings`), not the module, so document it next to `persistedHomePaths`.

## Not checked

- No runtime trace (strace or a VM run). This inventory comes from reading the source. The VM test in `checks` could confirm it by listing `$HOME` after a session.
- Paths written by harness CLIs themselves are out of scope beyond the table above.
