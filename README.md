# omnigent-nix

[omnigent](https://github.com/omnigent-ai/omnigent) packaged for NixOS (x86_64-linux), built
from the PyPI release with uv2nix and working on tmpfs-root impermanence hosts such as
[itera](https://github.com/lcleveland/itera). omnigent is alpha and breaks weekly, so this flake
pins exactly one tested release; the version is the `omnigent==X` line in `pyproject.toml`.

## Use

```nix
{
  inputs.omnigent-nix = {
    url = "github:lcleveland/omnigent-nix";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # in a NixOS configuration:
  imports = [ inputs.omnigent-nix.nixosModules.default ];
  programs.omnigent.enable = true;
}
```

Run `omni`; it starts its own host daemon and local server (http://127.0.0.1:6767) and
`omni stop` stops them, or turn on `programs.omnigent.service` to keep them running.

Commands that can't work on a Nix install are removed from this build: `setup`, `upgrade`/`update`,
`uninstall`, `doctor`, `host enable`/`disable` (the service option replaces them). Nothing in
omnigent can install a harness: you enable it with `programs.omnigent.harnesses`, then set its key
in the web UI under **Settings → Harnesses** (Claude, Codex and Pi keys; other harnesses use their
own login or an env var). The module turns on omnigent's `harness_install` feature for that panel;
its install actions are patched out at build time.

Outputs: `packages.x86_64-linux.{default,omnigent}` (plus the in-flake harnesses `kimi-code`,
`jcode`, `genie`, `github-copilot-cli`, `hermes-agent`), `overlays.default` (`pkgs.omnigent`),
`nixosModules.default`, `checks`, `formatter`.

## Options

- `programs.omnigent.package`: the omnigent build (defaults to this flake's).
- `programs.omnigent.features`: `OMNIGENT_FEATURES` names, e.g. `[ "factory" "-claude_osc_status" ]`.
  Defaults to a starting set of betas (Factory, Canvas, usage pages, the new sidebars); setting it replaces that set.
  They are validated against the packaged release when you rebuild, so a flag an update removed
  fails `nixos-rebuild` instead of omnigent's startup. Changes apply after you log in again.
  Exporting `OMNIGENT_FEATURES` by hand overrides this and restarts the daemon.
- `programs.omnigent.harnesses.<family>.{enable,package}`: see [Harnesses](#harnesses).
- `programs.omnigent.harnesses.<family>.settings`: Nix defaults for a harness's own settings, in its
  format. codex (`/etc/codex/config.toml`) and qwen (`/etc/qwen-code/system-defaults.json`) take
  them system-wide: they apply outside omnigent too. devin, opencode, kimi and hermes take them in
  `/etc/omnigent/<family>.{json,toml,yaml}`, which apply only inside omnigent sessions (omnigent
  merges them when it builds the session config; opencode and hermes sessions leave out the keys
  the session owns, such as hooks, MCP servers, permissions and hermes's messaging gateways; kimi's reach only interactive kimi sessions, not
  headless `kimi -p` or governed ACP runs). All sit under each user's own file, so edits in the
  web UI or the harness win. Project files, `-c` flags and omnigent's session `model` can also
  beat them. Every other family fails eval ("Nix defaults unavailable"); set those
  in the web UI. No secrets: the Nix store is world-readable, so API keys, tokens and every value
  under an `env` or `headers` map are refused at eval (name a variable with `env_key` and the like
  instead). qwen lists at its concat/union merge paths (`permissions.allow`, `hooks.*`, …) are
  refused too, because users could never remove them.
- `programs.omnigent.localProvider.default` (default `"auto"`): the local OpenAI-compatible server
  omnigent detects and routes harnesses to. `auto` takes the first that answers, in the order
  `ollama`, `vllm`, `lmstudio`, `llamacpp`; naming one probes only that one.
  `programs.omnigent.localProvider.ports.<kind>` sets where each listens on 127.0.0.1 (defaults
  11434, 8000, 1234, 8080). See [Local provider](#local-provider).
- `programs.omnigent.harnesses.<family>.localProvider` (default `true`, for the families in the
  [Local provider](#local-provider) table): set it `false` to keep that harness off the local provider.
- `programs.omnigent.terminalTheme` (default `"dark"`) and `programs.omnigent.trustWorkspace`
  (default `true`): see [First run](#first-run).
- `programs.omnigent.service.{enable,users,startAtBoot}`: a systemd user service running
  `omni host-service-entry --local` for the listed `users` (required). It starts at login, or at
  boot with `startAtBoot = true` (enables linger for those users; keyring keys can't be read until
  they log in). A rebuild that changes omnigent or the enabled harnesses restarts it, ending any running turns.
  A hand-run `omni` uses the service's daemon.
- `programs.omnigent.persistedHomePaths` (read-only): `[ ".omnigent" "omnigent-projects" ]`.

The `omni`/`omnigent` wrappers default the update check and telemetry to off
(`OMNIGENT_NO_UPDATE_CHECK=1`, `DO_NOT_TRACK=1`, only for omnigent; export them to override).
Update by bumping the flake. A running daemon keeps the flags it started with until `omni stop`. tiktoken caches its encoding in `/tmp`, so
on a tmpfs root it is downloaded again after each reboot (first use offline fails); don't point
`TIKTOKEN_CACHE_DIR` into the Nix store.

## Impermanence

All durable omnigent state lives in `~/.omnigent` (persist the whole directory: `chat.db` keeps
WAL files beside it); new web-UI projects go in `~/omnigent-projects`. Wire the list into your
persistence, for example on itera:

```nix
itera.impermanence.users.<name>.directories = config.programs.omnigent.persistedHomePaths;
```

(Not `itera.impermanence.homes.directories = ...`: that replaces itera's curated home list.)

or with plain nix-community/impermanence:

```nix
environment.persistence."/persist".users.<name>.directories = config.programs.omnigent.persistedHomePaths;
```

Don't also list `.omnigent` yourself: impermanence fails on duplicate paths.

Harness settings you change in the web UI live in each harness's own config dir (`~/.codex`,
`~/.config/opencode`, ...). `programs.omnigent.harnessHomePaths` lists those dirs for the
harnesses you enabled. It's separate from `persistedHomePaths` because impermanence rejects
duplicate dirs and you may already persist some. Drop those first (itera already persists
`~/.claude`):

```nix
itera.impermanence.users.<name>.directories =
  config.programs.omnigent.persistedHomePaths
  ++ lib.subtractLists [ ".claude" ] config.programs.omnigent.harnessHomePaths;
```

These dirs hold credentials and session logs, so persisting them keeps those too. `~/.claude.json`
is a file and isn't covered.

Secrets: with a secret service running (itera enables gnome-keyring, persisted under
`~/.local/share`) provider keys go to the keyring; without one, to `~/.omnigent/secrets.json`.
While the keyring is reachable omnigent ignores that file, so a key saved over SSH is not seen
from the desktop and the reverse.

## Harnesses

Turn on any harness omnigent supports; its binary goes on the system `PATH` and, for SDK
harnesses, its SDK is built into omnigent. Unfree ones need your `allowUnfree` (nothing is
allow-listed for you).

```nix
programs.omnigent.harnesses = {
  claude.enable = true;
  opencode.enable = true;
};
```

| family | package (default) | binary |
|---|---|---|
| claude | nixpkgs `claude-code` (unfree) | `claude` |
| codex | nixpkgs `codex` | `codex` |
| pi | nixpkgs `pi-coding-agent` | `pi` |
| opencode | nixpkgs `opencode` | `opencode` |
| qwen | nixpkgs `qwen-code` | `qwen` |
| goose | nixpkgs `goose-cli` | `goose` |
| kimi | this flake, `kimi-code` | `kimi` |
| hermes | llm-agents.nix `hermes-agent` | `hermes` |
| cursor | nixpkgs `cursor-cli` (unfree; CLI only, no SDK yet) | `cursor-agent` |
| kiro | nixpkgs `kiro-cli` (unfree) | `kiro-cli` |
| antigravity | nixpkgs `antigravity-cli` (unfree) + SDK | `agy` |
| devin | nixpkgs `devin-cli` (unfree) | `devin` |
| genie | this flake, `genie` (unfree) | `genie` |
| grok | nixpkgs `grok-build` (unfree) | `grok` |
| jcode | this flake, `jcode` | `jcode` |
| copilot | this flake, `github-copilot-cli` 1.0.112 (unfree) + SDK | `copilot` |

To keep harness settings on an impermanence host, see `harnessHomePaths` under
[Impermanence](#impermanence).
Changing `harnesses.<family>.package` keeps the toggle's wiring (copilot's SDK uses that CLI).

If your config already installs a harness's binary through `environment.systemPackages`,
`users.users.<name>.packages` or home-manager's NixOS module, the toggle doesn't install a second
copy. It uses yours and prints a warning naming the package it matched; the env vars still apply.
It matches on `meta.mainProgram`. It can't see `nix profile` or standalone home-manager installs,
or wrappers that drop `meta`. Your own opencode doesn't get the `TMPDIR` wrapper, and copilot's
SDK keeps its pinned CLI (off `PATH`).

First-run notes:
- antigravity needs `GEMINI_API_KEY` or one run of `agy` to log in.
- goose and qwen need a provider configured in their own config first.
- API keys exported as env vars only reach harnesses if named in `OMNIGENT_RUNNER_ENV_PASSTHROUGH`
  (comma list); keys saved through omnigent's config are unaffected.
- codex with no login or key: if a local Ollama is running, omnigent routes Codex to it and shows
  it as "Signed in". The model menu still lists Codex's built-in OpenAI models, and Ollama rejects
  them (`model ... not found`). While Ollama counts as Codex's credential, the Codex page shows no
  key button either. To add an OpenAI key, stop Ollama, reload **Settings → Harnesses → Codex**,
  use Set up, then start Ollama again (#32).
- cursor-cli also installs a generic `agent` binary.
- opencode: nixpkgs' 2.x is newer than omnigent's pin; the module sets
  `OMNIGENT_OPENCODE_SKIP_VERSION_CHECK=1` and adds it to `OMNIGENT_RUNNER_ENV_PASSTHROUGH` (if you
  set that yourself, include it). Its wrapper gives it a `TMPDIR` under `$XDG_RUNTIME_DIR`, because
  it runs a library it unpacks there and `/tmp` may be noexec.

### Local provider

Harnesses with no login or key of their own run on omnigent's detected local provider (see
`localProvider.default` and `ports`). A server counts only when it answers `GET /v1/models` with
models (Ollama: when it accepts connections), and its models fill the harness's model menu.
A harness's own credential always wins: a signed-in Claude Code, a Codex login or an OpenAI key,
a Copilot GitHub token, and so on keep the harness on that account. Nothing is written to your
own harness config; omnigent routes through what it already builds for each session.

| family | when it routes | how |
|---|---|---|
| codex | no login or key (no `localProvider` switch) | omnigent's own provider routing |
| hermes | always, unless `localProvider = false` (your `--provider`/`--model` launch args still win) | per-session `config.yaml` `model:` |
| pi | no `~/.pi/agent/auth.json` login or keyed custom provider | session `models.json` provider |
| opencode | no stored login, provider env key or provider config block | session `opencode.json` provider `local` |
| goose | no `GOOSE_PROVIDER` (env or `config.yaml`) | `GOOSE_PROVIDER=openai` + `OPENAI_HOST` env |
| qwen | no key env or `/auth` choice | `OPENAI_BASE_URL`/`OPENAI_API_KEY`/`OPENAI_MODEL` env |
| kimi | no `kimi login` or API-key provider | session `config.toml` provider `local` (interactive sessions only, not governed ACP runs) |
| copilot | no stored token, token env var or `gh` login | Copilot SDK bring-your-own-provider |

claude, jcode, grok, genie, cursor, kiro, devin and antigravity don't use it: cursor, kiro and devin
only talk to their own clouds, antigravity speaks only the Gemini API, genie owns its own config,
grok's endpoint settings are unverified, jcode has no credential check to defer to, and claude's
model menu only knows tier aliases.

The package puts nixpkgs tmux, git, uv and bubblewrap first on `PATH` (tuios's tmux shim fails
omnigent's tmux check). The SDK's bundled `claude` binary is removed (it doesn't run on NixOS).
The bubblewrap sandbox (agents with `os_env` and no `sandbox.type`) also gets `/nix/store`,
`/run/current-system` and `/etc/static` read-only, or nothing can start inside it on NixOS. So
sandboxed agents can read anything in the store: keep secrets out of it (sops-nix/agenix files
under `/run/secrets` stay hidden).

## First run

Enable a harness, pick a model and send a message: by default nothing in a session terminal waits
for a key press. Each first-run prompt gets the harness's own default (telemetry off) from the
per-session config, env or flags omnigent already builds; your own harness files are never
written, so this holds with impermanence. An answer you already gave wins.

| harness | prompt | default supplied |
|---|---|---|
| omnigent (`omnigent attach`) | "Choose your theme" | `terminalTheme` (`"dark"`; `null` shows the picker) |
| claude | onboarding (theme), folder trust, auto-mode and fullscreen offers | accepted / dismissed (upstream) |
| codex | project trust, model migration, "Sign in with ChatGPT" | trusted, acknowledged, skipped via omnigent's provider (upstream) |
| hermes | "Help improve Hermes?" | "No thanks" (set `harnesses.hermes.settings.telemetry.shared_metrics.enabled = true` to opt in) |
| pi | project trust (repos with `.pi/` resources or `.agents/skills`) | trusted (`--approve`) unless `trustWorkspace = false` |
| devin | "Do you trust the authors of this directory?" | trusted (`--respect-workspace-trust false`) unless `trustWorkspace = false` |
| goose | "Help improve goose?" | no (`GOOSE_TELEMETRY_OFF`, upstream) |
| cursor, kimi | workspace trust | accepted (upstream) |
| antigravity | onboarding wizard | marked complete (upstream) |
| qwen, opencode | none found (qwen folder trust is off by default; nixpkgs opencode has auto-update off) | n/a |
| jcode, grok, copilot, genie | none: they run over ACP/SDK, not a terminal | n/a |
| kiro | none verified (closed-source binary) | unverified |

A sign-in is the one prompt left: on the local provider (see [Local provider](#local-provider)) pi,
opencode, goose, qwen, kimi, hermes, copilot and codex start with no login. claude, cursor, kiro,
devin, antigravity, jcode, grok and genie need their own credential.

`trustWorkspace = false` brings back pi's and devin's trust prompts; claude, codex, cursor and kimi
always trust the session workspace. A trust flag in an agent's own launch args wins either way.

## Updating

Renovate opens a PR for each final omnigent release (pin and `uv.lock`) and a weekly
`flake.lock` refresh (nixpkgs harnesses, hermes via llm-agents); nightlies are skipped and nothing
auto-merges. A weekly workflow runs `nix-update` on kimi-code, jcode, genie and the web UI and opens one PR
(it needs an `UPDATE_HARNESSES_TOKEN` secret, a token that can push branches and open pull requests,
so CI runs on its PR). Read the `[Breaking]` entries in the
[CHANGELOG](https://github.com/omnigent-ai/omnigent/blob/main/CHANGELOG.md), let CI pass, merge.
The web UI is built from omnigent's source (so UI features can ship as patches); each host
fetches its ~815 MiB of npm deps at build time, about 45 s. A Renovate omnigent bump fails
the build until the UI matches; run `nix run nixpkgs#nix-update -- --flake omnigent-web-ui --version <new version>`
on the PR branch. Unmerged upstream PRs ship as patches (`pythonPatches` in `flake.nix`, `patches` in
`pkgs/omnigent-web-ui.nix`, local files in `patches/py/` and `patches/web/`): drop each when its PR merges; one that
stops applying fails the build, so rebase it or drop it. If the PR's lock is stale (CI's `uv lock --check` fails), relock:

```sh
nix shell nixpkgs#uv nixpkgs#python313 -c uv lock --upgrade-package omnigent --python-preference only-system
```

Then in your system flake (for lcleveland, itera.personal, which pulls from GitHub):
`nix flake update omnigent-nix`, push, and run `itera update` (or `nixos-rebuild`) on each host. A NixOS rollback does
not roll back `~/.omnigent/chat.db` (upstream migrates it on start); snapshot `/persist` first if
you may need to go back.
