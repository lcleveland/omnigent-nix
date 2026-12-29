# Who starts the host daemon?

Research for [#4](https://github.com/lcleveland/omnigent-nix/issues/4). Every claim cites
omnigent-ai/omnigent at tag `v0.27.0` (commit `243ad3ceda26e43f6de6c960dba7e2333c029199`)
unless stated otherwise. Paths are relative to that repo.

## Answer

- **`omni` spawns and manages the host daemon itself.** In local mode the daemon then
  starts the local server too. No systemd unit is needed for the v1 "local only" scope.
- **Upstream already ships an opt-in per-user systemd unit:** `omni host enable` writes
  `~/.config/systemd/user/omnigent-host.service`. Its `ExecStart` and environment are
  frozen at enable time, so they point into `/nix/store`. That makes it Nix-hostile.
- **A NixOS-provided unit would be redundant for v1, and it can conflict.** A foreground
  service host refuses to start while a CLI-spawned daemon holds the same target. It exits
  with code 1, and `Restart=on-failure` then retries it every 10s.
- **If a unit is ever added,** limit it to the listed users with repeated
  `ConditionUser=|<name>` lines on a `systemd.user.services` unit. The `|` prefix makes
  those conditions OR together.

## 1. `omni` auto-spawns the daemon on demand

- The daemon entry module says it is "Spawned by `_ensure_host_daemon` in `cli.py` when
  `run` / `claude` / `codex` register this machine as a host" (`omnigent/host/_daemon_entry.py:1-12`).
- `_ensure_backend` (`omnigent/cli.py:4405`) calls `_ensure_host_daemon(None)` in local
  mode (`omnigent/cli.py:4466`). Session creation calls it (`omnigent/cli.py:8923`), and
  so does native-terminal harness dispatch, i.e. `omni claude`/`omni codex` (`omnigent/cli.py:9498`).
- `omni start` and `omni host --background` take the same path through
  `_run_background_host` (`omnigent/cli.py:5778-5836`, `omnigent/cli.py:10993`).
- `_ensure_host_daemon` (`omnigent/cli.py:3967-4067`) reuses a live, healthy daemon.
  Otherwise it runs `sys.executable -P -m omnigent.host._daemon_entry --local`
  (`omnigent/cli.py:4018`) through `subprocess.Popen` with `start_new_session=True`
  (`omnigent/cli.py:3517-3551`, `omnigent/inner/_proc.py:126-141`). The daemon's
  stdout and stderr go to a log file.
- In `--local` mode the daemon starts or reuses the local server itself
  (`omnigent/host/_daemon_entry.py:139-147`). `local_server.py` describes that server as
  "detached, shared, and reused across invocations", and adds that "the daemon is the
  only process that starts the local server" (`omnigent/host/local_server.py:1-14`). The
  server is spawned in its own session too (`omnigent/host/local_server.py:1406`).

### The `~/.omnigent/daemons/` registry

- Records live at `<data-dir>/daemons/<sha256(target)[:16]>.json`
  (`omnigent/host/daemon_lifecycle.py:508-530`). `data-dir` defaults to `~/.omnigent`
  (`omnigent/process_logging.py:367-370`), and the target is `"local"` in local mode
  (`omnigent/host/daemon_lifecycle.py:81-92`).
- A daemon holds an exclusive `flock` on its record for its whole life. It exits on its
  own if the record is deleted or rewritten with another pid
  (`omnigent/host/daemon_lifecycle.py:1-17`).
- A second daemon for the same target exits right away: "Another host daemon already
  claimed target" (`omnigent/host/_daemon_entry.py:100-107`).
- Stopping: `omni stop` stops every daemon and the background server, and
  `omni host stop` stops only hosting (`omnigent/cli.py:5838-5860`).

### Self-healing applies only to CLI-spawned daemons

`_reuse_existing_daemon_record` (`omnigent/cli.py:3311-3378`) tears down and respawns a
background daemon in three cases: its server-config signature has drifted (for example
`OMNIGENT_AUTH_ENABLED` was flipped), its host identity changed, or its tunnel is dead.
A background daemon is one whose record has a `log_path`.

Foreground or service hosts (`log_path is None`) are never killed and are always reused
(`omnigent/cli.py:3328-3332`, `omnigent/cli.py:3359-3363`). A service-run host therefore
does **not** pick up config changes until the service restarts.

## 2. Upstream's own systemd user unit: `omni host enable`

- `omni host enable [--server URL]` "Install[s] and start[s] the host as a per-user system
  service" (`omnigent/cli.py:12471-12536`). `omni host disable` removes it
  (`omnigent/cli.py:12546-12562`). It was added in #5463 (`CHANGELOG.md:5532`).
- On Linux it writes `$XDG_CONFIG_HOME/systemd/user/omnigent-host.service` with mode 0600,
  then runs `systemctl --user daemon-reload` and `enable --now`
  (`omnigent/host/service.py:56-62`, `omnigent/host/service.py:189-201`,
  `omnigent/host/service.py:278-290`).
- The generated unit (`omnigent/host/service.py:155-186`):
  - `Type=simple`, `Restart=on-failure`, `RestartPreventExitStatus=78 143`,
    `RestartSec=10s`, `WantedBy=default.target`.
  - One `Environment=` line per variable in the CLI's allowlisted environment at enable
    time (`omnigent/cli.py:12516`, `omnigent/cli.py:4090-4170`). That includes `PATH` and
    `HOME` (`omnigent/host/connect.py:707-709`).
  - `ExecStart` is `sys.executable -P -m omnigent.host.service_entry --local`. If
    `OMNIGENT_WRAPPER_COMMAND` is set, it is that wrapper resolved to an absolute path
    through `realpath` of its directory instead (`omnigent/host/service.py:68-103`,
    `omnigent/cli_invocation.py:19`).
- `service_entry` runs the **foreground** `omnigent host --server "" --non-interactive`.
  It maps the fatal exit code 78 to 0, so systemd will not restart-loop on an auth or
  config failure (`omnigent/host/service_entry.py:41-69`, `omnigent/host/__init__.py:8`).
- The foreground host starts the local server itself and writes a record with
  `log_path=None` (`omnigent/cli.py:11280-11298`, `omnigent/cli.py:3660-3682`).

**Why this is Nix-hostile.** Under a Nix wrapper, `sys.executable` is a `/nix/store/...`
Python. The baked-in `PATH` also comes from the user's shell at enable time. Even the
`OMNIGENT_WRAPPER_COMMAND` route resolves `/run/current-system/sw/bin` to its store path
(`omnigent/host/service.py:86-94`). After a flake bump and a GC, the unit points at
deleted paths until the user runs `omni host enable` again. This is an inference from the
cited code and has not been tested on a NixOS host.

## 3. Would a NixOS unit be redundant or conflicting?

- **Redundant for v1.** The owner ruled v1 local only (map #1). In that mode `omni`
  starts the daemon and the local server the first time they are needed (section 1). A
  unit would only add "host available before the first `omni` command", for example so
  the web UI is reachable right after login.
- **It can conflict.** A foreground (service) host calls `_claim_foreground_daemon_record`
  (`omnigent/cli.py:11298`). That raises a `ClickException` when a live daemon already
  serves the target (`omnigent/cli.py:3776-3790`, `omnigent/cli.py:3732-3745`).
  `service_entry` returns that exit code, 1, so `Restart=on-failure` retries every 10s
  for as long as the CLI-spawned daemon lives. This is a race: an `omni` command running
  before the unit starts, or a unit restarted after `omni stop`, can trigger it.
- **The reverse direction is safe.** When the service host is up, the CLI finds its live
  record, reuses it, and never kills it (`omnigent/cli.py:3359-3363`).
- **`omni stop` and the unit:** the daemon dies from SIGTERM (exit status 143), which is in
  `RestartPreventExitStatus`, so systemd leaves it stopped. The next `omni` command then
  spawns a CLI-owned daemon instead.
- **Two definitions at once:** a module unit under `/etc/systemd/user` plus a user's own
  `omni host enable` unit in `~/.config/systemd/user` would share the name
  `omnigent-host.service`. The user's copy takes precedence (`systemd.unit(5)` unit
  search path). Our module should either use a different name or document that the two
  must not be combined.

## 4. Limiting a unit to listed users (if one is ever added)

- NixOS `systemd.user.services.<name>` installs a unit for **every** user's systemd
  instance. There is no per-user scoping, and no hjem or Home Manager module is allowed
  in this flake (map #1).
- `ConditionUser=` "may be used to check whether the service manager is running as the
  given user". A condition prefixed with `|` is a *triggering* condition, and "the unit
  will be started if at least one of the triggering conditions of the unit applies"
  (`systemd.unit(5)`, checked locally against systemd 262). So:

  ```nix
  systemd.user.services.omnigent-host.unitConfig.ConditionUser =
    map (u: "|${u}") cfg.users;
  ```

  The unit then stays inert, with its condition unmet, for every user not in the list.
- Point `ExecStart` at the stable `${cfg.package}/bin/omni host-service-entry --local`
  (`omnigent/cli.py:12565-12578`) rather than `omni host enable`. The unit is then
  rebuilt with each generation, and our wrapper supplies `PATH` and the env vars.

## Recommendation for #7

Ship **no** host unit in v1. `omni` auto-spawns the daemon and the local server
on demand, and the daemon registry plus `flock` already handle concurrency. Document
`omni start`/`omni stop`. Also document "do not use `omni host enable` on NixOS"
(store paths go stale after GC).

If a later version wants the host running at login, add an opt-in `systemd.user.services`
unit gated with `ConditionUser=|<user>`. Its `ExecStart` would run
`${package}/bin/omni host-service-entry --local`, and it would need a name other than
`omnigent-host.service`. The unit must be up before any `omni` command, or the exit-1
restart loop in section 3 appears.

## Not verified

- No runtime test on NixOS; the conflict loop and the GC breakage are read from code.
- Whether the local server outlives a daemon stopped by systemd
  (default `KillMode=control-group` should kill it; not traced in omnigent).
- `KillUserProcesses` behavior on logout for CLI-spawned daemons depends on host logind
  config (upstream systemd default is `yes`, per `logind.conf(5)`; NixOS may override).
