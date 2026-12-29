# PROTOTYPE findings: impermanence VM check (issue #7)

Throwaway. `module.nix` (stub `programs.omnigent.{enable,package,persistedHomePaths}` plus sessionVariables) and
`impermanence-test.nix`, wired as `checks.x86_64-linux.impermanence` in `flake.nix`.
Run it with `nix build ./prototype#checks.x86_64-linux.impermanence -L`.
Environment: x86_64-linux with KVM, nixos-unstable (kernel 6.18 in the guest), omnigent 0.27.0, impermanence `2d2055b`, 2026-12-29.

## Verdict

Yes. One `pkgs.testers.runNixOSTest` proves it. It **passes** in about 51 s of test script (53 s wall, with the closure already built) and passes again under `--rebuild`.
A mutation run with `users.alice.directories = [ ]` **fails** as it should, so the test is not vacuous.

## Test shape

- The wipe simulation is copied from impermanence's own `checks` in its `flake.nix`. `virtualisation.fileSystems."/"` and `."/home"` are forced to `tmpfs` (`neededForBoot`). The VM's qcow2 disk (`/dev/vda`, ext4) is mounted at `/persist` (`neededForBoot`). `machine.reboot()` (ctrl-alt-del) then gives a real wipe, because the tmpfs mounts are gone and only `/persist` and the 9p/virtiofs `/nix/store` remain.
- `imports = [ self.nixosModules.default impermanence.nixosModules.default ]`. Only plain impermanence is used, not itera.
- `environment.persistence."/persist".users.alice.directories = config.programs.omnigent.persistedHomePaths;` The test also persists `/var/lib/nixos` so the uid stays stable, as impermanence's test does.
- The script runs every command as `su - alice -c …`. It uses a login shell so PAM `sessionVariables` apply, as they do on a real host.

## Pass criteria (all asserted)

1. Before the reboot, `/` is tmpfs and the login shell has `OMNIGENT_NO_UPDATE_CHECK=1` and `DO_NOT_TRACK=1`.
2. `omnigent start --no-open --non-interactive` brings up `http://127.0.0.1:6767/health`. The test writes `~/omnigent-projects/demo/f`, then runs `omnigent stop`.
3. It snapshots state: `host_id` from `~/.omnigent/config.yaml`, plus `hex(host_id), created_at` from the `hosts` table and `alembic_version` from `chat.db`.
4. After the reboot:
   - `~/not-persisted` is gone.
   - `/persist/home/alice/.omnigent/chat.db` exists.
   - The snapshot is byte-identical.
   - `~/omnigent-projects/demo/f` is intact.
5. After a second `omnigent start`, `/health` is OK and the snapshot is **still identical**. The host reuses its identity, so no new host row is created and no migration drift occurs.

## Gotchas / surprises

- **There is no `runners/runner_id` file in 0.27.** The durable identity is `host.host_id` in `~/.omnigent/config.yaml` (written on first start, along with `host.name` = hostname) and the matching row in `chat.db`'s `hosts` table (column `host_id` BLOB, not `id`). `runner_id` exists only as a column in `omnigent_conversation_metadata`.
- After `omnigent stop`, `chat.db-wal` and `chat.db-shm` remain, so the WAL is not checkpointed on stop. Persisting the directory (not just `chat.db`) is therefore required, and that is what `persistedHomePaths` already does. Never persist the individual `chat.db` file.
- Impermanence creates the missing `/persist/home/alice/.omnigent` with mode **0755** (its default). omnigent's own dir is also 0755, so nothing changes, and `secrets.json` is 0600 by itself.
- No user lingering, user unit, DynamicUser or `systemd --user` was needed. `omni` daemonises from a plain `su -` session and survives until `omnigent stop` (consistent with #4).
- **Network:** the test VM has no internet. The start succeeded and nothing hung: with `OMNIGENT_NO_UPDATE_CHECK=1` and `DO_NOT_TRACK=1` set, no update check or telemetry blocked startup. tiktoken was never triggered (no chat turn ran).
- Mount ordering: the `/persist` disk must be `neededForBoot = true`. Impermanence's activation (in initrd here, `initrd-nixos-activation`) creates the source dirs on first boot. It logs "Source directory … does not exist" warnings, and those are expected.
- Passing a bare int `timeout=` to `wait_until_succeeds` is deprecated in the current test driver, so the test uses the default timeout.
- Quoting: wrap commands with `shlex.quote` for `su -c`. Nested escaped quotes in a Nix `''` string break the driver's type check.
- Locally (not in the VM), a scratch-HOME `omnigent start` also left a `~/.claude` tree. It did not appear in the VM. This was not investigated; it may come from the host environment rather than omnigent.

## Not checked

- A real chat turn (which needs a harness and network), keyring/SecretService in the VM, the graphical session or display-manager PAM path, a 26.11 build, and `nix flake check` on the whole flake (only this check was built).
