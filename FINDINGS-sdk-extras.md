# Prototype #19: SDK extras run on NixOS

Throwaway. Run with `nix build .#cursor .#antigravity .#copilot .#sdk-all` and the offline VM
`nix build .#sdk-extras-vm -L` (driver: `proto-sdk-extras.py`).

## Verdict

| extra | verdict |
|---|---|
| cursor | **works with fix**: patch `dirname` in the bridge launcher script to an absolute coreutils path |
| antigravity | **works as-is** |
| copilot | **works with fix**: pin the Copilot CLI to the SDK's version (1.0.112, not nixpkgs 1.0.129) and patch the SDK's default CLI path to it |

All three got past omnigent's launch gate and failed only at the vendor's auth, in an offline VM with fake keys.

## Lock and build

- `pyproject.toml` gained `cursor = ["omnigent[cursor]"]`, `antigravity = …`, `copilot = …`. `uv lock --python-preference only-system`
  (nix shell uv + python313, `UV_PYTHON_DOWNLOADS=never`) added 13 packages: cursor-sdk 1.7.0, google-antigravity 0.1.24,
  github-copilot-sdk 1.0.35, google-genai, google-auth, httpx2, httpcore2, httpx2-jsfetch, absl-py, pyasn1(-modules), tenacity, truststore.
- uv2nix syntax: `pythonSet.mkVirtualEnv "omnigent-env-cursor" { omnigent-env = [ "cursor" ]; }`; all of them: `workspace.deps.all`.
- All four venvs build. pyproject-nix already runs autoPatchelf on wheels: cursor-sdk `bin/node`, the two tree-sitter `binding.node`
  files and `rg` were patched, with "0 dependencies could not be satisfied". `localharness` is static, so it was skipped. github-copilot-sdk is pure Python and contains no CLI.
- Closure sizes (base venv 523 MiB): cursor 698 (+174), antigravity 680 (+157), copilot 536 (+13), all three 868 (+345).
  The pinned copilot CLI (with nodejs) is 538 MiB on its own.

## Per harness

- **find_spec**: `cursor_sdk`, `google.antigravity` and `copilot` resolve in their own venvs and in the all-in-one venv. omnigent's
  `*_auth.py` checks use the same `find_spec`, so its `uv pip install` prompt never fires.
- **cursor**: the patched bundled node (v24.24.0) runs, loads both tree-sitter addons, and `cursor-sdk-bridge` reports "ready".
  `CURSOR_SDK_BRIDGE_BIN` isn't needed. In a session the launcher script failed with `dirname: command not found` (it runs
  `#!/bin/sh` + `$(dirname "$0")` in the runner's env). Using the absolute coreutils path fixes it. The bridge then starts, the SDK talks
  to its control service, and the run fails with the opaque `cursor-sdk run reported an error`. That is expected: the VM is offline and the key is fake.
- **antigravity**: `localharness --help` runs (Go usage). The session reaches the executor and stops at
  `A Gemini API key is required. Set it via GEMINI_API_KEY`. Readiness is `needs-auth` with no key.
- **copilot**: with nixpkgs `github-copilot-cli` 1.0.129, `client.start()` fails with
  `SDK protocol version mismatch: SDK supports versions 3-3, but server reports version 4`. 1.0.35 is the newest SDK on PyPI.
  The same nixpkgs derivation, overridden to 1.0.112 (`overrideAttrs` src + version), works: `ping` reports protocol_version=3 and auth is "Not authenticated".
  In a session it stops at `Authentication failed: Failed to validate SDK token: network fetch failed … api.github.com/copilot_internal/user`.
  Offline, `copilot --version` hangs (more than 900 s in the VM), but the SDK's server mode doesn't.

## Surprises

1. **The host daemon scrubs its env** (`cli.py:_build_host_daemon_env`, allowlist). `COPILOT_CLI_PATH`, `CURSOR_API_KEY` and
   `COPILOT_GITHUB_TOKEN` set in the shell never reach runners. The launch gate then said "harness 'cursor'/'copilot' is not configured"
   even though the same check in-process said True. So `COPILOT_CLI_PATH` must be baked in: the prototype patches
   `copilot/client.py` so `lookup.get("COPILOT_CLI_PATH") or "<store>/bin/copilot"`. Real users store keys through `omni setup`, which
   uses config, not env. Env keys need `OMNIGENT_RUNNER_ENV_PASSTHROUGH`.
2. **Copilot reads gh credentials from the keyring even with an isolated HOME.** On the host, `get_auth_status()` with `HOME`/`XDG_CONFIG_HOME`
   in a tmpdir returned `authType='gh-cli', login=<owner>` (gh found through PATH + the D-Bus secret service). No turn was run.
   Future host tests must drop `gh` from PATH and unset `DBUS_SESSION_BUS_ADDRESS`.
3. SDK readiness is credential-only: omnigent never checks that the extra is installed (`harness_readiness.py:286`). A missing
   extra shows up only as an import error on the first turn.
4. The cursor-sdk wheel is 1.7.0, not the inventory's "0.1.x" (omnigent requires `>=0.1.7`).

Not checked: a real turn (paid services); the cursor failure text past the bridge (offline); whether the `dirname` failure also
happens under the real `omni` wrapper PATH (the patch is harmless either way); aarch64.
