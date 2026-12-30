# PROTOTYPE findings: hermes as a flake package (issue #15)

This is a throwaway prototype. `flake.nix` exposes three packages:

- `upstream`: NousResearch/hermes-agent `v1.1.2`, `default.override { version = "1.1.2"; }`
- `upstream-unpatched`: the same flake with no override
- `llm-agents`: numtide/llm-agents.nix `4a9b839e`, `hermes-agent`

Neither input uses `follows`. `probe.py` calls omnigent 0.27.0's own readiness code, and with `--turn` it runs one turn through omnigent's headless hermes executor. `ollama-config.yaml` is the `~/.hermes/config.yaml` that turn uses.

Everything was run on 2026-12-29 on an x86_64-linux host with Nix 2.35.6 and the host's default substituters (cache.nixos.org, cache.nixos-cuda.org, nix-community.cachix.org). `accept-flake-config = false` stayed as it was, so llm-agents' `nixConfig` (cache.numtide.com) was ignored. Nothing was added or trusted, and no nix config was changed.

Rerun it:

```sh
nix build ./prototype/hermes#llm-agents        # or #upstream
env -i HOME=$(mktemp -d) PATH=<hermes>/bin:<tmux>/bin:/run/current-system/sw/bin \
  $(nix eval --raw .#default.venv)/bin/python -I prototype/hermes/probe.py [--turn]
```

For `--turn`, copy `ollama-config.yaml` to `$HOME/.hermes/config.yaml` first.

## Results

| | (1) upstream flake + `version = "1.1.2"` | (2) llm-agents `hermes-agent` |
|---|---|---|
| Eval | OK (`hermes-agent-1.1.2`). Unpatched evaluates to `hermes-agent-0.0.0` | OK (`hermes-agent-1.1.2`) |
| Build (local, cold, default caches) | OK, **108 s** wall. 334 derivations built, 357 paths (650 MiB) fetched | OK, **174 s** wall. 37 derivations built (nemo-relay Rust/maturin, pnpm frontends, pytest runs), 185 paths (633 MiB) fetched |
| Closure | **2.3 GiB**, 366 paths (the `default` = "full" variant) | **2.5 GiB**, 504 paths |
| Paths shared with omnigent's closure | 0 (different nixpkgs pin) | 0 |
| `hermes --version` | `Hermes Agent v1.1.2 (2026.9.24) · upstream d8778557`, Python 3.14.8. Takes **2.1–2.9 s** because it does a network update check and prints "Update available" | `Hermes Agent v1.1.2 (2026.9.24) · upstream d8778557`, Python 3.14.10. Takes **0.17 s**, with no update check |
| omnigent version probe | `1.1.2` | `1.1.2` |
| omnigent readiness | `hermes`, `hermes-native` and `native-hermes` all `True` (unpatched: all `version-too-low`, probe `0.0.0`) | all `True` |
| Turn on local Ollama (`qwen4:35b-a3b`) via omnigent's `HermesExecutor` | **Yes**: `TextChunk('PONG')`, then `TurnComplete`, 13.7 s | **Yes**: `TextChunk('PONG')`, then `TurnComplete`, 8.1 s |
| `hermes update` | Refuses: "This Hermes runs from the Nix store … Update through your flake" | Same refusal |
| First turn's writes to `$HOME` | `~/.hermes` (24 MB), including **4 plugins downloaded from the network** (`plugins/{google,hermes-mobile-app-connector,qqbot,weixin}`, from `hermes-assets.nousresearch.com/api/plugin-catalog.json`, 15.7 s). It also rewrites `config.yaml` to record them | `~/.hermes` (29 MB): sessions, state.db, kanban.db, caches, logs. **No plugin download**, because the wrapper sets `HERMES_DISABLE_LAZY_INSTALLS=1` |
| Leftover processes | `hermes gateway run --quiet --idle-exit --sessions-only`, plus a `default_plugins` installer that outlived the turn (I killed them) | `hermes gateway run … --idle-exit` outlived the turn (I killed it) |

## How omnigent probes hermes (0.27.0, `$O` = the venv's `site-packages/omnigent`)

- **Spec:** `onboarding/harness_install.py:417-424`, `HERMES_KEY`. It looks for binary `hermes` and sets `min_version = _HERMES_MIN_VERSION = "0.17.0"` (`:140`). Its `install_command` auto-runs the curl installer (`:422`).
- **Readiness:** `configured_harness_map()` (`onboarding/harness_readiness.py:1126`) is what the host daemon reports (`host/connect.py:4697,6013`). For `hermes`, `hermes-native` and `native-hermes` it calls `_installer_only_availability(HERMES_KEY)` (`:265-266`, `:940`), then `_binary_availability_reason`. That function runs `harness_cli_installed(..., timeout=READINESS_CLI_PROBE_TIMEOUT_S = 10.0)` (`harness_install.py:930`; `harness_readiness.py:954-972`). The probe runs `<hermes> --version`, takes the first `\d+\.\d+\.\d+` (`_VERSION_RE`, `:881`), and compares it to the floor. A lower version gives `version-too-low`; a timeout gives `cli-unresponsive`. Native ids also need tmux (`_with_tmux_requirement`).
- **The `GET /v1/harnesses` route has no availability.** It returns the static catalog (`server/routes/harnesses.py`), so I probed `configured_harness_map()` directly instead of starting a second server next to the owner's.
- **Turn path:** `inner/hermes_executor.py` runs `hermes chat -q <msg> -Q --source tool [-m model]`. When `RUNNER_SERVER_URL` and a conversation id are set, it gives each session a `mkdtemp` `HERMES_HOME` and copies only `model`/`providers`/… from `~/.hermes/config.yaml` into it (`harnesses/hermes_native/bridge.py:274-301`). In this prototype neither was set, so hermes read `$HOME/.hermes` directly. The policy hooks and the omnigent MCP server were therefore not exercised.

## Recommendation: route (2), llm-agents.nix `hermes-agent`

1. **The version is right with no override.** In route (1), `version` is a free string next to the input pin. The tag's own `pyproject.toml` says `version = "1.0.6"` at `v1.1.2`, so the version can't be derived from the source either. A Renovate/`nix` bump of `flake.lock` that misses the string would make hermes report a stale version (or 0.0.0 if the override is dropped). Nothing would fail; readiness would just show it as too low or too old.
2. **It is Nix-hardened where it matters to omnigent.** `HERMES_DISABLE_LAZY_INSTALLS=1` means no network plugin downloads into `~/.hermes`. Under omnigent this matters more than it did here, because the server path gives every session a fresh `mkdtemp` `HERMES_HOME`. **Inferred, not run:** route (1) would then repeat the ~16 s plugin download on every session. Its `--version` is also 15× faster. Route (1)'s 2–3 s network check is inside the 10 s readiness timeout, but slow or absent network risks `cli-unresponsive` (also inferred).
3. **It builds in about 3 min locally without numtide's cache**, so the cache is optional. Users may add cache.numtide.com themselves; the flake should not.

Costs of route (2): it is a third-party, 807-line hand-written derivation (overrides for `anthropic`, `nemo-relay`, …); its closure is 0.2 GiB bigger; and it brings in a second nixpkgs. Route (1) is upstream-owned and could be fixed by wrapping it with `HERMES_DISABLE_LAZY_INSTALLS=1` and keeping the version string in lockstep (not tested). Without `follows`, neither route shares a single store path with omnigent's closure. Adding `follows = "nixpkgs"` would dedupe, but it loses llm-agents' tested pin and cache. I did not try it.

Sketch for the real flake:

```nix
inputs.llm-agents.url = "github:numtide/llm-agents.nix";   # no follows: keep its tested nixpkgs
# packages.${system}.hermes = llm-agents.packages.${system}.hermes-agent;
```

## Pattern for kimi, jcode and genie

The same contract applies to every in-flake harness:

1. Expose it as `packages.x86_64-linux.<omnigent stem>`, with `meta.mainProgram` set to the binary omnigent resolves on PATH (`kimi`, `jcode`, `genie`).
2. Pin the version and hash in one `callPackage` file.
3. Add an `installCheck` asserting that `--version` prints `${version}`. This is the check that catches the hermes 0.0.0 trap.
4. Disable the vendor's self-update in the wrapper.
5. Add a flake check that runs `probe.py`, i.e. omnigent's own `configured_harness_map()`, with `PATH=<pkg>/bin` and asserts readiness `True`.

The sketches below are unbuilt; the hashes come from the vendor-artifacts research (#14).

```nix
# kimi: npm tarball (no deps) on nodejs_24
{ stdenvNoCC, fetchurl, nodejs_24, makeWrapper }:
stdenvNoCC.mkDerivation (f: {
  pname = "kimi-code"; version = "2.11.1";
  src = fetchurl { url = "https://registry.npmjs.org/@moonshot-ai/kimi-code/-/kimi-code-${f.version}.tgz"; hash = "sha512-…"; };
  nativeBuildInputs = [ makeWrapper ];
  installPhase = ''
    mkdir -p $out/lib/kimi && cp -r . $out/lib/kimi
    makeWrapper ${nodejs_24}/bin/node $out/bin/kimi --add-flags $out/lib/kimi/dist/main.mjs \
      --set KIMI_CODE_NO_AUTO_UPDATE 1
  '';
  doInstallCheck = true;
  installCheckPhase = "HOME=$TMPDIR $out/bin/kimi --version | grep -F ${f.version}";
  meta.mainProgram = "kimi";
})

# jcode: checksummed glibc ELF; drop the LD_LIBRARY_PATH launcher, patchelf the .bin
{ stdenv, fetchurl, autoPatchelfHook }:
stdenv.mkDerivation (f: {
  pname = "jcode"; version = "1.12.0";
  src = fetchurl { url = "https://github.com/1jehuang/jcode/releases/download/v${f.version}/jcode-linux-x86_64.tar.gz"; hash = "sha256-…"; }; # = SHA256SUMS
  nativeBuildInputs = [ autoPatchelfHook ];
  installPhase = "install -Dm755 jcode-linux-x86_64.bin $out/bin/jcode";
  # same installCheckPhase / meta.mainProgram; self-update has no documented off switch (open question)
})

# genie: static tree, keep the layout (genie walks up to genie-package.json); unfree
#   installPhase = "mkdir -p $out/libexec/genie $out/bin && cp -r . $out/libexec/genie && ln -s $out/libexec/genie/bin/genie $out/bin/genie";
#   meta.license = lib.licenses.databricks-license;
```

llm-agents.nix also ships `kimi-code` and `jcode` from source. If hermes comes from llm-agents anyway, taking those two from the same input costs nothing extra and leaves only genie to write by hand. That choice belongs to #21.

## Surprises

- At tag `v1.1.2`, upstream's `pyproject.toml` still says **1.0.6**, and the Python store path is named `hermes-agent-1.0.6`. Only the install stamp carries 1.1.2.
- Upstream's `--version` treats a Nix install as branch `main`. It ran a network check and reported "Update available", meaning main is ahead of the tag.
- A one-shot `hermes chat -q` leaves a `hermes gateway … --idle-exit` daemon running after the turn on **both** routes. omnigent does not reap it.
- omnigent's `configured_harness_map()` probes **every** harness CLI on PATH. With `/run/current-system/sw/bin` on PATH it ran the host's `claude`, which wrote `~/.claude.json` and `~/.claude/` into the scratch HOME. This explains the stray `~/.claude` noted in #7. It is omnigent's doing, not hermes'.

## Not checked

- A full omnigent server and session (policy hooks, per-session `HERMES_HOME`, `hermes-native` in tmux). That needs a second server isolated from the owner's on 6767, or a VM.
- The upstream `minimal` variant (a smaller closure), route (1) with a `HERMES_DISABLE_LAZY_INSTALLS` wrapper, and `follows = "nixpkgs"` on either route.
- Builds of the kimi, jcode and genie sketches.
