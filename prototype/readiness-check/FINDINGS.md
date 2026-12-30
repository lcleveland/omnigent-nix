# PROTOTYPE findings: upstream readiness check in the CI sandbox (issue #18)

Throwaway. omnigent 0.27.0 (main @ 7938dda), flake-locked nixpkgs, x86_64-linux, 2026-12-29.

**Answer: yes.** `check.nix` is a plain `runCommand`: sandboxed, offline, `HOME=$TMPDIR`. It calls the venv's
`omnigent.onboarding.harness_install.harness_cli_installed(key)` per harness. The repo holds no version constants,
only an install-key -> package map. The bounds come from omnigent's `_all_harness_install()` specs.

`harness_cli_installed` is the right function, not `configured_harness_map()`. It checks only "binary resolves +
`--version` within range". Auth is checked elsewhere (`configured_harness_map` / the launch gate), so antigravity
passes here without `GEMINI_API_KEY`. That separates "missing/too old" from "needs auth" for free.

## Run

`nix build --impure -f prototype/readiness-check/check.nix <attr> -L --no-link`

| attr | result |
|---|---|
| `all` (11 harnesses, `OMNIGENT_OPENCODE_SKIP_VERSION_CHECK=1`) | pass. claude 2.1.358, codex 0.180.0, pi 1.12.0, qwen 0.30.6, goose 1.60.2, cursor 2026.12.15, kiro 3.13.0, agy 1.6.2, devin 3000.18.13, grok 1.0.112, opencode 2.6.7 (skip honoured; upstream logs a warning) |
| `opencode-no-skip` (control) | the inner build fails `['opencode']`: 2.6.7 is not in `>=2.0.18,<2.1.0` |
| `too-old` (control: fake `claude` printing 1.0.0) | the inner build fails `['anthropic']` |
| `missing` (control: empty package) | the inner build fails `['anthropic']` |

Controls are wrapped in `testers.testBuildFailure`, as the flake's `features-unknown` is.

## Sandbox gotchas

- **cursor-agent**: its launcher is a bash script that needs `basename`/`dirname`/`realpath`. With PATH set to the
  harness bins only, `--version` fails and the check reports cursor as not installed. Fix: append stdenv `$PATH`.
  It also writes `$HOME/.cache/cursor-compile-cache` (fine under `$TMPDIR`) and warns about `/etc/ssl/certs` (harmless).
- devin and grok have no version bounds upstream, so the gate only checks that the binary is present. That is
  still a useful "binary missing" check.
- No binary hung or needed network for `--version`. The upstream probe timeout is 30 s.
- opencode: the module must set `OMNIGENT_OPENCODE_SKIP_VERSION_CHECK=1`, and the gate honours it.

## Cost

- Builder runtime is about 1 s for all 11 (`nix build --rebuild` took 2.2 s wall, including eval).
- The closure is the real cost: **5.3 GiB** (CLIs + venv). 7 unfree CLIs are **not on cache.nixos.org**
  (claude-code, cursor-cli, kiro-cli, antigravity-cli, devin-cli, grok-build, opencode). CI would fetch them from
  vendor URLs on every cold run. Not measured on GitHub runners (about 14 GB free disk, so it fits).
- Recommendation: don't put it in `nix flake check` for every push. Run it only when `flake.lock` or `uv.lock`
  changes (Renovate bumps), which is exactly when drift can appear.

Not checked: GitHub-runner wall time; aarch64; grafting this into `flake.nix` checks (it needs a local
`allowUnfree` pkgs import, which is pure-eval safe).
