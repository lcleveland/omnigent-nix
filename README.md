# omnigent-nix

[omnigent](https://github.com/omnigent-ai/omnigent) packaged for NixOS (x86_64-linux), built
from the PyPI release with uv2nix and working on tmpfs-root impermanence hosts such as
[itera](https://github.com/lcleveland/itera). omnigent is alpha and breaks weekly, so this flake
pins exactly one tested release; the version is the `omnigent==X` line in `pyproject.toml`.

## Use

```nix
{
  inputs.omnigent-nix = {
    url = "github:lcleveland/omnigent-nix";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # in a NixOS configuration:
  imports = [ inputs.omnigent-nix.nixosModules.default ];
  programs.omnigent.enable = true;
}
```

Run `omni`; it starts its own host daemon and local server (http://127.0.0.1:6767) and
`omni stop` stops them. There is no systemd unit, and don't run `omni host enable`: the unit it
writes points at a store path that breaks after an update and garbage collection.

Outputs: `packages.x86_64-linux.default`, `overlays.default` (`pkgs.omnigent`),
`nixosModules.default`, `checks`, `formatter`.

## Options

- `programs.omnigent.package`: the omnigent build (defaults to this flake's).
- `programs.omnigent.features`: `OMNIGENT_FEATURES` names, e.g. `[ "factory" "-claude_osc_status" ]`.
  They are validated against the packaged release when you rebuild, so a flag an update removed
  fails `nixos-rebuild` instead of omnigent's startup. Changes apply after you log in again.
  Exporting `OMNIGENT_FEATURES` by hand overrides this and restarts the daemon.
- `programs.omnigent.persistedHomePaths` (read-only): `[ ".omnigent" "omnigent-projects" ]`.

The `omni`/`omnigent` wrappers default the update check and telemetry to off
(`OMNIGENT_NO_UPDATE_CHECK=1`, `DO_NOT_TRACK=1`, only for omnigent; export them to override).
`omni upgrade` refuses on this install; update by bumping the flake. A running daemon keeps the
flags and `PATH` it started with until `omni stop`. tiktoken caches its encoding in `/tmp`, so
on a tmpfs root it is downloaded again after each reboot (first use offline fails); don't point
`TIKTOKEN_CACHE_DIR` into the Nix store.

## Impermanence

All durable omnigent state lives in `~/.omnigent` (persist the whole directory: `chat.db` keeps
WAL files beside it); new web-UI projects go in `~/omnigent-projects`. Wire the list into your
persistence, for example on itera:

```nix
itera.impermanence.users.<name>.directories = config.programs.omnigent.persistedHomePaths;
```

(Not `itera.impermanence.homes.directories = ...`: that replaces itera's curated home list.)

or with plain nix-community/impermanence:

```nix
environment.persistence."/persist".users.<name>.directories = config.programs.omnigent.persistedHomePaths;
```

Don't also list `.omnigent` yourself: impermanence fails on duplicate paths. This flake does not
persist harness state (`~/.claude`, `~/.codex`, ...): that belongs to those tools. itera already
persists `~/.claude`; add `.codex` yourself if you use codex.

Secrets: with a secret service running (itera enables gnome-keyring, persisted under
`~/.local/share`) provider keys go to the keyring; without one, to `~/.omnigent/secrets.json`.
While the keyring is reachable omnigent ignores that file, so a key saved over SSH is not seen
from the desktop and the reverse.

## Harnesses

omnigent finds harness CLIs (claude, codex, opencode, pi, `cursor-agent`, ...) only on `PATH`;
install them in your user or system profile. The `OMNIGENT_*_PATH` variables don't make a
harness show as available. opencode must be 2.0.x (>= 2.0.18). A running daemon keeps the `PATH`
it started with until `omni stop`. The package puts nixpkgs tmux, git, uv and bubblewrap first
on `PATH` (tuios's tmux shim fails omnigent's tmux check). The SDK's bundled `claude` binary is
removed (it doesn't run on NixOS); use `claude-code` from nixpkgs.

## Updating

Renovate (pep621 manager) opens a PR for each final omnigent release, updating the pin and
`uv.lock`; nightlies are skipped and nothing auto-merges. Read the `[Breaking]` entries in the
[CHANGELOG](https://github.com/omnigent-ai/omnigent/blob/main/CHANGELOG.md), let CI pass, merge.
If the PR's lock is stale (CI's `uv lock --check` fails), relock:

```sh
nix shell nixpkgs#uv nixpkgs#python313 -c uv lock --upgrade-package omnigent --python-preference only-system
```

Then in your system flake (for lcleveland, itera.personal, which pulls from GitHub):
`nix flake update omnigent-nix`, push, and run `itera update` (or `nixos-rebuild`) on each host. A NixOS rollback does
not roll back `~/.omnigent/chat.db` (upstream migrates it on start); snapshot `/persist` first if
you may need to go back.
