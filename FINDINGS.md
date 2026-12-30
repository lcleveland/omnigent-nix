# How should a NixOS service start omnigent?

Research for [#26](https://github.com/lcleveland/omnigent-nix/issues/26) (map #13).

Sources:
- omnigent 0.27.0 from this flake's venv,
  `/nix/store/w7q9853fld8bz85j70kh1haqay239w9l-omnigent-env/lib/python3.13/site-packages/omnigent`.
  Paths below are relative to that directory.
- nixpkgs at the flake.lock rev `c4761e97a7a1219b83355ea42658cecc5f6d9b40`, cited as `nixpkgs:<path>:<line>`.
- Prior research on `research/host-daemon-lifecycle` (#4). This file builds on it and does
  not repeat it.

No omnigent command was run. Nothing here was tested on a running unit.

## Answer

- **Run `omni host-service-entry --local` from the flake wrapper**, as a
  `systemd.user.services` unit. This is the same entry point upstream's `host enable` unit
  uses. It runs the **foreground** host, which starts the local server and stays attached,
  so `Type=simple` is correct.
- **Set `path` explicitly.** A NixOS user unit's `PATH` is only coreutils, findutils,
  grep, sed and systemd. It does not include `/run/current-system/sw/bin`, so without
  `path` no harness would be found.
- **A rebuild restarts it.** On this nixpkgs, `switch-to-configuration` restarts changed
  user units for every running user manager, honouring `restartIfChanged`.
- **At login by default. At boot needs `users.users.<n>.linger = true`.** With linger, a
  keyring-stored API key may be unreadable until the user logs in.
- **Interaction with a hand-run `omni` is safe in one direction only.** The CLI reuses the
  service daemon. The service cannot start while a CLI-spawned daemon is alive, and it
  retries every 10 s until that daemon dies.

## 1. What to run, and its process model

- `omni start` is the wrong thing. It is `_run_background_host` (`cli.py:5778-5836`), which
  spawns a detached daemon with `start_new_session=True` and returns. Under systemd that
  needs `Type=forking` and a PID file, and the daemon it spawns is CLI-owned. CLI-owned
  daemons get "self-healed" (torn down and respawned) by later `omni` commands
  (`cli.py:3365-3377`).
- `omni host-service-entry` is a hidden command (`cli.py:12565-12578`). It calls
  `service_entry.run` (`host/service_entry.py:41-69`), which runs
  `omnigent host --server "" --non-interactive` in the foreground.
  - The foreground host starts or reuses the local server (`cli.py:11288-11292`,
    `host/local_server.py:1025`). It then claims the daemon record with `log_path=None`
    (`cli.py:11293-11298`) and blocks in `run_host_process` (`cli.py:11339-11344`).
  - `--non-interactive` stops it opening a browser (`cli.py:10928`).
  - **Readiness:** there is no sd_notify. `Type=simple` reports the unit as started as soon
    as the process forks. That is what upstream uses (`host/service.py:171`).
  - **Stop:** SIGTERM is handled and re-raised with its default action
    (`host/crash_reporting.py:52`, `:286-320`), so systemd sees a clean signal death. A
    permanent auth or config failure (exit code 78, `host/__init__.py:8`) is mapped to
    exit 0 (`host/service_entry.py:65-68`), so it does not restart-loop.
  - **The local server dies with the unit.** It is spawned by the host, so it sits in the
    unit's cgroup. The default `KillMode=control-group` kills it on stop. This is
    inferred from systemd semantics and not traced at runtime.
- `--local` hard-codes local mode. Upstream's enable instead resolves `server:` from config
  at enable time (`cli.py:12499-12501`, `host/service.py:97-103`). v1 is local-only (map #1), so
  `--local` is right.
- The handoff's removal shim must **keep** `host-service-entry`. It is not on the removal
  list (map #13 handoff). `host enable`/`disable` are removed, and this option replaces them.

## 2. Upstream's `host enable` unit, and what changes for Nix

Upstream renders the unit in `host/service.py:155-186`:

```
[Unit]  Description=Omnigent host; Wants/After=network-online.target
[Service] Type=simple; Environment=<one line per allowlisted var>;
  ExecStart=<wrapper> host-service-entry --local   (or sys.executable -P -m omnigent.host.service_entry --local)
  Restart=on-failure; RestartPreventExitStatus=78 143; RestartSec=10s
[Install] WantedBy=default.target
```

- **ExecStart** is `$OMNIGENT_WRAPPER_COMMAND` resolved through `realpath`, otherwise
  `sys.executable` (`host/service.py:68-103`). Both are frozen `/nix/store` paths.
  - Nix change: `${finalPackage}/bin/omni host-service-entry --local`. Use the wrapper, not
    the venv python, so the wrapper's `PATH` prefix (tmux, git, uv, bubblewrap) and its
    `--set-default` env (`flake.nix`) apply.
  - The store path is regenerated each generation, so a GC can't leave it dangling.
- **Environment** is a snapshot of the CLI's allowlisted environment at enable time,
  `PATH` included (`cli.py:12516`, `cli.py:4090-4196`).
  - Nix change: declare it instead. Use the same attrset the module already puts in
    `environment.sessionVariables`: `OMNIGENT_FEATURES`, and from the handoff
    `OMNIGENT_OPENCODE_SKIP_VERSION_CHECK` and `OMNIGENT_RUNNER_ENV_PASSTHROUGH`.
  - It must match: the local server's config signature includes the feature set and the
    package version (`host/local_server.py:214-260`). A shell whose env differs from the
    service's makes the CLI respawn the server under itself.
- **PATH.** A NixOS service's `PATH` is `makeBinPath config.path`
  (`nixpkgs:nixos/lib/systemd-lib.nix:650-652`). `systemd.defaultPath` (coreutils,
  findutils, gnugrep, gnused, systemd; `nixpkgs:nixos/modules/system/boot/systemd.nix:752-758`)
  is appended (`nixpkgs:nixos/lib/systemd-lib.nix:702`).
  - That `Environment=PATH=` overrides the user manager's own PATH. On the owner's machine
    that PATH does contain `/run/current-system/sw/bin` (`systemctl --user show-environment`).
  - So harness binaries in `environment.systemPackages` are invisible unless the unit adds
    `path = [ "/run/wrappers" "/etc/profiles/per-user/%u" "/run/current-system/sw" ]`.
  - Strings are fine there. `Environment=` is rendered with `toJSON` and no `%` escaping
    (`nixpkgs:nixos/lib/systemd-lib.nix:780`), so systemd expands `%u`. The same trick is
    used at `nixpkgs:nixos/modules/programs/wayland/hyprland.nix:105`.
  - Use the `/run/current-system/sw` **symlink**, not `config.system.path`. A harness toggle
    then reaches the running daemon in about 3 s with no restart (#16). It also leaves the
    unit text unchanged, so a toggle doesn't restart it.
- `Wants/After=network-online.target` is a system target. The user manager does not see it,
  so drop it.

## 3. User unit or system unit, login or boot, rebuilds

- **A user unit, not a system unit with `User=`.**
  - omnigent stores provider keys through `keyring`, which on an itera desktop is
    gnome-keyring over the session D-Bus. It falls back to `~/.omnigent/secrets.json` only
    when keyring raises (`onboarding/secrets.py:169-222`; `research/state-and-keyring-audit`
    items 5-8).
  - A system unit has no `DBUS_SESSION_BUS_ADDRESS` or `XDG_RUNTIME_DIR`. The opencode
    `TMPDIR` wrapper keys on `XDG_RUNTIME_DIR` (map #13 handoff).
  - It is also the shape upstream chose (`host/service.py:56-62`).
- **Which users.** `systemd.user.services` lands in `/etc/systemd/user` for every user. Gate
  it with `unitConfig.ConditionUser = map (u: "|${u}") cfg.service.users`. The `|` makes
  the conditions OR together (`research/host-daemon-lifecycle` §4).
- **At login vs at boot.**
  - `wantedBy = [ "default.target" ]` starts it when the user's manager starts, which is at
    first login.
  - For boot, the module can set `users.users.<n>.linger = true`
    (`nixpkgs:nixos/modules/config/users-groups.nix:455-470`). The declarative
    `linger-users` service applies it (`:905-942`; `users.manageLingering` defaults to
    true, `:717`). The owner currently has `Linger=no`.
  - Boot-start caveats:
    - gnome-keyring is locked until login. A key stored there reads as a keyring error,
      and with no file entry that raises (`onboarding/secrets.py:206-221`). Sessions that
      need such a key fail until login.
    - Any impermanence bind of `~/.omnigent` must be mounted before `user@<uid>` starts.
      itera's system-level binds are, but this was not checked.
- **Rebuilds restart it.**
  - `switch-to-configuration-ng` runs a per-user switch (`do_user_switch`,
    `nixpkgs:pkgs/by-name/sw/switch-to-configuration-ng/src/main.rs:1373`). It collects
    changed units with the same `X-RestartIfChanged`/`X-StopIfChanged` logic as system
    units (`:738-746`, `:993`) and restarts them (`:1607-1618`).
  - So the default `restartIfChanged = true` restarts the service when its unit text
    changes: a new package or new env. Harness toggles don't change it (see `path` above).
  - A restart kills in-flight agent turns, because runners die with the daemon
    (`cli.py:5860-5862`). Upstream's `host enable` waits for running turns first
    (`cli.py:12524-12533`); a rebuild does not.
  - Not restarting is worse: the CLI's version signature would respawn the server under
    the user's shell while the old service daemon stays up.
  - This needs the user's manager to be running: the user is logged in or lingering.
- **Name it `omnigent.service`, not `omnigent-host.service`.** A leftover upstream
  `~/.config/systemd/user/omnigent-host.service` would shadow `/etc` (#4 §3). The owner has
  none today: `~/.config/systemd/user` holds only home-manager-style symlinks for other
  services.

## 4. A hand-run `omni` next to the service

- **The service runs first (the normal case):** safe.
  - The CLI finds the live record and reuses a foreground (`log_path=None`) daemon as-is.
    It never kills it (`cli.py:3359-3363`).
  - `omni start` also takes `_ensure_host_daemon` → reuse.
  - There is no double spawn.
- **A CLI daemon runs first:** the service fails to claim the record
  (`cli.py:3776-3790`, `cli.py:3732-3745`). `service_entry` only waits for a sibling in
  remote mode (`host/service_entry.py:51-52`). It exits 1, and `Restart=on-failure`
  retries every 10 s until the CLI daemon dies. That is harmless but noisy.
  - Most likely trigger: `omni stop` (SIGTERM → the service stays stopped, 143), then any
    `omni` command spawns a CLI daemon.
  - Until the next login or a `systemctl --user restart omnigent`, the CLI owns the host.
    This is acceptable. A fix would be an `ExecStartPre` that stops the CLI daemon, but
    that kills its turns, so I don't recommend one.
- **`omni stop` stops the service's daemon too.** It stops every record in the registry
  (`cli.py:5838-5880`). systemd does not restart it after a SIGTERM death.

## Recommended module shape

```nix
options.programs.omnigent.service = {
  enable = lib.mkEnableOption "the omnigent host as a systemd user service";
  users = lib.mkOption { type = lib.types.listOf lib.types.str; };  # required, non-empty
  startAtBoot = lib.mkEnableOption "lingering for service.users, so it starts at boot";
};

config = lib.mkIf (cfg.enable && cfg.service.enable) {
  systemd.user.services.omnigent = {
    description = "Omnigent host";
    wantedBy = [ "default.target" ];
    unitConfig.ConditionUser = map (u: "|${u}") cfg.service.users;
    path = [ "/run/wrappers" "/etc/profiles/per-user/%u" "/run/current-system/sw" ];
    environment = env;  # the same attrset as environment.sessionVariables
    serviceConfig = {
      ExecStart = "${finalPackage}/bin/omni host-service-entry --local";
      Restart = "on-failure";
      RestartSec = "10s";
      RestartPreventExitStatus = "78 143";
    };
  };
  users.users = lib.mkIf cfg.service.startAtBoot
    (lib.genAttrs cfg.service.users (_: { linger = true; }));
};
```

Add a check in the existing `package-surface` style: `omni host-service-entry --help`
still exits 0 after the removal shim.

## The owner's decisions

1. **At login or at boot.** Boot (linger) means keyring-stored keys fail until login. Login
   is the default above, and boot is the opt-in `startAtBoot`.
2. **Which users.** A required `users` list, or every non-system user via
   `ConditionUser=!@system`. The draft above requires a list.
3. **Restart on rebuild.** The default above restarts, which kills in-flight turns. The
   alternative, `restartIfChanged = false`, leaves the daemon on old code after an update.

## Not verified

- No unit was run. The cgroup kill of the local server, the 10 s conflict loop and the
  `%u` expansion are read from code and docs.
- Whether PAM `sessionVariables` reach the user manager. The draft sets `environment` on
  the unit instead, so this doesn't matter.
- The impermanence mount ordering against `user@.service` when lingering.
