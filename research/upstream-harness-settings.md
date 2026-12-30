# Upstream omnigent: harness settings and model menus

Research for #40 (part of map #38). Read on 2026-12-29 against omnigent-ai/omnigent at tag
`v0.27.0` (`243ad3ce`) and `main` (`c497ada6`, 2026-12-30), plus the installed 0.27.0 package
(`/nix/store/irbd2hhfknzydb85jzqnajr7jwzjgiyf-omnigent-env/.../site-packages/omnigent`).
Links: `T/` = `https://github.com/omnigent-ai/omnigent/blob/v0.27.0/`.
Nothing was posted upstream.

## 1. What upstream has, plans or accepts

### Per-harness settings editing in the web UI

There is no editor upstream, and no open issue or PR asks for one for harness config files.

- **Settings → Harnesses is read-only for launch config.** PR [#9019](https://github.com/omnigent-ai/omnigent/pull/9019)
  (merged 2026-10-05, closes [#9018](https://github.com/omnigent-ai/omnigent/issues/9018)) added the read-only
  launch settings. PR [#9283](https://github.com/omnigent-ai/omnigent/pull/9283) (merged 2026-10-06) turned them into
  the one "Startup configuration" block (Command, Environment, Arguments). PR
  [#10459](https://github.com/omnigent-ai/omnigent/pull/10459) retired the `harness_settings_ui` flag, so the page is on for everyone.
  **It covers only `claude-native` and `codex-native`:** `SUPPORTED_HARNESSES = {"claude-native", "codex-native"}`
  ([T/omnigent/host/harness_startup.py#L20](https://github.com/omnigent-ai/omnigent/blob/v0.27.0/omnigent/host/harness_startup.py#L20)).
  For any other harness the route returns 404 and the web hides the block. The map note in #38 ("shows a read-only Startup
  configuration") is true for those two only.
- **The writes that do exist go through the host.** None of them edits a harness's own config file:
  - MCP on/off: `PUT /v1/hosts/{id}/mcp-servers/enabled` ([T/omnigent/server/routes/mcp_servers.py#L125](https://github.com/omnigent-ai/omnigent/blob/v0.27.0/omnigent/server/routes/mcp_servers.py#L125)).
    It stores host-owned disable state that is applied at launch (`omnigent/mcp_disabled_servers.py` docstring).
  - login, logout, credential, install, refresh: `POST /v1/hosts/{id}/harnesses/{harness}/...` (`omnigent/server/routes/hosts.py`, about lines 2078–2531 on main).
- **The closest proposals all went stale.**
  - [#4496](https://github.com/omnigent-ai/omnigent/issues/4496) "harness settings (e.g. Claude settings.json) in a custom agent": closed as not planned by the stale bot, with no maintainer decision.
  - [#7134](https://github.com/omnigent-ai/omnigent/issues/7134) "Fleet config control plane" (per-host providers, per-agent model pins): closed as not planned (stale).
    Its implementation PR [#7256](https://github.com/omnigent-ai/omnigent/pull/7256) is still **open**: `stale`, `waiting-for-review`, no maintainer review.
    It edits `~/.omnigent/config.yaml` providers and agent-spec pins, not harness config, through a generic `host.provider_op` frame.
    It is the nearest design precedent for a host-side config write: it validates with the runtime's own parser, backs up as `*.bak-<epoch>` before every write, redacts secrets, and allows no arbitrary-path writes.
  - [#18184](https://github.com/omnigent-ai/omnigent/issues/18184) / PR [#18190](https://github.com/omnigent-ai/omnigent/pull/18190) (open): harness versions and update, in Settings → Harnesses.
- **No public roadmap.** Discussion [#1434](https://github.com/omnigent-ai/omnigent/discussions/1434) "Omnigent Roadmap Discussion" is a wish list with no maintainer plan.
  CONTRIBUTING.md says the priority ranking "is a triage aid, not a delivery promise or roadmap commitment".

### Model menus for more harnesses

There is a lot of community work here, but almost none of it is merged. The pattern: stale bots close the issues, and the PRs wait without review.

| Harness | Pre-launch (new chat) | In-session | Upstream work |
| --- | --- | --- | --- |
| claude, codex, cursor, pi, devin, claude-sdk | host handler exists | yes (claude, codex, cursor, devin, pi) | shipped |
| kiro | **none** (no host branch, no `modelPicker`) | runner route + `kiro` picker kind | — |
| opencode | **none** | runner route + `opencode` picker kind ([#2518](https://github.com/omnigent-ai/omnigent/issues/2518), PR [#2519](https://github.com/omnigent-ai/omnigent/pull/2519) merged) | issue [#9392](https://github.com/omnigent-ai/omnigent/issues/9392) open (stale); PR [#7502](https://github.com/omnigent-ai/omnigent/pull/7502) open, `waiting-for-review`. A 2026-12-23 contributor comment says it needs rework for OpenCode 2 (`list_opencode_cli_model_options` was removed in #8513) |
| hermes | **none** | **none** | issue [#7632](https://github.com/omnigent-ai/omnigent/issues/7632) closed as not planned (stale, 2026-12-05); PR [#7633](https://github.com/omnigent-ai/omnigent/pull/7633) still open (`stale`, `needs-demo`, `waiting-for-review`, no maintainer review). Earlier PR [#1971](https://github.com/omnigent-ai/omnigent/pull/1971) closed unmerged |
| antigravity, grok (ACP) | none | ACP curated list only | bug [#18123](https://github.com/omnigent-ai/omnigent/issues/18123) open; PR [#18051](https://github.com/omnigent-ai/omnigent/pull/18051) open (conflicting); PRs [#15203](https://github.com/omnigent-ai/omnigent/pull/15203), [#7288](https://github.com/omnigent-ai/omnigent/pull/7288) open |
| generic ACP | curated only ([#6694](https://github.com/omnigent-ai/omnigent/issues/6694) done) | curated or agent-advertised | [#13960](https://github.com/omnigent-ai/omnigent/issues/13960) open (discovery from ACP `models` / `configOptions`) |
| copilot | none | none | [#16042](https://github.com/omnigent-ai/omnigent/issues/16042) / PR [#16043](https://github.com/omnigent-ai/omnigent/pull/16043), [#18751](https://github.com/omnigent-ai/omnigent/issues/18751) open |
| goose, qwen, kimi | none | none | none found |

Related:

- [#2734](https://github.com/omnigent-ai/omnigent/issues/2734) proposed one session-independent `GET /v1/harnesses/{harness}/models`. Closed as not planned (stale).
- PR [#13192](https://github.com/omnigent-ai/omnigent/pull/13192) (open) teaches `model_catalog.py` about the native OpenCode, Hermes and Kiro catalogs.

**Hermes design already worked out upstream (PR #7633, unmerged):**

- Read `~/.hermes/config.yaml` `model.default` / `model.provider` plus `~/.hermes/cache/model_catalog.json`, with no subprocess.
- Forward `model_override` to `--model` (provider qualifier stripped) and `reasoning_effort` to `--reasoning` (`none…ultra`). User pass-through args win.
- Files: `omnigent/harnesses/hermes_native/models.py`, `omnigent/host/connect.py`, `omnigent/runner/native/orchestration.py`, `web/src/lib/nativeCodingAgents.ts`, `web/src/shell/NewChatDialog.tsx`, `web/src/components/HarnessConfigControls.tsx`, `web/src/lib/newChatPickerCache.ts`, plus tests.

On `main`, `_auto_create_hermes_terminal` still passes no model (`omnigent/runner/native/orchestration.py` about line 4341).

**Hermes caveat that matters for "every setting":** hermes-native runs each session in a per-session `HERMES_HOME`.
It copies only these keys of the user's `~/.hermes/config.yaml`:
`_config_version, model, providers, custom_providers, fallback_providers, credential_pool_strategies`
(`_USER_CONFIG_KEYS`, `omnigent/harnesses/hermes_native/bridge.py:275` in 0.27.0).
Every other Hermes setting in the user config does not reach an omnigent session today.
PR [#16396](https://github.com/omnigent-ai/omnigent/pull/16396) (open, closes [#16395](https://github.com/omnigent-ai/omnigent/issues/16395)) widens the list with `plugins` and `telemetry`.

## 2. How the pieces are built, and where to extend them

### Settings → Harnesses (`web/src/pages/settings/`)

`SettingsHarnessesSection.tsx` and `HarnessCatalog.tsx` are byte-identical between v0.27.0 and main.

- The list of harnesses comes from `NATIVE_CODING_AGENTS` in `web/src/lib/nativeCodingAgents.ts` (L111; hermes at L268).
  It does not come from the server ([#13468](https://github.com/omnigent-ai/omnigent/issues/13468) / PR #13471 added curation filtering).
- The per-harness page is `HarnessDetail` (L738). For harnesses with an inventory, it renders `HarnessCatalog`, which has tabs:
  MCP servers / Skills / Plugins plus a **Settings** tab (`?tab=settings`).
  The `settings` node is the credential card + `<StartupSettings>`.
  Otherwise it renders the header, the credential card and `<StartupSettings>` directly.
- `StartupSettings` (L1068) calls `useHarnessStartup` (`web/src/hooks/useHosts.ts` L706). It returns `null` on 404 and shows an update-host hint on 501.
- **Extension point:** a new settings card goes into the `settings` node of `HarnessDetail`, next to `StartupSettings`.
  It shows up in both layouts with no other change.
  The card IDs belong in the settings search catalog (`web/src/pages/settings/search/`). `settingsPageAudit.test.tsx` audits unowned controls.

### Startup config (`omnigent/harness_startup_config.py`)

- This is a leaf resolver for the `harness:` key in **user** `~/.omnigent/config.yaml`.
  The key is either a scalar default or `{default, <id>: {command, args, app_server?}}`.
  Project config may set only `harness.default`.
- Precedence for `command`: `--command` flag > `OMNIGENT_<NAME>_PATH` env > config > built-in default.
- Precedence for `args`: config base, then CLI pass-through appended after it.
- Validation is warn-and-skip, so a malformed entry never crashes. The parser accepts only `command`, `args` and `app_server` (codex-native).
- **Extension point:** `_parse_override_entry` / `_HarnessOverride`. A per-harness `settings:` (or similar) sub-key would be parsed here.
  It holds launch plumbing, not harness preferences, so nothing upstream maps it to a harness's own config file.
- On main, the docstring for `app_server` was widened: the wrapper now also covers model and account probes and titles (PR #19510). The code is otherwise unchanged.
- **Read path:**
  `omnigent/host/harness_startup.py` (`describe_harness_startup`, `HarnessStartup` pydantic model, strict)
  → host frame `host.harness_startup` (capability `CAP_HARNESS_STARTUP`, `omnigent/host/frames.py`)
  → `GET /v1/hosts/{host_id}/harnesses/{harness}/startup` (`omnigent/server/routes/harness_startup.py`, owner-only, 15 s timeout, 404/501/502/504).
  Adding a harness means extending `SUPPORTED_HARNESSES` and the per-harness branches in `describe_harness_startup`, which hard-codes the claude and codex env-vs-config ordering.

### Model options: three separate paths

1. **Pre-launch (new-chat picker):**
   web `GET /v1/hosts/{host_id}/harnesses/{harness}/model-options` (`omnigent/server/routes/hosts.py` L1202)
   → `request_host_model_options` (`omnigent/server/routes/_host_model_options.py`, frame `host.model_options`)
   → host `HostConnection._handle_model_options` (`omnigent/host/connect.py` L5395 in 0.27.0, L5713 on main).
   That handler is an `if` chain: codex-native, pi/pi-native, devin-native, cursor-native, claude-sdk, claude-native.
   Anything else gets `status="failed", error="model options are unsupported for harness ..."`.
   **Extension point:** add a branch there and return `HostModelOptionsResultFrame(models=with_source(rows))`.
   The web side also needs `capabilities: [..., "modelPicker"]` on the harness's `NATIVE_CODING_AGENTS` row (that flag gates the Edit menu, via `agentHasModelSettings` in `web/src/shell/NewChatDialog.tsx`).
   It also needs a picker-cache field in `web/src/lib/newChatPickerCache.ts`, and the runner launch path must turn `model_override` / `reasoning_effort` into CLI flags.
   A sandbox variant exists at `/v1/sandbox-providers/{provider}/harnesses/{harness}/model-options` (`omnigent/server/routes/sandbox_inference.py` L174).
2. **In-session (runner):** `GET /v1/sessions/{session_id}/model-options` (`omnigent/runner/model_option_routes.py` L368).
   It dispatches on `_session_harness_name` to claude, codex/opencode, cursor, kiro or devin. Anything else returns `{"models": []}`.
   There are also deprecated per-harness alias routes ("remove in 0.11.0").
   **Extension point:** add a branch and a handler in `register_model_option_routes`.
3. **Server snapshot (what the UI reads in a session):** the server does not proxy a route for this.
   It embeds `model_options` in the session snapshot through `_fetch_model_options` (`omnigent/server/routes/_sessions/orchestration.py` L17653).
   That function keys off the session's wrapper label through `_MODEL_OPTIONS_ENDPOINT_BY_WRAPPER` (`omnigent/server/routes/_sessions/common.py` L1135).
   It caches the runner's answer, serves stale entries while it re-fetches, and backs off after failures.
   Pi uses pushed options, and ACP uses curated or pushed options.
   **Extension point:** a new wrapper label → endpoint entry in that map.
   The web side must also return a picker kind for the wrapper in `modelPickerKindForConv` (`web/src/lib/composerCapabilities.ts` L111).

## 3. What a PR to upstream must include

From [CONTRIBUTING.md](https://github.com/omnigent-ai/omnigent/blob/main/CONTRIBUTING.md),
[`.github/pull_request_template.md`](https://github.com/omnigent-ai/omnigent/blob/main/.github/pull_request_template.md) and
[`.github/copilot-instructions.md`](https://github.com/omnigent-ai/omnigent/blob/main/.github/copilot-instructions.md):

- **DCO, not a CLA:** every commit needs `Signed-off-by:` (`git commit -s`) with your real name. Pseudonymous contributions are refused, and a DCO check blocks the merge.
- **Issue first:** a contributor PR that fixes a bug, adds a feature or changes the UI must reference an issue (`Closes #N`, or `Part of #N` for a partial change). A bare `#N` does not count.
  Without one, a bot adds `needs-issue` and closes the PR after 7 days.
  Pure refactor, docs and test/CI PRs are exempt. "For larger changes, open an issue first."
  Feature issues use the `feature_request.yml` form (blank issues are disabled). Its harness dropdown already lists Hermes.
  Questions go to Discussions.
- **Template:** keep every section: Related issue, Summary, Test Plan, Demo, Type of change, Test coverage, Coverage notes, Release notes (exactly one box), Changelog.
  UI changes **must attach a screenshot or video** in Demo; a bot adds `needs-demo` otherwise (this happened to #7633). One issue per PR.
- **Tests:**
  - A behaviour change under `omnigent/` ships a unit test in the matching `tests/<area>/` suite.
  - A PR that adds **new user-facing functionality must include at least one e2e happy-path test** under `tests/e2e/`.
  - Frontend-only changes: a colocated Vitest test; Playwright tests in `tests/e2e_ui/` are only for flows that unit tests can't cover.
- **Checks:** `ruff check` + `ruff format --check`, `pyrefly check`, `pytest`, `pre-commit run --all-files` and custom lints (`python -m dev.lint.custom_lint`).
  Web: `pnpm run lint && pnpm run type-check && pnpm run build`.
  `openapi.json` drift is tested, so regenerate it when you add a route.
  Passing CI stays valid for 24 h.
- **Review state labels:** a PR sitting in `waiting-on-author` for 7 days is closed. Any PR with 60 days of no activity is marked `stale` and closed 14 days later; `/reopen` brings it back.
  Issues: 30 days to `stale`, then 14 more days to close.
  Maintainer-authored PRs need no issue.
  CODEOWNERS approval applies only to DB migrations and CODEOWNERS itself.
- License: Apache-2.0.

## 4. What this means for #38 (observations, not decisions)

- Upstream already has the plumbing for model menus. Each new harness needs roughly four touch points: a host branch, a `modelPicker` flag, a runner route branch or launch flags, and a picker kind.
  The Hermes and OpenCode versions are already written as open PRs #7633 and #7502. A flake patch could take them instead of new code, but both need a rebase, and #7502 also needs an OpenCode 2 rework.
- Community PRs in this area tend to stall without review. The only merged Settings → Harnesses work (#9019, #9283) came from a maintainer (`hzub`).
  Expect a long upstream timeline. Plan for the local patches to live for a while.
- "Every setting" has no upstream precedent. The nearest write design is #7256: a host frame plus a validated, backed-up file write.
  For Hermes, the per-session `HERMES_HOME` allowlist means settings written to `~/.hermes/config.yaml` may not reach sessions at all.

## Unknowns

- Whether maintainers would take a "harness config editor". Nothing upstream says yes or no, and the related issues closed through staleness, not decisions. Asking would need an upstream issue, which this research did not open.
- Why #7633 and #7502 got no maintainer review. No comment explains it.
- Exact line numbers on `main` for `hosts.py` and `connect.py`: these files changed after v0.27.0. Line numbers above are for v0.27.0 unless noted.
