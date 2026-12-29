# One-PR bump automation

Research for [#6](https://github.com/lcleveland/omnigent-nix/issues/6). The build is
settled by [#2](https://github.com/lcleveland/omnigent-nix/issues/2): uv2nix on our own
`pyproject.toml` (`omnigent==X`) and `uv.lock`, PyPI wheel, python313. Prototype files are
on branch `prototype/uv2nix-closure` under `prototype/`.

## Answer

- **A bump touches two files: the pin line in `pyproject.toml` and `uv.lock`.** No Nix
  hash needs recomputing, because uv2nix takes every artifact hash from `uv.lock`.
  Verified locally (section 1).
- **Renovate does that natively.** Its `pep621` manager updates the pin and then runs
  `uv lock --upgrade-package omnigent` to rewrite `uv.lock`. No `postUpgradeTasks`, regex
  manager or extra workflow is needed. It skips pre-releases by default and never
  automerges unless told to.
- **Recommendation:** the Mend-hosted Renovate GitHub App plus a five-line
  `renovate.json` limited to `pep621`. CI must run `uv lock --check`, because **a stale
  `uv.lock` builds without error and silently ships the old version** (section 1).
- **Second step (itera.personal):** it has no `.github/`, no CI and no Renovate. Its
  inputs are bumped by hand (`flake.lock: <input> to <rev>` commits), and `itera update`
  on a host only `--refresh`es the remote flake without touching its lock. After merging
  here, the owner runs `nix flake update omnigent-nix` in itera.personal, pushes, and then
  runs `itera update` on each host.

## 1. What a bump must change (verified)

In a scratch copy of the prototype (`flake.nix`, `flake.lock`, `pyproject.toml`,
`uv.lock` from `prototype/uv2nix-closure`):

1. Change the pin from `omnigent==0.27.0` to `omnigent==0.26.0`, a downgrade standing in
   for a bump, and run
   `nix shell nixpkgs#uv nixpkgs#python313 -c uv lock --upgrade-package omnigent --python-preference only-system`.
   uv reports `Updated omnigent v0.27.0 -> v0.26.0`, `omnigent-client ...`,
   `omnigent-ui-sdk ...`. The sibling packages follow because omnigent pins them exactly
   (`omnigent-client==0.27.0` and `omnigent-ui-sdk==0.27.0` in its `requires_dist`,
   https://pypi.org/pypi/omnigent/0.27.0/json).
2. `nix build` with no other change builds `omnigent-0.26.0`, and `omni --version` prints
   `omnigent 0.26.0`. So the diff is the pin line plus `uv.lock`.
3. **Stale-lock trap:** keep the pin at `0.26.0` but restore the 0.27.0 `uv.lock`. Then
   `nix build` succeeds and `omni --version` prints **0.27.0**: uv2nix builds whatever the
   lock says. `uv lock --check` catches it and exits 1 with
   `Requirements for omnigent-env==0 changed from omnigent==0.27 to omnigent==0.26`. So
   CI needs a `uv lock --check` step (or a test that compares `omni --version` with the
   pin). Otherwise a PR whose lock didn't regenerate passes green.

## 2. Renovate

- **Native uv lock support.** The pep621 manager matches `pyproject.toml` by default
  (https://docs.renovatebot.com/modules/manager/pep621/). Its uv processor looks for a
  sibling `uv.lock`, returns nothing if there isn't one, and for a dependency update runs
  `uv lock --upgrade-package <dep>` (`lock file maintenance` runs `uv lock --upgrade`
  instead). The Python constraint comes from `requires-python`, and the uv version comes
  from `tool.uv.required-version`
  (https://github.com/renovatebot/renovate/blob/main/lib/modules/manager/pep621/processors/uv.ts).
  uv's own docs agree: "Renovate will update both the `pyproject.toml` and `uv.lock`
  files" (https://docs.astral.sh/uv/guides/integration/renovate/).
- **postUpgradeTasks isn't needed, and is restricted anyway.** Upstream says
  "Post-upgrade tasks are blocked by default for security reasons", and commands must
  match the global-only `allowedCommands`. "In Mend-hosted Renovate apps, commands remain
  blocked by default"
  (https://docs.renovatebot.com/configuration-options/#postupgradetasks). The hosted app
  allows "a limited set of approved `postUpgradeTasks` commands" that "are not documented"
  (https://docs.renovatebot.com/mend-hosted/hosted-apps-config/). So a regex manager plus
  a `nix`/`uv` post-upgrade task on the hosted app would be fragile. With uv2nix it's also
  unnecessary.
- **Final releases only.** `ignoreUnstable` is on by default and skips pre-release
  versions (https://docs.renovatebot.com/configuration-options/#ignoreunstable). pep440
  `isStable` is `!is_prerelease`
  (https://github.com/renovatebot/renovate/blob/main/lib/modules/versioning/pep440/index.ts).
  PEP 440 counts developmental releases as pre-releases ("Pre-releases of any kind,
  including developmental releases"; https://peps.python.org/pep-0440/#handling-of-pre-releases).
  On 2026-12-29 PyPI lists finals plus `0.21.0rc2` and `0.23.0rc1`, and no `.dev`
  (https://pypi.org/pypi/omnigent/json). All of these are skipped.
- **Never automerges.** `automerge` defaults to `false`
  (https://docs.renovatebot.com/configuration-options/#automerge), which fits the map's
  ruling.
- **CI runs on its PRs.** The app pushes with a GitHub App installation token, and GitHub
  only suppresses workflow runs for events made with `GITHUB_TOKEN`
  (https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/trigger-a-workflow).
- **Renovate's nix manager doesn't help here.** It only updates `flake.lock` inputs
  (git-refs), and it's beta and off by default
  (https://docs.renovatebot.com/modules/manager/nix/).
- **Unverified:** whether the hosted app can install Python 3.13 and uv for the artifact
  step. The docs page for the hosted app says nothing about tool installation. If the app
  can't, Renovate comments on the PR that the artifact update failed, the lock stays
  stale, and the `uv lock --check` CI step fails it. Then the runbook's manual step fixes
  it. Check this on the first Renovate PR.

## 3. Alternatives

- **Scheduled GitHub workflow** (cron → `uv lock --upgrade-package omnigent` + `nix build`
  → `peter-evans/create-pull-request` or `gh pr create`). It needs its own "newest final
  release" lookup, about 30 lines of YAML, and a PAT or GitHub App secret. Without one,
  "Pull requests created by the action using the default `GITHUB_TOKEN` cannot trigger
  other workflows"
  (https://github.com/peter-evans/create-pull-request/blob/main/docs/concepts-guidelines.md).
  `DeterminateSystems/update-flake-lock` has the same limit and only updates `flake.lock`
  (https://github.com/DeterminateSystems/update-flake-lock). It's more code and a secret
  to rotate, for the same PR Renovate opens.
- **nix-update.** It updates versions and source or vendor hashes in Nix files, and it
  generates only `Cargo.lock` and `package-lock.json`. It has no uv or `pyproject.toml`
  support (https://github.com/Mic92/nix-update). Here there's no Nix version line and no
  Nix hash to change, so it has nothing to do.
- **Local `apps.update`.** This would be a `writeShellApplication` that sets the pin and
  runs `uv lock`. It works, but it's the same two commands as the runbook below, and
  nothing tells the owner a release happened. Don't build it. The runbook's manual step
  covers the same need.

## 4. Recommended design

1. Install the Mend Renovate GitHub App on `lcleveland/omnigent-nix` only.
2. Add `renovate.json` at the repo root:

   ```json
   {
     "$schema": "https://docs.renovatebot.com/renovate-schema.json",
     "enabledManagers": ["pep621"]
   }
   ```

   `enabledManagers` keeps Renovate from opening PRs for Actions or `flake.lock`. Defaults
   already give no automerge and no pre-releases.
3. CI (spec'd elsewhere) on `pull_request` runs `uv lock --check` and `nix build` /
   `nix flake check`.

## 5. Bump runbook

1. A Renovate PR "Update dependency omnigent to vX" appears. Its diff should be the pin
   line plus `uv.lock`, with `omnigent`, `omnigent-client` and `omnigent-ui-sdk` all at X.
2. If `uv.lock` is missing from the diff, or CI's `uv lock --check` fails, check out the
   branch, run
   `nix shell nixpkgs#uv nixpkgs#python313 -c uv lock --upgrade-package omnigent --python-preference only-system`,
   commit and push.
3. Read upstream's release notes for `[Breaking]` packaging changes. Wait for green CI and
   merge by hand.
4. In an itera.personal checkout:
   `nix flake update omnigent-nix && git commit -am "flake.lock: omnigent-nix to <rev> (omnigent X)" && git push`.
5. On each host: `itera update`, which `--refresh`es `github:lcleveland/itera.personal`
   (`itera/modules/nixos/core/update.nix`), then `omni --version`.

Manual bump without Renovate: edit the pin, then follow step 2 onward.

## Not checked

- A real Renovate run. Whether the hosted app installs Python 3.13 and uv is unverified
  (section 2).
- itera.personal doesn't have an `omnigent-nix` input yet. Step 4 assumes it gets one
  named `omnigent-nix`.
