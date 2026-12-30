# PROTOTYPE #17: opencode 2.6.7 versus omnigent's `<2.1.0` pin

Throwaway. Question: does an `opencode-native` session complete a turn on nixpkgs
opencode 2.6.7 with the version check skipped?

**Answer: yes. Use option B.** Option A (override to 2.0.32) was not needed and not tried.

## Recommendation (option B)

Put nixpkgs `opencode` on the daemon's `PATH` and set, in the environment `omni` starts from:

```
OMNIGENT_OPENCODE_SKIP_VERSION_CHECK=1
OMNIGENT_RUNNER_ENV_PASSTHROUGH=OMNIGENT_OPENCODE_SKIP_VERSION_CHECK
```

Both are needed on 0.27.0: the skip variable makes readiness/setup pass, the passthrough
carries it into the runner (the runner env is an allowlist, `host/connect.py:705`).
Upstream PR omnigent-ai/omnigent#14569 adds it to the allowlist; it is still **open, unmerged**
(last updated 2026-11-20, checked 2026-12-29). Once it ships, the passthrough can go.
If a user already sets `OMNIGENT_RUNNER_ENV_PASSTHROUGH`, the module must append, not replace.

## Runs (omnigent 0.27.0 = this flake's `.#default`, opencode 2.6.7 = nixpkgs c4761e9)

| run | env | result |
|---|---|---|
| B | skip + passthrough | turn completes: "PONG" in ~10 s; Ollama log shows `POST /v1/chat/completions` 200 |
| B, tool | skip + passthrough | `read` tool call, permission `POST .../permission/<id>/reply` 204, reply "BANANA42"; TUI pane shows the turn and `qwen4 35b-a3b Ollama` |
| no skip | neither | session `failed`: `harness_not_configured` ("harness 'opencode-native' is not configured on host ... run `omni setup`") |
| skip only | skip, no passthrough | session `failed`: `native_terminal_start_failed`; runner raises `OpenCodeVersionError: Unsupported OpenCode version 2.6.7: requires >=2.0.18,<2.1.0` (`harnesses/opencode_native/app_server.py`) |

Every opencode `/api/*` call omnigent's 2.0 client made against 2.6.7 returned 2xx:
`GET /api/info`, `GET /api/event` (SSE), `GET /api/model`, `POST /api/session`,
`POST /api/session/<id>/prompt`, `GET .../message?order=asc`, `GET .../permission`,
`POST .../permission/<id>/reply` (204), `GET .../form`. The synthesized v2 config
(`providers`, `permissions` ask-all, `plugins` omnigent-policy) was accepted. No protocol errors.
Only opencode error logged: "Failed to fetch models.dev" (no internet in the sandbox; harmless).

Not exercised: resume/fork (`snapshot_opencode_database` touches the `session_v2` table,
`bridge.py:~600`), MCP relay tools, subagents, abort/interrupt, a denied permission, the web UI.

## Surprise: noexec `/tmp` kills the TUI

The first B run used a `/tmp` with the host's mount options (`noexec`, see `findmnt /tmp`).
The opencode TUI (bun-compiled) extracts its OpenTUI `.so` into `TMPDIR` and dlopens it:
`Failed to initialize OpenTUI render library: ... /tmp/.bun-1000-<hash>.so: failed to map segment from shared object`.
omnigent then saw the tmux pane die (`tmux unavailable after 3 consecutive probes`) and deleted
the terminal resource, but the turn **still completed** through `opencode serve`. With an
exec-able `TMPDIR` the TUI works. On a host with noexec `/tmp`, the attached terminal view of
an opencode session breaks unless `TMPDIR` points somewhere exec-able. Not checked whether
2.0.32 behaves the same (likely: same OpenTUI).

## Option A notes (not attempted)

nixpkgs builds opencode from source with bun (`pkgs/by-name/op/opencode/package.nix`): a
`fetchBunDeps` fixed-output tarball plus `bun ./script/build.ts --single`. Overriding to
2.0.32 (tag `v2.0.32` exists, commit 843a6c5) needs a new `src` hash **and** a new `bunDeps`
hash, and 2.0.32 asks for bun 1.4.2 (nixpkgs has 1.4.5; the derivation already downgrades that
check to a warning). The postPatch `--replace-fail` targets may not exist in 2.0.32.

## How to rerun

`run.sh <omnigent-out> <opencode-out> <state-dir>`: runs `inner.sh` in a private
user+net+pid+mount namespace (own loopback, own `:6767`, tmpfs `/tmp`, isolated `HOME`),
bridging only Ollama in through a unix socket, so the owner's omnigent is never touched.
Env knobs: `SKIP=` (unset skip), `NOPASS=1`, `PROMPT_TEXT=...`, `DEBUG=1`.
opencode's provider config written into the test HOME (`~/.config/opencode/opencode.json`):
`providers.ollama` with `package: @opencode/ai/providers/openai-compatible`,
`settings.baseURL: http://127.0.0.1:11434/v1`, `model: ollama/qwen4:35b-a3b`; omnigent merges it
into its per-session config (`provider.py` `maybe_merge_user_provider_config`).
