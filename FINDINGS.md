# Research #41: can the flake build omnigent's web UI from source?

Part of map #38. Answer: **yes.** nixpkgs' `fetchPnpmDeps` + `pnpmConfigHook` builds `web/` from
the `v0.27.0` tag in the Nix sandbox. The output is **byte-for-byte the bundle the 0.27.0 wheel
ships**, it rebuilds deterministically, and the build takes about 15 s once the dependencies are
fetched. Prototype: [`web-ui-prototype.nix`](web-ui-prototype.nix).

Sources: omnigent-ai/omnigent at tag `v0.27.0` (commit `243ad3ceda26e43f6de6c960dba7e2333c029199`,
2026-12-22), nixpkgs from this flake's lock (`pkgs/build-support/node/fetch-pnpm-deps/`), and this
repo's `flake.nix`. All measurements are from builds on the owner's x86_64-linux host (32 cores)
on 2026-12-29.

## 1. Is the source fetchable at the pinned version?

Yes. Tag `v0.27.0` exists and its GitHub tarball holds the whole monorepo, `web/` included:
`fetchFromGitHub { owner = "omnigent-ai"; repo = "omnigent"; tag = "v0.27.0"; hash = "sha256-obF7coSA137GovA86ai7rMkEGYDzccyBUW5+rK/KKk8="; }`.
Unpacked it is **222 MiB** (the full repo, not just `web/`). The generated protobuf code the UI
imports (`web/src/gen/`) is committed, so the build doesn't need `buf`.

## 2. What does it build with?

| What | Value | Source |
|---|---|---|
| Package manager | pnpm **11.15.1**, `packageManager` field | root `package.json` |
| Workspace | pnpm workspace rooted at the repo root; `web` is one member | `pnpm-workspace.yaml` |
| Lockfile | `pnpm-lock.yaml` at the repo root, `lockfileVersion: '9.0'`, 21,160 lines | `pnpm-lock.yaml` |
| Patched deps | 4 `patchedDependencies` in root `patches/` (@pierre/diffs, @radix-ui/react-hover-card, @tiptap/react, streamdown) | `pnpm-workspace.yaml` |
| Node | **22.13 or newer** (pnpm 11.15.1's floor); CI uses Node 22 | `setup.py` `_require_supported_node`, `.github/actions/setup-pnpm/action.yml` (`node-version` default `"22"`) |
| Install | `pnpm install --frozen-lockfile --filter web` (from the repo root) | `setup.py` `_build_web_ui`, `.github/workflows/release-omnigent.yml` lines 86-88 |
| Build | `pnpm --filter web run build`, i.e. `vite build` (Vite 8.1.7 from the catalog) | `web/package.json`, `pnpm-workspace.yaml` catalog |
| Output | Vite `outDir` = `../omnigent/server/static/web-ui`, `emptyOutDir: true` | `web/vite.config.ts` `build` block |
| Wheel inclusion | `"omnigent.server" = ["static/web-ui/**/*", ...]` package data; release CI asserts `index.html` is in the wheel | `pyproject.toml` line 525, `release-omnigent.yml` lines 141-156 |

The release workflow builds the UI first, then runs `uv build`, so the wheel on PyPI carries the
built `web-ui/` directory (that's what this flake installs via uv2nix today).

## 3. Can nixpkgs build it reproducibly?

Yes, with `fetchPnpmDeps` (fixed-output fetch of the pnpm store) plus `pnpmConfigHook` (offline
`pnpm install --frozen-lockfile` from that store). `buildNpmPackage` doesn't apply: it needs an
npm `package-lock.json`, and this is a pnpm lockfile.

Versions in this flake's nixpkgs: `pnpm_11` = **11.29.1**, `nodejs_22` = **22.24.0**, `pnpm`
(default) = 12.9.0. The prototype uses `pnpm_11` + `nodejs_22` to stay on the upstream major.
`fetchPnpmDeps` needs `fetcherVersion = 5` (3 is refused for pnpm >= 11, 1-2 are removed); both
the fetcher and the hook set `pnpm_config_pm_on_fail=ignore`, so pnpm 11.29.1 doesn't try to
download the pinned 11.15.1 (`fetch-pnpm-deps/default.nix`, `pnpm-config-hook.sh`).
`pnpmWorkspaces = [ "web" ]` turns into `--filter=web`, matching upstream's own install.

Results of the prototype (`nix build`, sandbox on):

- **Deps fetch**: 1,567 packages, `pnpm install` "Done in 11.4s", about **31 s** wall. Output
  `pnpm-store.tar.zst` = **815 MiB**. It is that big because `fetchPnpmDeps` passes `--force`,
  which fetches every platform's optional native binaries (the largest files are 40-48 MiB
  native executables); see `fetch-pnpm-deps/default.nix` ("fetch all dependencies including ones
  that aren't meant for our host platform").
- **Build**: offline install "Done in 2s", `vite build` "built in 2.13s"; whole derivation about
  **14 s** wall. No `postinstall` scripts are needed (the hook runs `--ignore-scripts`): Vite 8's
  bundler and Tailwind/lightningcss load their prebuilt native `.node` modules fine under Nix's node.
- **Output**: **41 MiB**, 959 files, **no store references** (closure = itself).
- **Matches the wheel**: same 959 file names (Vite's content hashes included) as
  `omnigent/server/static/web-ui` in this flake's venv. Two files differ, `customAgents-*.js` and
  `NewChatDialog-*.js`, and those are exactly the ones `patches/web-ui.py` rewrites: running
  `web-ui.py` over a copy of the source build gives a tree `diff -r`-identical to the venv's.
- **Deterministic**: `nix build --rebuild` passes (same output hash on a second build).

Warnings seen, none fatal: pnpm 11.29.1 ignores the workspace's `settings:` block
(`autoInstallPeers: false`, `strictPeerDependencies: false`) as unrecognised; the lockfile records
`autoInstallPeers: true` anyway and `--frozen-lockfile` passed, so it has no effect here. Vite
prints chunk-size and ineffective-dynamic-import notices.

## 4. How would the flake swap the built assets in?

Two places work; both are in upstream code.

1. **Replace the directory in the existing `omnigent` override's `postInstall`** (`flake.nix`),
   before `web-ui.py` runs:

   ```nix
   ui=$out/${final.python.sitePackages}/omnigent/server/static/web-ui
   rm -r $ui && cp -r ${webUi} $ui && chmod -R u+w $ui
   ```

   The server reads the bundle from `Path(__file__).parent / "static" / "web-ui"`
   (`omnigent/server/app.py` line 702), so every process (CLI, daemon, systemd service) gets it,
   and the `package-surface` check, which looks in the venv, keeps working unchanged.
2. **`OMNIGENT_WEB_UI_DIST`**: `app.py` lines 698-704 honour this env var ("point here instead ...
   without rebuilding or repackaging"). The wrapper could `--set-default OMNIGENT_WEB_UI_DIST
   ${webUi}`. It's less robust: a user's env or a process not started by the wrapper would miss it.

Option 1 is the better fit. Once the UI is built from source, new screens become ordinary
`patches = [ ... ]` on `web/src` (a patch that stops applying fails the build, matching the
standing rule), and `web-ui.py`'s minified-JS regexes could become a source patch too.

## 5. Risks and costs

- **Bumps need two more hashes.** Renovate bumps `pyproject.toml` + `uv.lock` only (`renovate.json`
  `enabledManagers: ["pep621", "nix"]`; research #6 found it can't recompute Nix hashes). The src
  hash and the `pnpmDeps` hash must move with every omnigent bump. `nix-update` 1.17.1 handles both
  (`nix_update/dependency_hashes.py` has a `pnpmDeps` updater), and `.github/workflows/update-harnesses.yml`
  already runs it weekly, but a Renovate PR alone will fail until someone runs it. Tie the UI's
  `version` to `pythonSet.omnigent.version` so a mismatch fails loudly instead of shipping an old UI.
- **Per-host cost.** The flake has no binary cache, so each consumer host fetches ~1.5k npm
  tarballs and keeps an 815 MiB deps archive in its store until GC (it's a build-time-only
  dependency, not in the runtime closure). Building adds about 45 s total.
- **Toolchain drift.** nixpkgs' `pnpm_11` (11.29.1) is newer than upstream's pin (11.15.1) and
  silently ignores a setting upstream uses. Today the output matches; an upstream move to pnpm 12
  or a nixpkgs drop of `pnpm_11`/`nodejs_22` would need attention. Upstream's
  `minimumReleaseAge` (7-day cooldown) passed in the fetch because 0.27.0's deps are all older.
- **Source vs wheel can diverge.** The tag is what upstream built the wheel from (release CI builds
  the UI from the same checkout), and this build reproduces the wheel's bundle exactly for 0.27.0.
  A future release could build differently (e.g. env-driven `VITE_*` flags); the cheap guard is a
  check that the unpatched source build has the same file list as the wheel's `web-ui/`.
- **222 MiB source download** per bump, because the tarball is the whole monorepo.

## Unknowns

- Behaviour on aarch64 or Darwin: not tried (the flake is x86_64-linux only).
- Wall times were measured on a 32-core host with a warm Nix store for node/pnpm; a small VPS
  will be slower. Not measured.
- Whether pnpm 12 (nixpkgs' default `pnpm`) also builds it: not tried.
