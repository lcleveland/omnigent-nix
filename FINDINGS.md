# Which omni commands don't work on NixOS? (#25)

Source: omnigent 0.27.0 venv built by this flake (`nix eval --raw .#omnigent.passthru.venv`),
paths below are relative to `lib/python3.13/site-packages/omnigent/`. The full command tree was
listed by walking `omnigent.cli.cli.commands` with click. Every top-level command and subcommand
was checked for self-update, uninstall, package installs, writes into the install prefix, service
installs and shell-rc edits.

## Commands to remove

| Command | What it does | Why it is broken on NixOS |
|---|---|---|
| `setup` | First-run onboarding (`cli.py:13697`) | Already ruled out: harness and Databricks CLI install prompts (`npm install -g`, `curl … \| sh` in `onboarding/setup.py:375,560`). Nix provides the harnesses. |
| `upgrade` and its alias `update` | Self-upgrade (`cli.py:6593`, alias registered at `cli.py:6876`) | `_read_installed_wheel_info()` finds no installer on the Nix venv (`detected_installer=None`). `_build_upgrade_suggestion` returns `runnable=False`, so the command always fails with "No automatic upgrade command is known … reinstall omnigent from your original source" (`cli.py:~6820`). `--nightly` builds a `uv tool install … git+…` command. `--check` runs but is redundant, because Renovate and the flake pin own upgrades. |
| `uninstall` | Runs `resources/scripts/uninstall_oss.sh` (`cli.py:6135-6215`) | `resolve_uninstall_ledger()` backfills a ledger (`install_ledger.py:599`). On the Nix venv that ledger wrongly claims a `uv tool` wheel at `~/.local/share/uv/tools` (confirmed by probe). The script then runs `uv tool uninstall omnigent` (`uninstall_oss.sh:641-666`, and `uv` is on our wrapper PATH), edits shell rc files (`:267-393`) and runs `systemctl --user disable` (`:244`). None of this can remove a Nix package. `state --purge` would delete `~/.omnigent`, the directory that impermanence persists. |
| `doctor` | Only does `--migrate-ledger`, which backfills the install ledger (`cli.py:6103-6132`) | The ledger exists only to feed `uninstall`, and on Nix its detection is wrong (see above). |
| `_internal write-ledger` (hidden) | Installer-script hook (`cli.py:5972-5985`) | Only called by upstream's install scripts. It writes an "installer" ledger that `uninstall` would trust. |
| `host enable` | Writes and enables a systemd user unit at `~/.config/systemd/user/` (`cli.py:12471`, `host/service.py:56-62,339-366`) | `ExecStart` is `sys.executable` (`host/service.py:103`), a pinned `/nix/store/…-omnigent-env/bin/python`. It goes stale on the next flake bump and breaks after GC, so the unit crash-loops (`Restart=on-failure`). Setting `OMNIGENT_WRAPPER_COMMAND` does not help: `_wrapper_command` realpaths the wrapper's directory into the store too (`:86-92`). The unit also bypasses our wrapper's PATH (tmux, git, bwrap), lives outside NixOS config, and is lost under impermanence unless persisted. The NixOS way is a module-declared unit, if one is ever wanted. |
| `host disable` | Removes what `host enable` wrote (`cli.py:12546`) | Has nothing to act on once `enable` is gone. |

`host-service-entry` (hidden) is the unit's `ExecStart` target. It is inert without `host enable`
and can stay; removing it gains nothing.

## Commands that work but contain broken code paths

Each of these is an install prompt inside a useful command. Removing the whole command is
wrong here, so neutralise the installer function instead. This overlaps the existing
"Neutralise omnigent's harness self-installers?" ruling and the #19 SDK-extras prototype.

1. **Harness CLI install prompt.** `omni run` with no harness configured drops into
   `_run_configure_harnesses_interactive` (`cli.py:1084`). When a harness CLI is missing or too
   old, `_prompt_install_harness` offers to install it (`cli_config.py:1496-1553`, also
   `:2224,2630,4021` for qwen, hermes and opencode). The install runs
   `npm install -g <pkg>` or a vendor `bash -c` script (`onboarding/harness_install.py:1231-1252,1354`),
   which fails on NixOS because the global npm prefix is in the store. The web UI's install
   button reaches the same installer server-side through the host daemon (`host/connect.py:3974`).
   Fix: make `try_install_harness_cli` return a failure that says
   "enable programs.omnigent.harnesses.<name>". The daemon runs in a separate Python process,
   so a CLI-only shim does not cover it. This one needs a wheel patch or a `sitecustomize`.
2. **SDK extras install (copilot, cursor, antigravity).** `extra_install_command` picks
   `uv pip install --python <store python> omnigent[<extra>]` because `uv` is on our PATH
   (`onboarding/extra_install.py:75-114`). That write into the read-only store always fails.
   It is reached from the config prompts (`cli_config.py:1652,1906`, copilot near `:3208`) and
   from the `omni copilot` / `omni cursor` error hint (`cli.py:16583`). Upstream already hides
   these two commands from `--help` while their SDK is missing (`cli.py:2050-2056`), but they
   stay runnable and only error. Under the owner rule, either build the extra into the venv
   (harness toggles, #13 / #19) or remove the `copilot` / `cursor` command when its extra is
   not built. The mechanism below takes a conditional list for that.
3. Minor, no action: every non-help invocation writes a fast backfill ledger into
   `~/.omnigent` (`cli.py:5962-5969`). It is harmless once `uninstall` and `doctor` are gone.

The remaining commands (`run`, `start`/`stop`, harness launchers, `config *`, `agent *`,
`session *`, `server *`, `host status/stop/stop-session/reset-id`, `extensions *`, `debug *`,
`sandbox *`, `integration slack *`, `import`, `login`, `diagnose`, `usage`, `resume`, `attach`)
only touch `~/.omnigent`, servers or remote APIs. Nothing in them writes the install prefix,
installs services or edits rc files.

## Mechanism: delete the click commands in an entry-point shim

| Option | Hides from `--help` | Covers `host enable` | Upstream churn | Fails loudly at build |
|---|---|---|---|---|
| (a) shell wrapper refusing argv[1] | no | no (argv[2]; flags can come first) | low | no |
| (b) `postInstall` patch deleting code from `cli.py` | yes | yes | high: 16k-line file released weekly, and deleting `upgrade` also breaks `cli.add_command(upgrade, name="update")` at `cli.py:6876` | only when the patch stops applying, which is noisy for unrelated reasons |
| (c) shim that `del`s from `Group.commands`, then calls `main()` | yes | yes | low: public click API, keyed on command names | yes: a missing name raises `KeyError` |

**Pick (c).** Replace the `makeWrapper ${venv}/bin/$bin` target with a script that has a
`#!${venv}/bin/python3.13` shebang. Install it as `libexec/omni`, add `libexec/omnigent` as a
symlink to it (click takes the prog name from `sys.argv[0]`), and keep the current makeWrapper
flags:

```python
import sys
from omnigent import cli as m

# KeyError here fails the build's --version check if upstream renames or drops one.
for group, names in ((m.cli, ("setup", "upgrade", "update", "uninstall", "doctor", "_internal")), (m.host, ("enable", "disable"))):
    for name in names:
        del group.commands[name]

sys.exit(m.main())
```

Prototyped against the 0.27.0 venv with a throwaway HOME:

- `omni --version` works.
- `omni --help` no longer lists `setup`, `upgrade`, `uninstall` or `doctor`.
- `omni upgrade` and `omni host enable` fail with click's "No such command" and exit 2.
- Adding a bogus name makes `--version` die with `KeyError`, so the existing `package-surface`
  check (`PATH= omni --version`) already fails the build on drift. One extra line,
  `! omni --help | grep -qwE 'setup|upgrade|uninstall|doctor'`, guards the help text.

`main()` routes unknown first words to `run` only through the static `_CLICK_SUBCOMMANDS`
frozenset (`cli.py:2286`), so removed names fall through to click's error. They do not turn into
`run uninstall`.

Do not use `sitecustomize` for this. It would load into every Python the venv runs, including
the host daemon, and the command removal only matters for the CLI. A `sitecustomize` (or a wheel
patch) is only warranted for the daemon-side harness installer in item 1 above.

Known gaps:
- The `host` group's own docstring still mentions `host enable/disable` in its examples. You can
  patch it with `m.host.help = …` if wanted.
- Not checked: the remote-sandbox bootstrap installers (`onboarding/sandboxes/*`). They install
  into remote sandboxes, not this machine.
