# Vendor artifacts for kimi, hermes, jcode and genie

Research for issue #14 (map: #13). Collected 2026-12-29.

`$O` below means omnigent 0.27.0's site-packages in this flake's venv:
`$(nix eval --raw .#default.venv)/lib/python3.13/site-packages/omnigent`
(`/nix/store/w7q9853fld8bz85j70kh1haqay239w9l-omnigent-env/...`). nixpkgs means the flake's locked
`c4761e9` (`lib.version` 27.05.20261228.c4761e9). I downloaded the installer scripts and one x86_64-linux
artifact per harness to scratch and inspected them with `file`, `readelf`, `objdump` and `strings`.
I did not run any of them. Anything marked **unverified** is inferred, not observed.

## Summary

| | kimi | hermes | jcode | genie |
|---|---|---|---|---|
| Vendor / repo | Moonshot AI, [MoonshotAI/kimi-code](https://github.com/MoonshotAI/kimi-code) (`apps/kimi-code`) | Nous Research, [NousResearch/hermes-agent](https://github.com/NousResearch/hermes-agent) | Jeremy Huang, [1jehuang/jcode](https://github.com/1jehuang/jcode) | Databricks, [databricks/genie-code-cli](https://github.com/databricks/genie-code-cli) (release assets only, no source) |
| What the installer fetches | Node 24 SEA single binary (glibc, dynamic), 192 MB | `git clone` of the repo + pinned `uv` + uv-managed CPython 3.14, then `pm` installs deps | glibc-dynamic Rust ELF + 505-byte `sh` launcher, in a tarball | Tarball of static-pie musl binaries (Rust, a Codex fork) + static `databricks` (Go), `rg`, `bwrap` |
| Licence | MIT | MIT + a "do not reuse our Google OAuth client ID" notice | MIT | Databricks License: nixpkgs `lib.licenses.databricks-license`, `free=false`, `redistributable=false` |
| Latest stable | 2.11.1 (2026-12-27) | v1.1.2 (2026-12-28) | v1.12.0 (2026-12-27) | 0.6.0 (2026-12-15) |
| omnigent floor | 0.7.0 setup, 2.6.0 tool policy: **met** | 0.17.0: **met** (unless the Nix build reports 0.0.0, see below) | none | none at setup; workspace methods need 0.6.0: **met (exactly)** |
| Versioned URL + hash | yes (GitHub release + `.sha256`; also `code.kimi.com/.../binaries/<v>/manifest.json`) | yes (git tag `vX.Y.Z`; uv.lock + pm/lock.json pin everything) | yes (GitHub release + `SHA256SUMS`) | yes (GitHub release + `.sha256`) |
| Source build | yes (pnpm monorepo) | yes (uv2nix + pnpm frontends; upstream ships a flake) | yes (Rust workspace, edition 2024) | **no** (no source published) |
| Existing Nix packaging | llm-agents.nix `kimi-code` 2.11.1 (source); nixpkgs PR #556629 (open, 2.4.0) | upstream `flake.nix`; llm-agents.nix `hermes-agent` 1.1.2 | llm-agents.nix `jcode` 1.12.0 (source); nixpkgs PR #584320 (closed) | none found |
| Renovate datasource | `npm` (`@moonshot-ai/kimi-code`) or `github-releases` + `extractVersion` | `github-releases` (or the `nix` manager if consumed as a flake input) | `github-releases` | `github-releases` |
| Difficulty (1 = easiest) | 2 | **4 (riskiest)** | 1 | 3 (easy build, but unfree and closed source) |

Not in nixpkgs at `c4761e9`: `kimi-cli`, `kimi-code`, `kimi`, `hermes-agent`, `hermes`, `jcode`, `genie`,
`genie-code` all fail `nix eval --inputs-from . nixpkgs#<attr>.name`.

## Where omnigent points

- kimi: `install_hint="curl -fsSL https://code.kimi.com/kimi-code/install.sh | bash"`, `$O/onboarding/harness_install.py:378`
  (spec `:373-382`). Floor `_KIMI_MIN_VERSION = "0.7.0"` `:144`. The comment at `:128-131` calls kimi-code "a 0.x series"; that is
  out of date (npm has 0.1.1 to 2.11.1, 110 stable versions). Tool policy needs `KIMI_TOOL_POLICY_MIN_VERSION = (2, 6, 0)`,
  `$O/inner/kimi_executor.py:148`. Install is not auto-run (no `install_command`).
- hermes: `_HERMES_INSTALL_HINT = "curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash"` `harness_install.py:188`;
  **auto-run** via `install_command=("bash", "-c", _HERMES_INSTALL_HINT)` `:422`. Floor `_HERMES_MIN_VERSION = "0.17.0"` `:140`.
  The version is parsed with `_VERSION_RE = r"(\d+\.\d+\.\d+...)"` from `<binary> --version` (`:881`, `:1179-1204`).
- jcode: `install_hint="curl -fsSL https://jcode.sh/install | bash"`, `$O/acp_cli_harnesses.py:124` (harness `:113-129`, runs `jcode acp`).
  No min version.
- genie: `_GENIE_INSTALL_HINT = "curl -fsSL https://github.com/databricks/genie-code-cli/releases/latest/download/install.sh | bash"`
  `harness_install.py:204-207`; **auto-run** `:441`. No `min_version` in the spec (`:435-443`), but
  `GENIE_WORKSPACE_METHODS_VERSION = (0, 6, 0)` `$O/onboarding/genie_app_server.py:41`. A build that reports 0.0.0 is
  "not refused" (`:298-308`).

## kimi (Kimi Code CLI)

**Installer** (`https://code.kimi.com/kimi-code/install.sh`, 599 lines):
- Version comes from `KIMI_VERSION` or `GET https://code.kimi.com/kimi-code/latest` (returned `2.11.1`) (install.sh:21-22, 509-517).
- Fetches `https://code.kimi.com/kimi-code/binaries/<v>/manifest.json`, picks target `linux-x64` (`:110-117`), downloads
  `.../binaries/<v>/kimi-code-linux-x64.tar.gz` (or falls back to the bare binary), checks sha256 from the manifest, and installs to
  `~/.kimi-code/bin/kimi` (`:521-570`). It also renames any older Python `kimi-cli` shim on PATH to `kimi-legacy` (`:575-579`) and writes
  `~/.kimi-code/region` (`mainland-cn` for code.kimi.com, `global` for the code.kimi.ai mirror) (`:28-36`, `:583-586`).
- It refuses musl and says to use `npm install -g @moonshot-ai/kimi-code` instead (`:129-134`).

**Artifacts** (checked 2.11.1):
- GitHub release `@moonshot-ai/kimi-code@2.11.1` has `kimi-code-linux-x64.{tar.gz,zip,zst}` plus a `.sha256` for each, and `manifest.json`.
  URL: `https://github.com/MoonshotAI/kimi-code/releases/download/%40moonshot-ai%2Fkimi-code%402.11.1/kimi-code-linux-x64.tar.gz`,
  sha256 `83369326d54017c16f7abff53b358a79074cc8b9d3a1685613e1e57afded940b` (matches the `.sha256` asset). The extracted `kimi` hashes to
  `1b428052…b218`, the same value as `manifest.json` `linux-x64.checksum`.
- The binary is `ELF 64-bit LSB executable, x86-64, dynamically linked, interpreter /lib64/ld-linux-x86-64.so.2, with debug_info, not stripped`,
  192,613,568 bytes. NEEDED: `libdl.so.2 libstdc++.so.6 libm.so.6 libgcc_s.so.1 libpthread.so.0 libc.so.6 ld-linux-x86-64.so.2`. Max symbol
  versions are GLIBC_2.28 and GLIBCXX_3.4.21. It contains `NODE_SEA_BLOB`, `NODE_SEA_FUSE_…:1` and `node.js/v24.16.0`, so it is a **Node.js
  single-executable app**. Upstream builds it with `apps/kimi-code/tsdown.native.config.ts`, target `node24`.
- npm `@moonshot-ai/kimi-code@2.11.1`: `bin = { kimi: 'dist/main.mjs' }`, `engines.node >=24.15.0`, MIT, **no `dependencies`**, one optional
  `@mariozechner/clipboard`. The tarball (`https://registry.npmjs.org/@moonshot-ai/kimi-code/-/kimi-code-2.11.1.tgz`, integrity
  `sha512-uNtYZ1jl…PgZg==`, 57 MB unpacked) has a bundled `dist/main.mjs` and prebuilt `native/linux/prebuilds/linux-x64/linux-platform-x11.node`
  (NEEDED: `libxcb.so.1`). nixpkgs has `nodejs_24` 24.24.0, which satisfies `>=24.15.0`.

**Licence:** MIT (repo `licenseInfo`, npm `license`, npm tarball `LICENSE` "Copyright (c) 2026 Moonshot AI"). Free and redistributable.

**Nix options, simplest first:**
1. npm tarball + nixpkgs `nodejs_24` + `makeWrapper` (no build step; `libxcb` only matters for the clipboard addon).
2. Consume llm-agents.nix `kimi-code`. It builds from source with `fetchPnpmDeps` and wraps `node dist/main.mjs` with
   `--set KIMI_CODE_NO_AUTO_UPDATE 1` and `fd`/`ripgrep` on PATH
   ([package.nix](https://github.com/numtide/llm-agents.nix/blob/4a9b839ee2688cec960a0fc490e82b16a4b1daaa/packages/kimi-code/package.nix)).
   At that rev, `/nix/store/4jhylzk3…-kimi-code-2.11.1` is in `https://cache.numtide.com` (`nix path-info --store` succeeded).
3. Prebuilt SEA binary + `autoPatchelfHook`. **Unverified risk:** whether patchelf rewriting keeps the SEA blob findable. I did not test it;
   options 1 and 2 avoid the question.

nixpkgs PR [#556629](https://github.com/NixOS/nixpkgs/pull/556629) "kimi-code: init at 2.4.0" is open (last updated 2026-12-21) and is also a
pnpm source build. Kimi Code Desktop is a separate PR (#599032) and a separate product.

**Renovate:** `npm` datasource on `@moonshot-ai/kimi-code` is the cleanest (plain semver). `github-releases` also works but tags look like
`@moonshot-ai/kimi-code@2.11.1`, mixed in with `kimi-code-desktop@…` and canary prereleases, so it needs `extractVersion`
(`^@moonshot-ai/kimi-code@(?<version>\d+\.\d+\.\d+)$`).

## hermes (Hermes Agent)

**Installer** (`https://hermes-agent.nousresearch.com/install.sh`, 1516 lines): this is a source install, not a binary download.
- `REPO_URL=https://github.com/NousResearch/hermes-agent.git`, `BRANCH=main` (install.sh:23-24). The "stable" channel resolves the latest
  `vX.Y.Z` release tag via the GitHub API, then the redirect, then `git ls-remote` (`:743-759`). It `git clone --filter=blob:none`s and checks
  out the tag (`:1060-1120`).
- It downloads a pinned `uv` 0.13.5 (`uv-x86_64-unknown-linux-gnu.tar.gz`, sha256-pinned with a hermes-assets mirror) (`:303-335`, `:428-510`).
  Then `uv python install` gets the Python version named in `pm/lock.json` (3.14, python-build-standalone) (`:1164-1185`).
- It hands off to Hermes' own `pm` to install deps. "Heavy dependencies (tool binaries, browsers, node) are pm's job" (`:1-6`). Its stages
  also build "products" (TUI/web) and offer a gateway login service (`:575-600`).

**Artifacts:** no binary. The versioned source is git tag `v1.1.2`. Python deps are exact-pinned (`pyproject.toml` comment, every dep `==`)
and locked in `uv.lock`. Every core dep carries `; python_version >= '3.14'` (pyproject.toml at v1.1.2), so in practice it needs **Python
3.14** (nixpkgs `python314` = 3.14.11). Entry points: `hermes = hermes_cli.main:main`, `hermes-agent`, `hermes-acp` (pyproject.toml:614-617).
PyPI `hermes-agent` is stale: last upload is 0.19.0 on 2026-07-20.

**Licence:** MIT (LICENSE:1-21). LICENSE:23-32 adds a "Third-Party Credentials and Fork Notice": redistributions "must not reuse Nous
Research's Google Cloud OAuth Client ID". This limits credential reuse, not redistribution of the code. GitHub shows the licence as
"Other" because of this addition. Free to package.

**Existing Nix packaging:**
- **Upstream flake** (`flake.nix` at v1.1.2: flake-parts + uv2nix + pyproject-nix; `nix/packages.nix`, `nix/hermes-agent.nix`, NixOS and
  home-manager modules; docs `apps/docs/content/en/getting-started/nix-setup.md`). `nix eval path:<clone>#packages.x86_64-linux.default.name`
  gives **`hermes-agent-0.0.0`**. `nix/hermes-agent.nix:46` defaults `version ? "0.0.0"`, `nix/packages.nix` never passes a version, and the
  value lands in `install-stamp.json` `baseVersion` (`nix/hermes-agent.nix:62-90`). `hermes --version` reads the version from that stamp
  (`hermes_cli/__init__.py:10-37`, `hermes_cli/banner.py:230`). **Inferred, not run:** a build from the upstream flake as-is would report
  v0.0.0, which fails omnigent's 0.17.0 floor (`version-too-low`), unless it is overridden with `.override { version = "1.1.2"; }`. The output
  `/nix/store/nysl9fd7…-hermes-agent-0.0.0` is in neither cache.nixos.org nor nix-community.cachix.org, so it would be built locally (uv2nix
  Python env, pnpm frontends for TUI/web/webapp, pm tool packages).
- **llm-agents.nix** `hermes-agent` 1.1.2: a hand-written nixpkgs-python build (`package.nix` + an 807-line `unwrapped.nix` that overrides
  `anthropic`, builds `nemo-relay` with maturin, and adds pnpm frontends). It is cached on `cache.numtide.com`
  (`/nix/store/yr5k8zwi…-hermes-agent-1.1.2`).
- nixpkgs PR #561261 "hermes: init at 0.6.0" is a **different project** (a Sunshine-fork game streamer, MrOz59/Hermes). The attribute name
  `hermes` is contested.

**Renovate:** `github-releases` on `NousResearch/hermes-agent`. Stable tags are `vX.Y.Z`; canaries are `canary.<ts>-vX.Y.Z` prereleases. If it
is consumed as a flake input, the `nix` manager can update `flake.lock` inputs
([manager readme](https://github.com/renovatebot/renovate/blob/main/lib/modules/manager/nix/readme.md)), but this repo's `renovate.json`
currently enables only `pep621`.

## jcode

**Installer** (`https://jcode.sh/install`, 880 lines):
- `REPO="1jehuang/jcode"`, asset `jcode-linux-x86_64` (install.sh:4, 188). Version comes from `JCODE_VERSION`, else the GitHub
  `releases/latest` redirect, with `https://jcode.sh/releases` metadata as fallback (`:352-375`). Downloads `<base>/jcode-linux-x86_64.tar.gz`
  from `jcode.sh/releases/<v>/download-bases` or the GitHub release. Verifies against `SHA256SUMS` (`:460-503`).
- Unpacks into `~/.jcode/builds/versions/<v>/`, copying the `.bin` plus any bundled `libssl.so*`/`libcrypto.so*` (`:514-521`). Keeps
  `stable`/`current`/`shared-server` dirs and puts a launcher in `~/.local/bin` (`:231-233`, `:437`). If no asset exists it falls back to
  `cargo build --release` from the tag (`:524-535`).
- Sends install-funnel telemetry to `https://telemetry.jcode.sh/v1/event` only when `JCODE_INSTALL_CONVERSION_ID` is set and
  `JCODE_NO_TELEMETRY`/`DO_NOT_TRACK` are not (`:129-148`).

**Artifacts** (v1.12.0): `jcode-linux-x86_64.tar.gz`, sha256 `eef849b0…dc3c` (matches `SHA256SUMS`), plus `release-provenance.json`
(tag commit `770a7a7b…`, CI run URL). The tarball holds `jcode-linux-x86_64` (a `sh` launcher that prepends its own dir to `LD_LIBRARY_PATH`
and execs the `.bin`) and `jcode-linux-x86_64.bin`: `ELF 64-bit LSB pie executable, dynamically linked, interpreter /lib64/ld-linux-x86-64.so.2,
stripped`, 160 MB. NEEDED: only `libm libpthread libc libdl ld-linux libutil`, max GLIBC_2.17. It imports `dlopen`, but `strings` shows no
other `lib*.so` names. The x86_64 tarball bundles no libssl. `autoPatchelfHook` with just glibc should be enough (**unverified by running**).

**Licence:** MIT ("Copyright (c) 2025 Jeremy Huang", LICENSE at v1.12.0). Free.

**Source build:** Rust workspace (Cargo.toml `version = "1.12.0"`, edition 2024, ~30 crates). `Cargo.lock` has 1 `git+` source. The upstream
`flake.nix` is a devShell only. llm-agents.nix `jcode` 1.12.0 builds it with `rustPlatform.buildRustPackage` + `cargoHash`, using system
aws-lc/openssl/sqlite/zstd/oniguruma/jemalloc and `JCODE_RELEASE_BUILD=1`, `JCODE_BUILD_SEMVER`
([package.nix](https://github.com/numtide/llm-agents.nix/blob/4a9b839ee2688cec960a0fc490e82b16a4b1daaa/packages/jcode/package.nix)). It is
cached on `cache.numtide.com`. nixpkgs PR [#584320](https://github.com/NixOS/nixpkgs/pull/584320) (prebuilt binaries, 0.99.1) was closed
after a reviewer asked for a source build; the author deferred to llm-agents.nix.

**Self-update:** jcode does "automatic checks" for updates and live-reloads sessions (`docs/UPDATE_CHANNELS.md:15,36,46`). The doc names no
switch to turn this off, only `JCODE_UPDATE_CHANNEL`. **Unverified:** what a self-update does under a read-only store path. It probably writes
to `~/.jcode/builds` and `~/.local/bin/jcode`, and `~/.local/bin` is in omnigent's fallback ladder.

**Renovate:** `github-releases` on `1jehuang/jcode` (tags `vX.Y.Z`).

## genie (Genie Code CLI)

**Installer** (`https://github.com/databricks/genie-code-cli/releases/latest/download/install.sh`, 479 lines):
- `repository="databricks/genie-code-cli"`. Target `x86_64-unknown-linux-musl` (install.sh:22, 100). Version comes from `GENIE_VERSION` or
  `releases/latest/download/release.json` (returned `{"version": "0.6.0"}`) (`:222-238`).
- Downloads `releases/download/v<v>/genie-package-x86_64-unknown-linux-musl.tar.gz` and its `.sha256` (`:240-341`). The script itself says this
  checksum "only guards transit integrity, not authenticity" (`:283`).
- Unpacks into `~/.genie/packages/standalone/releases/<v>-<target>`, repoints a `current` symlink, and symlinks `~/.local/bin/genie` into it
  (`:23-39`, `:403-439`). The layout must stay intact: `genie` "discovers its bundled resources (rg, bwrap, the code-mode host) by walking up
  from its own location to a sibling `genie-package.json`" (`:3-19`). There is also a daemon-only mode
  (`~/.genie/packages/app-server-daemon`) and an `auto-update-version` marker that "the background server follows" (`:29-39`, `:426-432`).

**Artifacts** (v0.6.0, 189 MB tarball, sha256 `500ed065…7d3d` matches the `.sha256` asset). `genie-package.json` is
`layoutVersion 1, entrypoint bin/genie, resourcesDir genie-resources, pathDir genie-path`.
- `bin/genie` 349 MB, `bin/genie-code-mode-host` 76 MB, `genie-path/rg` 5.2 MB, `genie-resources/bwrap` 504 KB: all
  `ELF 64-bit LSB pie executable, static-pie linked, stripped` with no NEEDED entries.
- `genie-path/databricks` 60 MB: Go, `statically linked`.
- `bin/genie` strings contain `/home/runner/work/genie-code-codex/genie-code-codex/codex-rs/…`, so it is a fork of OpenAI Codex (`codex-rs`),
  built from a repo that is not public. This matches omnigent driving it with the Codex app-server protocol.
- No patchelf is needed. A Nix package would copy the whole tree into `$out/libexec/genie` and symlink `$out/bin/genie`. **Unverified:** that
  genie resolves `/proc/self/exe` through the symlink. The installer's own `~/.local/bin` symlink suggests it does.

**Licence:** "Databricks License" (repo `LICENSE`). Use is allowed only "in connection with your use of the Databricks Services". It does permit
redistribution ("You may redistribute and sublicense the Licensed Materials so long as all use is in compliance with these terms"), with
conditions. nixpkgs models it as `lib.licenses.databricks-license` (`free = false; redistributable = false`). A Nix package can fetch it with
`fetchurl` (a public GitHub asset) but must be marked unfree, so consumers need `allowUnfree`/`allowUnfreePredicate`. Hydra-style public caches
would not build it.

**Source build:** impossible. The repo contains only `LICENSE`, `NOTICE`, `README.md`, `SECURITY.md` and `assets/`.

**Existing packaging:** none in nixpkgs, nixpkgs PRs (search "genie-code") or llm-agents.nix (its `packages/` list has no genie).

**Renovate:** `github-releases` on `databricks/genie-code-cli` (tags `vX.Y.Z`; latest 0.6.0, previous 0.5.1, 0.5.0, 0.4.1…).

## Renovate note (all four)

The repo's `renovate.json` enables only `pep621`. A version string in a `.nix` file needs a `customManagers` regex entry with one of the
datasources above. Renovate bumps the version but not the Nix `hash`, which still needs a follow-up step (e.g. `nix-update` or a CI job). I
did not check whether hosted Renovate's `postUpgradeTasks` are available to this repo. Consuming llm-agents.nix or the upstream hermes flake as
flake inputs would use the `nix` manager instead (flake.lock updates, no hash handling).

## Ranking by packaging difficulty

1. **jcode (easiest).** MIT; glibc-only dynamic ELF with versioned and checksummed assets, so `fetchurl` + `autoPatchelfHook` + drop the
   launcher. A cached source build also exists in llm-agents.nix. Open question: self-update behaviour.
2. **kimi.** MIT; npm tarball has no deps and runs on nixpkgs `nodejs_24`. Avoid the SEA binary (patchelf/SEA interaction unverified). Set
   `KIMI_CODE_NO_AUTO_UPDATE=1` as llm-agents does.
3. **genie.** The derivation is mechanically trivial (all static, copy tree). But it is unfree, closed source, can't be verified beyond a
   same-origin sha256, has an auto-update daemon that writes under `~/.genie`, and its 0.6.0 is exactly omnigent's workspace-methods floor.
4. **hermes (hardest, riskiest).** A Python 3.14 app with an exact-pinned uv lock, native deps and pnpm frontends; no prebuilt artifact. The
   upstream flake builds it but stamps **0.0.0**, which would fail omnigent's 0.17.0 floor unless overridden. omnigent's setup **auto-runs**
   the curl installer (`harness_install.py:422`) if readiness fails, which would git-clone a second Hermes into `~/.hermes`. The llm-agents.nix
   derivation is 800+ lines of overrides. The nixpkgs name `hermes` is contested by an unrelated PR.

**Riskiest for the prototype ticket: hermes.** Prototype it as `inputs.hermes-agent.packages.x86_64-linux.default.override { version = "1.1.2"; }`
(or llm-agents' `hermes-agent` without `follows`, to keep cache hits), then check that `hermes --version` prints >= 0.17.0 and that omnigent
reports it ready. Build time and closure size are unmeasured.

## Not checked

- I ran none of the binaries, so `--version` output formats, runtime behaviour and self-update behaviour are unobserved.
- Whether `autoPatchelfHook` breaks the kimi SEA binary.
- Build time and closure size for the hermes upstream flake, and whether it builds on our pinned nixpkgs with `follows`. The llm-agents cache
  hits were checked only at llm-agents' own pinned nixpkgs (rev `4a9b839e`).
- aarch64 and darwin assets (all four ship them; not inspected).
