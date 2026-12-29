# What Nix-hostile behaviour survives the env vars?

Research for [#3](https://github.com/lcleveland/omnigent-nix/issues/3) (map: #1).

**Sources.** omnigent at tag `v0.27.0` (commit `243ad3ceda26e43f6de6c960dba7e2333c029199`), cited as `path:line` at that tag. tiktoken at tag `0.14.0`, the version pinned in omnigent's `uv.lock:6319-6326`. Checked on 2026-12-29.

## Answer

When `OMNIGENT_NO_UPDATE_CHECK=1` and `DO_NOT_TRACK=1` are set, none of the four behaviours writes to the Nix store. None of them runs on its own either. Each one either fails cleanly, needs a person to say yes, or needs an extra we don't ship.

| Item | What happens on a read-only store or tmpfs-root host | Recommendation |
|---|---|---|
| `omni upgrade` | Refuses to run. It doesn't recognise the installer, so it changes nothing and stops no server. | Documentation only |
| Onboarding `npm install -g` | Runs only after an interactive "Install it now?" prompt. It fails cleanly when npm is missing or the npm prefix isn't writable. | Documentation only |
| Dictation models in `~/.omnigent/models` | omnigent never downloads them at runtime. Dictation is also unavailable without the `dictation` extra. | Documentation only |
| tiktoken encoding fetch | Downloads to `/tmp/data-gym-cache` (writable on tmpfs) once per boot. The first use while offline raises an error. | Documentation only |
| `OMNIGENT_MANAGED_BY_NIX` | Not honoured upstream: the string appears nowhere in v0.27.0 or on `main`. | Don't set it. Upstream patch is a later candidate |

The env-var list for v1 doesn't change. Nothing here needs a wrapper or a patch.

## 1. `omni upgrade`

- `OMNIGENT_NO_UPDATE_CHECK` only gates the passive notice (`omnigent/update_check.py:61,196`) and its background refresh (`update_check.py:635`). **It does not gate `omni upgrade`.** The `upgrade` command (`omnigent/cli.py:6593`) never reads it.
- Here's what happens in order:
  1. Source-checkout check (`cli.py:6706`). `_find_repo_root` only looks for `.git` plus `pyproject.toml` in the package's direct parent (`update_check.py:693-724`), so a store path never matches.
  2. It reads the dist-info metadata (`cli.py:6711`). The installer name comes from the `INSTALLER` file (`update_check.py:1220-1231`). If no `direct_url.json` exists, it treats the install as a registry install.
  3. If the installer is `pip`, it prints a manual `pip install -U` hint and exits 0. If the installer is `uv` with no uv-tool receipt, it prints a `uv pip` hint and exits 0 (`cli.py:6758-6778`). In both cases nothing runs.
  4. Otherwise it queries the package index (`cli.py:6793`). That needs network, and the env var doesn't suppress it.
  5. It builds the command (`update_check.py:1532`). For a registry install with an unknown installer it returns `runnable=False` (`update_check.py:1653-1656`), and `cli.py:6820` raises *"No automatic upgrade command is known for this install."*
  6. The server drain (`cli.py:6834`) and the installer subprocess come **after** the runnable check, so neither runs.
- `--nightly` behaves the same way. Without a recorded VCS URL, an unknown installer falls through to non-runnable (`update_check.py:1597-1612`), and `cli.py:6549` refuses before the drain at `cli.py:6563`.
- **What a Nix build writes to `INSTALLER`.** On this machine, 298 of 300 sampled nixpkgs Python `dist-info` dirs have no `INSTALLER` file. That maps to installer `None`, which is the clean refusal in step 5. **Not verified for uv2nix/pyproject.nix output.** If it writes `uv` or `pip`, step 3 applies: still no change, but the hint text is misleading. Check `cat result/lib/python3.13/site-packages/omnigent-*.dist-info/INSTALLER` in the first prototype.
- **Recommendation: documentation only.** Say that upgrades happen through flake bumps and that `omni upgrade` refuses or prints a hint that doesn't apply. A wrapper that intercepts `upgrade` would only replace an error that is already harmless.

## 2. Onboarding's `npm install -g` of harness CLIs

- The command is `["npm", "install", "-g", package]` (`omnigent/onboarding/harness_install.py:1252`). Some harnesses use a vendor `bash -c` script instead (`harness_install.py:1248-1249`). Claude, for example, uses `curl -fsSL https://claude.ai/install.sh | bash` (`harness_install.py:273`, spec at `:286-298`). That script writes to `~/.local/bin`, not the store.
- **It never runs without being asked.** The setup wizard calls it only after a `select("…Install it now?")` prompt where the user picks "Yes" (`omnigent/cli_config.py:1498-1555`; Qwen `:2205-2224`; also `:2630`, `:4021`). The web UI's install route is behind the `harness_install` feature flag (`omnigent/server/routes/hosts.py:1008`, `omnigent/server/feature_flags.py:47,448`). That flag defaults to off (`FeatureDefinition.default_enabled: bool = False`, `feature_flags.py:145`).
- `OMNIGENT_SKIP_ONBOARD` doesn't help here. It only gates the Databricks profile onboarding (`omnigent/onboarding/setup.py:42,368,612`).
- Failure modes:
  - If npm isn't on PATH, you get `"'npm' is not available on the host"` (`harness_install.py:1433-1434`). That's the default under our wrapper, which adds only git, uv, tmux and bubblewrap.
  - If npm comes from nixpkgs, its default global prefix is derived from the node binary's location ([npm `prefix` config](https://docs.npmjs.com/cli/v10/using-npm/config#prefix)), which is in the store. npm then fails with `EACCES`, which omnigent reports as *"permission denied writing the global install directory"* (`harness_install.py:1290-1291`).
  - Nothing gets half-written.
- CLI lookup already handles Nix installs: `OMNIGENT_*_PATH` first, then `PATH`, then `~/.local/bin`, `~/.npm-global/bin` and nvm dirs (`omnigent/_platform.py:33-56,104-153`).
- **Recommendation: documentation only.** Tell users to install harness CLIs with Nix (or point `OMNIGENT_*_PATH` at them) and to answer "No" or "I'll run it myself" when setup offers to install one. `~/.local/bin` (Claude's vendor installer) isn't in `persistedHomePaths`, so a CLI installed that way disappears on the next boot of a tmpfs-root host.

## 3. Dictation model download into `~/.omnigent/models`

- omnigent never downloads these models at runtime. The engine only *looks* in `~/.omnigent/models/dictation/{asr,punct}`, or in `OMNIGENT_DICTATION_MODEL_DIR` / `OMNIGENT_DICTATION_PUNCT_DIR` if set (`omnigent/server/dictation.py:59-60,223-230`).
- The download lives only in `scripts/fetch-dictation-models.sh`, a repo script you run by hand (~650 MB from k2-fsa GitHub releases). The wheel doesn't include it: setup.py bundles only `scripts/uninstall_oss.sh` into package resources (`setup.py:106-130`, `MANIFEST.in`).
- Dictation also needs the `dictation` extra (`sherpa-onnx`, `pyproject.toml:280-295`). With base extras only, which is the map's ruling, availability reports `extra_not_installed` before it even checks for models (`dictation.py:112,278-284`).
- **Recommendation: documentation only.** Dictation isn't supported in v1. `~/.omnigent` is already in `persistedHomePaths`, so if the extra is ever added, models fetched by hand will persist.

## 4. tiktoken's runtime encoding fetch

- omnigent calls `tiktoken.encoding_for_model(...)` and falls back to `get_encoding("cl100k_base")` (`omnigent/runtime/compaction.py:154-158`; `omnigent/runner/mcp_routes.py:584-590`). It does this during compaction and for REPL token counts (`compaction.py:333,447,664,…`; `omnigent/repl/_repl.py:5975,6297`).
- tiktoken 0.14.0 (`tiktoken/load.py:35-82`) behaves like this:
  - The cache dir is `TIKTOKEN_CACHE_DIR`, else `DATA_GYM_CACHE_DIR`, else `tempfile.gettempdir()/data-gym-cache` (`load.py:37-44`). An empty string disables the cache (`:47-49`).
  - On a cache miss it fetches with `requests.get` from `openaipublic.blob.core.windows.net` (`load.py:13-19`; URLs and sha256 in `tiktoken_ext/openai_public.py:75-99`).
  - If writing to the default cache fails, it swallows the error. If writing to a cache *the user set* fails, it **re-raises** (`load.py:80-82`).
- On a tmpfs-root host, `/tmp` is writable, so it works. The ~2 MB file is downloaded again after each reboot. While offline, the first call raises a `requests` error: `count_tokens` catches only `KeyError` (`compaction.py:156`).
- Don't point `TIKTOKEN_CACHE_DIR` at a pre-fetched store path. A model that maps to an encoding we didn't pre-fetch would then try to write into the read-only dir and raise (`load.py:80-82`).
- **Recommendation: documentation only.** It works as-is if the machine is online at first use. A host that wants it to survive reboots or work offline can set `TIKTOKEN_CACHE_DIR` to a *writable* persisted dir. That's one line of host config, so the flake doesn't need an option for it.

## 5. Is `OMNIGENT_MANAGED_BY_NIX` honoured upstream?

**No.** The string doesn't appear anywhere in the v0.27.0 tree or on upstream `main` at `3daf03f` (2026-12-29). The only `managed_by` hits are unrelated (a Kubernetes label and an automation field). ianepreston/omnigent-nix sets the variable and also carries its own patch, `nix/patches/nix-build-and-upgrade.patch`, which adds an `if os.environ.get("OMNIGENT_MANAGED_BY_NIX")` check. Without that patch the variable does nothing. We read their code for the idea only and copied none of it: no license.

**Recommendation:** don't set it. Section 1 shows `omni upgrade` is already harmless. A possible upstream PR is a generic "externally managed, upgrade with your package manager" message. That's the patch the map's "Not yet specified" section is waiting on, and it's low priority.

## Open item for the prototype

- Check what uv2nix/pyproject.nix writes to omnigent's `dist-info/INSTALLER` (§1). Either answer is safe. It only decides which message `omni upgrade` prints.
