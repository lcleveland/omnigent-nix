# PROTOTYPE findings: does the uv2nix wheel closure build? (issue #2)

Throwaway. `flake.nix` + `pyproject.toml` (`omnigent==0.27.0`) + `uv.lock` in this dir; `nix build ./prototype`.
Run on x86_64-linux, nixos-unstable (glibc 2.44, gcc 16.2), nix 2.35.6, python313 (3.13.18), 2026-12-29.

## Verdict

Yes. Strategy 1 (uv2nix on our own pyproject/uv.lock, `sourcePreference = "wheel"`) builds and runs with **zero overrides**.

- `uv lock` (via `nix shell nixpkgs#uv nixpkgs#python313 -c uv lock --python-preference only-system`): 99 packages, <1 s.
- `nix build`: ~16 s wall (python313 already in the store; all wheels fetched fresh).
- Native wheels all autoPatchelf'd cleanly: no derivation in the closure logged a non-zero
  "dependencies could not be satisfied". `import re2, frizbee, cryptography.hazmat.bindings._rust, zstandard, tiktoken, PIL.Image, argon2` works.
  Locked versions: google-re2 1.1.20261208, frizbee 0.13.0, cryptography 51.0.1, zstandard 0.26.0, tiktoken 0.14.0, pillow 13.0.0, argon2-cffi 25.1.0 / bindings 26.2.0.
- Step 4 (upstream's uv.lock at v0.27.0) not tried: not needed.

## Runtime (HOME=<scratch>, OMNIGENT_NO_UPDATE_CHECK=1, DO_NOT_TRACK=1, OMNIGENT_FEATURES unset)

- `omni --version` / `omnigent --version`: `omnigent 0.27.0 (built 2026-12-22T23:59:02Z)`.
- `omnigent start --no-open --non-interactive`: host daemon + server up in ~3 s on 127.0.0.1:6767.
  - `GET /` 200 text/html (web UI from the wheel), `GET /health` 200 `{"status":"ok"}`, `GET /api/version` 200 `{"version":"0.27.0"}`.
    (`/healthz` returns the SPA HTML; `/api/health` 404.)
- `omnigent stop`: "Stopped 1 daemon(s) and the background server."; port 6767 free afterwards.
- Logs: no errors. Expected noise only: codex catalog probe fails ("requires the 'codex' CLI on PATH"), Databricks auth unavailable, uvicorn websockets deprecation warning. Host also probes `tmux -V` (not investigated here; separate ticket).
- Server writes a harness instance dir under `/tmp/omnigent-1000/`.

## dist-info/INSTALLER

**Absent.** pyproject.nix's wheel install does not write `INSTALLER` for `omnigent-0.27.0.dist-info` (files: METADATA, RECORD, WHEEL, entry_points.txt, top_level.txt, licenses/).

- `omni upgrade --dry-run` → `omnigent is up to date (v0.27.0).` (it queried the index despite OMNIGENT_NO_UPDATE_CHECK; 0.27.0 is latest today).
- `omni upgrade --dry-run --target-version 0.26.0` → `Error: No automatic upgrade command is known for this install. reinstall omnigent from your original source.` (exit 0, nothing modified). That is the refusal message users will see.
- Not run: `omni upgrade` without `--dry-run`.

## Closure

`nix path-info -Sh ./result`: **834.5 MiB**, 118 store paths. Biggest:
claude-agent-sdk 313 MiB (its wheel bundles a 312 MiB `claude` CLI binary at `claude_agent_sdk/_bundled/claude`), python3 129 MiB, omnigent 112 MiB, glibc 34 MiB, sqlalchemy 26 MiB, zstandard 23 MiB.

## Gotchas

- `uv lock` needs a system python313 in the shell (`--python-preference only-system`); uv's downloaded CPython is not wanted on NixOS.
- `mkVirtualEnv` puts every dependency's script on `bin/` (alembic, fastapi, uvicorn, python, activate...). The real package should expose only `omni`/`omnigent` (e.g. pyproject-nix `mkApplication`, or a wrapper that symlinks just those two), plus the PATH/env wrapper from the map.
- The bundled `claude` binary inside claude-agent-sdk is autoPatchelf'd and shipped; whether omnigent ever uses it vs the user's `claude` was not checked. Dropping it would cut ~37% of the closure, but that is an override to weigh later, not needed to build.
- Not checked: git/uv/bwrap/tmux on PATH (the wrapper adds them per the map), harness launches, nixos 26.11 build, `nix flake check`.

## Recommendation

Take strategy 1 as-is: own `pyproject.toml` + `uv.lock`, uv2nix, `sourcePreference = "wheel"`, python313, no overrides. A version bump = edit the pin + `uv lock`. Expose only the two entry points in the final package.
