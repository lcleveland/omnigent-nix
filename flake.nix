{
  description = "omnigent (alpha AI-agent meta-harness) packaged for NixOS, impermanence-friendly";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    pyproject-nix = {
      url = "github:pyproject-nix/pyproject.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    uv2nix = {
      url = "github:pyproject-nix/uv2nix";
      inputs.pyproject-nix.follows = "pyproject-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pyproject-build-systems = {
      url = "github:pyproject-nix/build-system-pkgs";
      inputs.pyproject-nix.follows = "pyproject-nix";
      inputs.uv2nix.follows = "uv2nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # hermes only. No nixpkgs follows: their hermes build is tied to their own nixpkgs pin.
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs.systems.follows = "systems";
    };
    systems.url = "github:nix-systems/default";
  };

  outputs =
    {
      self,
      nixpkgs,
      pyproject-nix,
      uv2nix,
      pyproject-build-systems,
      llm-agents,
      ...
    }:
    let
      inherit (nixpkgs) lib;
      system = "x86_64-linux"; # shortcut: x86_64-linux only (all owner hosts); add systems if a consumer needs one
      pkgs = nixpkgs.legacyPackages.${system};
      # Only for this flake's own outputs (harness packages, the copilot pin); the module builds
      # harnesses from the consumer's pkgs, under their own allowUnfree.
      pkgsUnfree = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

      workspace = uv2nix.lib.workspace.loadWorkspace { workspaceRoot = ./.; };
      webUi = pkgs.callPackage ./pkgs/omnigent-web-ui.nix { };
      # One patch per upstream PR, -p1 at the repo root (wheel paths match it); drop each when its
      # PR merges. Web UI patches go in pkgs/omnigent-web-ui.nix.
      pythonPatches = [
        # omnigent-ai/omnigent#16043: list the Copilot account models in the launch picker.
        (pkgs.fetchpatch {
          url = "https://github.com/omnigent-ai/omnigent/compare/89ab24b9fc0e11f2136cdfea0db7768a070c8571...1a04828ad3f0c318fbfd960efdf5cb4f4253c2a6.diff";
          excludes = [ "tests/*" ];
          hash = "sha256-0Mh0nca2BvypzvIZPTED8bmgm2jfaBs7U+By743ljZI=";
        })
        # omnigent-ai/omnigent#18051: antigravity and grok model pickers; web half in patches/web/.
        (pkgs.fetchpatch {
          url = "https://github.com/omnigent-ai/omnigent/compare/1307a33f2f9b31eb3cb9b636af7bb615ea9d0ed1...08014802ab78e821e300f5ff5204125e8f05f86d.diff";
          excludes = [
            "tests/*"
            "web/*"
          ];
          hash = "sha256-/HspPuAj1FtpFlGOTFw8CPpT979XzK0biaDOp+6plk4=";
        })
        # Ours, not upstream yet: jcode forwards the model the way #18051 does grok, and the host
        # lists jcode's models for New Chat.
        ./patches/py/jcode-acp-model.patch
        # omnigent-ai/omnigent#7633: hermes launch model picker, vendored because its connect.py
        # hunk only applies with fuzz, plus ours: the pick's provider goes out as --provider, and
        # with no hermes cache the list falls back to hermes's own snapshot (#38).
        # Web half in patches/web/.
        ./patches/py/7633-hermes-models.patch
        # omnigent-ai/omnigent#7502: opencode launch model picker, reworked because the PR calls a
        # lister v0.27.0 lacks. Web half in patches/web/.
        ./patches/py/7502-opencode-models.patch
        # Ours, not upstream yet: kiro launch model picker. Web half in patches/web/.
        ./patches/py/kiro-launch-models.patch
        # Ours, not upstream yet: goose, qwen and kimi model pickers (goose and qwen also switch
        # live). Web half in patches/web/.
        ./patches/py/config-launch-models.patch
        # Ours, not upstream yet: in-session model picker for Copilot. Web half in patches/web/.
        ./patches/py/copilot-session-models.patch
        # Ours, future upstream PR: /etc/omnigent/<family>.<ext> deep-merged under the user file
        # in the devin, opencode, kimi and hermes session builders (#51).
        ./patches/py/harness-defaults.patch
        # Ours, future upstream PR: the harness settings editor backend (host frame op, owner-only
        # routes, redaction, compare-and-swap writes) for map #38; web half lands separately.
        ./patches/py/harness-settings.patch
        # Ours, future upstream PR: hermes and opencode sessions get every user key but the ones
        # the session owns; governed kimi widens its allowlist (#48).
        ./patches/py/session-home-keys.patch
        # Ours, omnigent-ai/omnigent#17533 upstream: Codex on a local provider (Ollama) lists that
        # provider's models, not the OpenAI catalogue (#32).
        ./patches/py/codex-local-models.patch
        # Ours, future upstream PR: hermes routes to the detected local provider (Ollama, vLLM, LM
        # Studio, llama.cpp) and lists its models; OMNIGENT_HERMES_LOCAL_PROVIDER=0 opts out (#38).
        ./patches/py/hermes-local-provider.patch
        # Ours, future upstream PR: sessions answer hermes's unanswered shared-metrics offer with its
        # default, so the first-run picker no longer blocks the session terminal.
        ./patches/py/hermes-session-consent.patch
        # Ours, future upstream PR: the local provider kind and ports come from env, and pi, opencode,
        # goose, qwen, kimi and copilot run on it when they have no credential of their own (#38).
        ./patches/py/local-provider-detect.patch
        ./patches/py/local-provider-harnesses.patch
        # Ours: the Pi and Kimi cards read ready on the local provider, as their launches do (#38).
        ./patches/py/local-provider-readiness.patch
        # Ours, future upstream PR: zygote-forked harnesses see their own --conversation-id, so headless
        # hermes gets its per-session home (policy hooks, local provider) again.
        ./patches/py/zygote-runner-argv.patch
        # Ours, future upstream PR: first run needs no key press (terminal theme from env; pi and
        # devin trust the session workspace).
        ./patches/py/first-run-defaults.patch
        # Ours: the REPL terminal gets the first-run theme through its filtered pane env.
        ./patches/py/first-run-terminal-env.patch
        # Ours, future upstream PR: writes to a bind-mounted file (impermanence, e.g. ~/.claude.json)
        # fall back to in place instead of failing with EBUSY.
        ./patches/py/file-mount-writes.patch
      ];
      pythonSet =
        (pkgs.callPackage pyproject-nix.build.packages { python = pkgs.python313; }).overrideScope
          (
            lib.composeManyExtensions [
              pyproject-build-systems.overlays.wheel
              (workspace.mkPyprojectOverlay { sourcePreference = "wheel"; })
              # The SDK's bundled claude (~313 MiB) won't run on NixOS (stub-ld) and is only a
              # fallback when no `claude` is on PATH; users bring claude-code from nixpkgs.
              (final: prev: {
                # Append the Nix overrides (patches/: no installs, sandbox store paths) to omnigent's
                # own modules, so the daemon and server get them too; grep first so an upstream rename
                # fails the build. web-ui.py rewrites the (source-built) web UI's `omni setup` hints the same way.
                omnigent = prev.omnigent.overrideAttrs (old: {
                  postInstall = (old.postInstall or "") + ''
                    # No fuzz: a patch that no longer applies exactly fails the build. Interpolating each one copies local files to the store.
                    for p in ${lib.concatMapStringsSep " " (p: "${p}") pythonPatches}; do
                      patch -p1 -F0 --no-backup-if-mismatch -d $out/${final.python.sitePackages} -i $p
                    done
                    d=$out/${final.python.sitePackages}/omnigent/onboarding
                    for f in harness_install extra_install; do
                      for fn in $(grep -oP '^def \K\w+' ${./patches}/$f.py); do
                        grep -q "^def $fn(" $d/$f.py || { echo "omnigent $f.$fn is gone"; exit 1; }
                      done
                      cat ${./patches}/$f.py >> $d/$f.py
                    done
                    b=$out/${final.python.sitePackages}/omnigent/inner/bwrap_sandbox.py
                    grep -q '^_DEFAULT_RO_DIRS = ' $b || { echo "omnigent bwrap _DEFAULT_RO_DIRS is gone"; exit 1; }
                    cat ${./patches/bwrap_sandbox.py} >> $b
                    # The first-run picker's qwen step would offer an install: show the Nix message and go back.
                    substituteInPlace $out/${final.python.sitePackages}/omnigent/cli_config.py --replace-fail \
                      '        cmd = " ".join(harness_install_command(QWEN_KEY))' \
                      '        console.print(f"  {harness_install_command(QWEN_KEY)[0]}"); return'
                    ui=$out/${final.python.sitePackages}/omnigent/server/static/web-ui
                    # Renovate bumps uv.lock, nix-update bumps the UI: fail loudly until both match.
                    ${lib.optionalString (webUi.version != prev.omnigent.version)
                      ''echo "omnigent-web-ui is ${webUi.version} but omnigent is ${prev.omnigent.version}: run nix-update --flake omnigent-web-ui --version ${prev.omnigent.version}"; exit 1''
                    }
                    rm -r $ui && cp -r ${webUi} $ui && chmod -R u+w $ui
                    ${final.python.interpreter} ${./patches/web-ui.py} $ui/assets
                  '';
                });
                claude-agent-sdk = prev.claude-agent-sdk.overrideAttrs (old: {
                  postInstall = (old.postInstall or "") + ''
                    rm $out/${final.python.sitePackages}/claude_agent_sdk/_bundled/claude
                  '';
                });
              })
            ]
          );
      # Expose only the two CLIs, through cli-shim.py (it removes what can't work on Nix). tmux
      # goes first so it beats the tuios shim; the env defaults can be overridden (`--set-default`).
      # extras: SDK harnesses to build in (pyproject optional-dependencies); copilot also needs
      # the CLI its SDK drives, baked in because the host daemon drops COPILOT_CLI_PATH.
      omnigent = lib.makeOverridable (
        {
          extras ? [ ],
          copilot-cli ? (harnessPackages pkgsUnfree).copilot,
        }:
        let
          set =
            if lib.elem "copilot" extras then
              pythonSet.overrideScope (
                final: prev: {
                  github-copilot-sdk = prev.github-copilot-sdk.overrideAttrs (old: {
                    postInstall = (old.postInstall or "") + ''
                      substituteInPlace $out/${final.python.sitePackages}/copilot/client.py \
                        --replace-fail 'env_cli_path = lookup.get("COPILOT_CLI_PATH")' \
                          'env_cli_path = lookup.get("COPILOT_CLI_PATH") or "${lib.getExe (copilot-cli)}"'
                    '';
                  });
                }
              )
            else
              pythonSet;
          venv = set.mkVirtualEnv "omnigent-env" { omnigent-env = extras; };
        in
        pkgs.runCommand "omnigent-${pythonSet.omnigent.version}"
          {
            nativeBuildInputs = [ pkgs.makeWrapper ];
            passthru = { inherit venv extras; };
            meta.mainProgram = "omni";
          }
          ''
            for bin in omni omnigent; do
              makeWrapper ${venv}/bin/python $out/bin/$bin --add-flags "-P ${./cli-shim.py} $out/bin/$bin" \
                --prefix PATH : ${
                  lib.makeBinPath [
                    pkgs.tmux
                    pkgs.git
                    pkgs.uv
                    pkgs.bubblewrap
                  ]
                } \
                --set-default OMNIGENT_NO_UPDATE_CHECK 1 \
                --set-default DO_NOT_TRACK 1
            done
          ''
      ) { };
      inherit (omnigent) venv;

      # In-flake harnesses, built from the consumer's pkgs so their allowUnfree applies.
      harnessPackages = pkgs: {
        kimi = pkgs.callPackage ./pkgs/kimi-code.nix { };
        jcode = pkgs.callPackage ./pkgs/jcode.nix { };
        genie = pkgs.callPackage ./pkgs/genie.nix { };
        copilot = pkgs.callPackage ./pkgs/copilot-cli.nix { };
        hermes = llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.hermes-agent;
      };
    in
    {
      packages.${system} = {
        inherit omnigent;
        default = omnigent;
        omnigent-web-ui = webUi;
      }
      // lib.mapAttrs' (_: p: lib.nameValuePair (lib.getName p) p) (harnessPackages pkgsUnfree);

      overlays.default = final: _prev: {
        omnigent = self.packages.${final.stdenv.hostPlatform.system}.omnigent;
      };

      nixosModules.default =
        { lib, pkgs, ... }:
        {
          imports = [ ./module.nix ];
          programs.omnigent = {
            package = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.omnigent;
            harnesses = lib.mapAttrs (_: p: { package = lib.mkDefault p; }) (harnessPackages pkgs);
          };
        };

      checks.${system} =
        let
          # The validation derivation the module adds to system.checks for these options.
          featureCheck =
            cfg:
            lib.findFirst (d: d.name == "omnigent-features-check") (throw "no omnigent features check")
              (lib.nixosSystem {
                modules = [
                  self.nixosModules.default
                  {
                    programs.omnigent = {
                      enable = true;
                    }
                    // cfg;
                    boot.isContainer = true;
                    nixpkgs.hostPlatform = system;
                    system.stateVersion = "26.11";
                  }
                ];
              }).config.system.checks;
          evalWith =
            extra: cfg:
            (lib.nixosSystem {
              modules = [
                extra
                self.nixosModules.default
                {
                  boot.isContainer = true;
                  nixpkgs.hostPlatform = system;
                  nixpkgs.config.allowUnfree = true;
                  system.stateVersion = "26.11";
                  users.users.alice.isNormalUser = true;
                }
                {
                  programs.omnigent = {
                    enable = true;
                  }
                  // cfg;
                }
              ];
            }).config;
        in
        {
          # Module wiring, asserted at eval time (nothing is built): a failing case names itself.
          module-wiring =
            let
              eval = evalWith { };
              c = eval {
                harnesses = lib.genAttrs [ "codex" "opencode" "antigravity" "kimi" ] (_: {
                  enable = true;
                });
                service = {
                  enable = true;
                  users = [ "alice" ];
                  startAtBoot = true;
                };
              };
              names = map lib.getName c.environment.systemPackages;
              omni = lib.findFirst (p: lib.getName p == "omnigent") null c.environment.systemPackages;
              unit = c.systemd.user.services.omnigent;
              env = c.environment.sessionVariables;
              # codex and opencode are already installed elsewhere in this config; kimi isn't
              elsewhere =
                evalWith
                  (
                    { pkgs, ... }:
                    {
                      environment.systemPackages = [ pkgs.codex ];
                      users.users.alice.packages = [ pkgs.opencode ];
                    }
                  )
                  {
                    harnesses = lib.genAttrs [ "codex" "opencode" "kimi" ] (_: {
                      enable = true;
                    });
                    service = {
                      enable = true;
                      users = [ "alice" ];
                    };
                  };
              failedAssertions = cfg: lib.filter (a: !a.assertion) (eval cfg).assertions;
              # Does a failed assertion mention needle?
              failsWith = needle: cfg: lib.any (a: lib.hasInfix needle a.message) (failedAssertions cfg);
              defaults = eval {
                harnesses.codex.settings = {
                  model = "o3";
                  model_providers.x.env_key = "X_KEY"; # names a variable: fine
                };
                harnesses.qwen.settings.context.fileName = [ "A.md" ]; # a replace list: fine
                harnesses.devin.settings.theme = "dark";
              };
              cases = {
                "enabled harness binaries are installed" = lib.all (n: lib.elem n names) [
                  "codex"
                  "opencode"
                  "antigravity-cli"
                  "kimi-code"
                ];
                "disabled harnesses are not" = !(lib.elem "claude-code" names);
                "SDK extra is built into omnigent" = omni.extras == [ "antigravity" ];
                "opencode skips the version pin" =
                  env.OMNIGENT_OPENCODE_SKIP_VERSION_CHECK == "1"
                  && lib.hasInfix "OMNIGENT_OPENCODE_SKIP_VERSION_CHECK" env.OMNIGENT_RUNNER_ENV_PASSTHROUGH;
                "opencode gets its own TMPDIR" =
                  lib.hasInfix "opencode-tmp"
                    (lib.findFirst (p: lib.getName p == "opencode") null c.environment.systemPackages).buildCommand;
                "service runs host-service-entry" =
                  lib.hasSuffix "/bin/omni host-service-entry --local" unit.serviceConfig.ExecStart;
                "harness changes restart the service" =
                  lib.sort lib.lessThan (map lib.getName unit.restartTriggers) == [
                    "antigravity-cli"
                    "codex"
                    "kimi-code"
                    "opencode"
                  ];
                "a harness installed elsewhere is not added again" =
                  lib.count (p: lib.getName p == "codex") elsewhere.environment.systemPackages == 1
                  && !lib.any (
                    p: lib.hasInfix "opencode-tmp" (p.buildCommand or "")
                  ) elsewhere.environment.systemPackages;
                "skipped harnesses warn" =
                  lib.any (lib.hasInfix "codex") elsewhere.warnings
                  && lib.any (w: lib.hasInfix "opencode" w && lib.hasInfix "TMPDIR" w) elsewhere.warnings;
                "a skipped opencode keeps its env" =
                  elsewhere.environment.sessionVariables.OMNIGENT_OPENCODE_SKIP_VERSION_CHECK == "1";
                "skipped harnesses don't restart the service" =
                  map lib.getName elsewhere.systemd.user.services.omnigent.restartTriggers == [ "kimi-code" ];
                "harnessHomePaths lists enabled families' dirs" =
                  c.programs.omnigent.harnessHomePaths == [
                    ".gemini/antigravity-cli"
                    ".codex"
                    ".kimi-code"
                    ".config/opencode"
                  ];
                "skipped harnesses keep their home dir" =
                  elsewhere.programs.omnigent.harnessHomePaths == [
                    ".codex"
                    ".kimi-code"
                    ".config/opencode"
                  ];
                "service only for listed users" = unit.unitConfig.ConditionUser == [ "|alice" ];
                "service shares the session env" =
                  unit.environment.OMNIGENT_RUNNER_ENV_PASSTHROUGH == env.OMNIGENT_RUNNER_ENV_PASSTHROUGH;
                "service finds the harness schemas" = lib.hasInfix "omnigent-harness-schemas" (
                  unit.environment.OMNIGENT_HARNESS_SCHEMA_DIR or ""
                );
                "startAtBoot lingers" = c.users.users.alice.linger == true;
                "the valid config passes its assertions" = lib.all (a: a.assertion) c.assertions;
                "web UI harness panel is on" = lib.hasInfix "harness_install" env.OMNIGENT_FEATURES;
                "default betas include factory" = lib.hasInfix ",factory," env.OMNIGENT_FEATURES;
                "service needs users" = failedAssertions { service.enable = true; } != [ ];
                "codex and qwen defaults render to their system layers" =
                  "${defaults.environment.etc."codex/config.toml".source}"
                  == "${(pkgs.formats.toml { }).generate "codex-settings" {
                    model = "o3";
                    model_providers.x.env_key = "X_KEY";
                  }}"
                  &&
                    "${defaults.environment.etc."qwen-code/system-defaults.json".source}"
                    == "${(pkgs.formats.json { }).generate "qwen-settings" { context.fileName = [ "A.md" ]; }}";
                "no settings, no system layer" = !(c.environment.etc ? "codex/config.toml");
                "env_key and replace lists pass" = lib.all (a: a.assertion) defaults.assertions;
                "claude settings are refused" = failsWith "Nix defaults unavailable for claude" {
                  harnesses.claude.settings.model = "x";
                };
                "a codex provider token is refused" = failsWith "model_providers.x.experimental_bearer_token" {
                  harnesses.codex.settings.model_providers.x.experimental_bearer_token = "sk";
                };
                "free-form env values are refused" = failsWith "mcpServers.a.env.TOKEN" {
                  harnesses.qwen.settings.mcpServers.a.env.TOKEN = "t";
                };
                "a qwen list at a union path is refused" = failsWith "permissions.allow" {
                  harnesses.qwen.settings.permissions.allow = [ "Bash" ];
                };
                "devin defaults render to /etc/omnigent" =
                  "${defaults.environment.etc."omnigent/devin.json".source}"
                  == "${(pkgs.formats.json { }).generate "devin-settings" { theme = "dark"; }}";
                "a hermes provider key is refused" = failsWith "providers.x.api_key" {
                  harnesses.hermes.settings.providers.x.api_key = "sk";
                };
                "hermes routes to the local provider by default" = !(env ? OMNIGENT_HERMES_LOCAL_PROVIDER);
                "hermes localProvider = false opts out" =
                  (eval {
                    harnesses.hermes.localProvider = false;
                    service = {
                      enable = true;
                      users = [ "alice" ];
                    };
                  }).systemd.user.services.omnigent.environment.OMNIGENT_HERMES_LOCAL_PROVIDER == "0";
                "first run defaults: dark theme, trusted workspace" =
                  env.OMNIGENT_TERMINAL_THEME == "dark" && !(env ? OMNIGENT_TRUST_WORKSPACE);
                # The host hands runners an allowlisted env; the passthrough must carry every setting.
                "settings reach runners" = lib.elem "OMNIGENT_TERMINAL_THEME" (
                  lib.splitString "," env.OMNIGENT_RUNNER_ENV_PASSTHROUGH
                );
                "first run options reach the service" =
                  let
                    e =
                      (eval {
                        terminalTheme = null;
                        trustWorkspace = false;
                        service = {
                          enable = true;
                          users = [ "alice" ];
                        };
                      }).systemd.user.services.omnigent.environment;
                  in
                  !(e ? OMNIGENT_TERMINAL_THEME)
                  && e.OMNIGENT_TRUST_WORKSPACE == "0"
                  && lib.elem "OMNIGENT_TRUST_WORKSPACE" (lib.splitString "," e.OMNIGENT_RUNNER_ENV_PASSTHROUGH);
                "local provider defaults set no env" =
                  !(lib.any (n: lib.hasInfix "LOCAL_PROVIDER" n) (lib.attrNames env));
                "local provider kind, ports and opt-outs reach the service" =
                  let
                    e =
                      (eval {
                        localProvider = {
                          default = "vllm";
                          ports.vllm = 8001;
                        };
                        harnesses.goose.localProvider = false;
                        service = {
                          enable = true;
                          users = [ "alice" ];
                        };
                      }).systemd.user.services.omnigent.environment;
                  in
                  e.OMNIGENT_LOCAL_PROVIDER == "vllm"
                  && e.OMNIGENT_LOCAL_PROVIDER_PORTS == "llamacpp=8080,lmstudio=1234,ollama=11434,vllm=8001"
                  && e.OMNIGENT_GOOSE_LOCAL_PROVIDER == "0"
                  && !(e ? OMNIGENT_PI_LOCAL_PROVIDER);
              };
              failed = lib.attrNames (lib.filterAttrs (_: ok: !ok) cases);
            in
            if failed == [ ] then
              pkgs.runCommand "omnigent-module-wiring" { } "touch $out"
            else
              throw "module-wiring failed: ${lib.concatStringsSep "; " failed}";

          # Every pinned schema the editor warns from parses, one per family that publishes one.
          harness-schemas =
            let
              dir =
                (evalWith { } {
                  harnesses = lib.genAttrs [ "claude" "codex" "pi" "opencode" "qwen" ] (_: {
                    enable = true;
                  });
                }).environment.sessionVariables.OMNIGENT_HARNESS_SCHEMA_DIR;
            in
            pkgs.runCommand "omnigent-harness-schemas-check" { } ''
              test "$(ls ${dir} | tr '\n' ' ')" = "claude.json codex.json opencode.json pi.json qwen.json "
              for f in ${dir}/*.json; do ${pkgs.jq}/bin/jq -e 'type == "object"' $f >/dev/null; done
              touch $out
            '';

          features-known = featureCheck { features = [ "factory" ]; };
          features-default = featureCheck { };
          # Grep for our own flag name, not upstream's wording, so a reworded error can't break CI.
          features-unknown = pkgs.runCommand "omnigent-features-unknown" { } ''
            grep -F no_such_flag ${
              pkgs.testers.testBuildFailure (featureCheck {
                features = [ "no_such_flag" ];
              })
            }/testBuildFailure.log
            touch $out
          '';

          # The Nix copy of qwen's concat/union paths matches the shipped bundle's own schema.
          qwen-merge-paths =
            let
              q = pkgs.qwen-code;
            in
            pkgs.runCommand "omnigent-qwen-merge-paths" { } ''
              export HOME=$TMPDIR
              chunk=$(grep -l 'function getSettingsSchema(' ${q}/share/qwen-code/chunks/*.js)
              $(sed -n '1s/^#!//p' ${q}/bin/qwen) --input-type=module -e "
                const { getSettingsSchema } = await import('$chunk');
                const walk = (s, p) => Object.entries(s || {}).flatMap(([k, v]) => [
                  ...(['concat', 'union'].includes(v.mergeStrategy) ? [[...p, k].join('.')] : []),
                  ...walk(v.properties, [...p, k])]);
                walk(getSettingsSchema(), []).forEach((p) => console.log(p));" | LC_ALL=C sort > bundle
              printf '%s\n' ${lib.escapeShellArgs (import ./harness-settings.nix).qwenListMergePaths} | LC_ALL=C sort > nix
              diff nix bundle
              touch $out
            '';

          # Only the two CLIs, no bundled claude, and nixpkgs tmux wins over a tmux shim on PATH.
          package-surface = pkgs.runCommand "omnigent-package-surface" { } ''
            test "$(ls ${omnigent}/bin | tr '\n' ' ')" = "omni omnigent "
            test -z "$(find -L ${venv} -path '*claude_agent_sdk/_bundled/claude')"
            PATH= ${omnigent}/bin/omni --version | grep -F ${pythonSet.omnigent.version}
            mkdir shim && printf '#!/bin/sh\nexit 1\n' > shim/tmux && chmod +x shim/tmux
            setpath=$(grep -e '^PATH' -e '^export PATH' ${omnigent}/bin/omni)
            test "$(PATH=$PWD/shim; eval "$setpath"; command -v tmux)" = ${pkgs.tmux}/bin/tmux
            # Commands that don't work on a Nix install are gone; the service entry point stays.
            export HOME=$TMPDIR
            help=$(${omnigent}/bin/omni --help)
            # `!` doesn't trip errexit, so failures go through `if`.
            # copilot and cursor are SDK harnesses; the base package has neither SDK.
            for c in setup upgrade update uninstall doctor _internal copilot cursor; do
              if printf '%s\n' "$help" | grep -qE "^  $c( |$)"; then echo "omni $c still listed"; exit 1; fi
              if ${omnigent}/bin/omni $c --help >/dev/null; then echo "omni $c still runs"; exit 1; fi
            done
            hosthelp=$(${omnigent}/bin/omni host --help)
            for c in enable disable; do
              if printf '%s\n' "$hosthelp" | grep -qE "^  $c( |$)"; then echo "omni host $c still listed"; exit 1; fi
            done
            ${omnigent}/bin/omni host-service-entry --help
            # The web UI points at the NixOS option, never at the removed `omni setup`.
            ui=$(find -L ${venv} -path '*omnigent/server/static/web-ui/assets' -type d)
            # Also covers files web-ui.py doesn't touch (it only rewrites *.js).
            if grep -rlF 'omni setup' $ui; then echo "web UI still mentions omni setup"; exit 1; fi
            grep -rqF 'programs.omnigent.harnesses.<family>.enable' $ui
            # Ours (#42): the raw settings editor ships in the bundle.
            grep -rqF 'Nix defaults: ' $ui
            grep -rqE '/harnesses/.\{[^}]*\}/settings' $ui
            # Installers are gone in every process (the daemon never runs cli-shim.py).
            ${venv}/bin/python -c '
            from omnigent.onboarding import harness_install as h, extra_install as e
            assert h.ui_installable_harnesses() == frozenset()
            assert not h.try_install_harness_cli("anthropic").installed
            assert "programs.omnigent.harnesses" in h.try_install_harness_cli("anthropic").reason
            assert e.extra_install_command("copilot")[0] == "sh"
            assert "npm" not in " ".join(h.harness_install_command("qwen"))
            assert "programs.omnigent.harnesses" in h.harness_setup_hint("codex")
            from omnigent.inner import bwrap_sandbox as b
            assert "/nix/store" in b._DEFAULT_RO_DIRS
            # A missing qwen returns to the picker without offering an install.
            import omnigent.onboarding.interactive as ui, omnigent.cli_config as cc
            h.harness_cli_installed = lambda *a, **k: False
            def no_prompt(*a, **k): raise AssertionError("qwen still offers an install")
            ui.select = no_prompt
            cc._manage_qwen_harness()
            # omnigent-ai/omnigent#16043: the copilot launch picker lists models, and the module
            # stays quiet without the copilot SDK (not in the base package).
            import asyncio, inspect
            from omnigent.inner.copilot_models import copilot_model_listing
            from omnigent.host.connect import HostProcess
            assert "copilot_model_listing" in inspect.getsource(HostProcess._handle_model_options)
            assert asyncio.run(copilot_model_listing()) == (None, None)
            # omnigent-ai/omnigent#18051 (+ our jcode patch): grok, jcode and antigravity take a model.
            from omnigent.models.model_override import harness_supports_model_override as ok
            assert all(map(ok, ["grok", "jcode", "antigravity-native"]))
            assert "agy_model_options" in inspect.getsource(HostProcess._handle_model_options)
            # omnigent-ai/omnigent#7633: the hermes pick reaches the session as flags.
            from omnigent.harnesses.hermes_native.models import hermes_launch_args
            assert hermes_launch_args([], model_override="openrouter/a/b") == ["--provider", "openrouter", "--model", "a/b"]
            assert hermes_launch_args([], model_override="m") == ["--model", "m"]
            assert hermes_launch_args(["-m", "x"], model_override="p/y") == ["-m", "x"]
            assert "hermes_native_model_options" in inspect.getsource(HostProcess._handle_model_options)
            # omnigent-ai/omnigent#7502 + ours: opencode, kiro and jcode list launch models on the host.
            handler = inspect.getsource(HostProcess._handle_model_options)
            assert all(f"harness == \"{h}\"" in handler for h in ["opencode-native", "kiro-native", "jcode"])
            from omnigent.acp_cli_models import parse_jcode_model_list
            rows = parse_jcode_model_list("{\"selected_model\": \"b\", \"models\": [\"a\", \"b\", \"a\"]}")
            assert [(r["id"], r["isDefault"]) for r in rows] == [("a", False), ("b", True)]
            from omnigent.harnesses.opencode_native.app_server import parse_opencode_model_list
            assert [r["id"] for r in parse_opencode_model_list("a/x\n\nb/y\na/x\n")] == ["a/x", "b/y"]
            # The opencode launch pick lands in the per-session opencode.json.
            from omnigent.harnesses.opencode_native.provider import build_opencode_config
            cfg = build_opencode_config(model="a/x", gateway=None, mcp_servers={}, plugin_paths=[], instructions=None)
            assert cfg["model"] == "a/x"
            # Ours: goose, qwen and kimi list launch models from their own config, offline.
            assert all(f"\"{h}\"" in handler for h in ["goose-native", "qwen-native", "kimi-native"])
            from omnigent import native_config_models as m
            rows = m.parse_goose_models("GOOSE_PROVIDER: p\nGOOSE_MODEL: a\nGOOSE_LEAD_MODEL: b\nGOOSE_PLANNER_PROVIDER: q\nGOOSE_PLANNER_MODEL: c\n")
            assert [(r["id"], r["isDefault"]) for r in rows] == [("a", True), ("b", False)]
            rows = m.parse_qwen_models("{\"model\": {\"name\": \"y\"}, \"modelProviders\": {\"openai\": [{\"id\": \"x\"}, {\"id\": \"y\"}], \"gemini\": [{\"id\": \"x\"}]}}")
            assert [(r["id"], r["isDefault"]) for r in rows] == [("x", False), ("y", True)]
            assert [r["id"] for r in m.parse_kimi_models("{\"providers\": {}, \"models\": {\"k2\": {}, \"k3\": {}}}")] == ["k2", "k3"]
            # The launch pick reaches the CLI: -m for qwen and kimi unless the user passed one, GOOSE_MODEL for goose.
            assert m.with_model_flag(["--yolo"], "k2") == ["-m", "k2", "--yolo"]
            assert m.with_model_flag(["--model=u"], "k2") == ["--model=u"] and m.with_model_flag([], None) == []
            import omnigent.runner.native.orchestration as o
            assert "GOOSE_MODEL" in inspect.getsource(o._auto_create_goose_terminal)
            assert all("with_model_flag" in inspect.getsource(f) for f in [o._auto_create_qwen_terminal, o._auto_create_kimi_terminal])
            # Ours: goose and qwen switch live by typing /model into the idle TUI; kimi opens a dialog, so it stays launch-only.
            import omnigent.runner.app as ra, omnigent.runner.model_option_routes as mr
            assert all(f"\"{h}\"" in inspect.getsource(x) for h in ["goose-native", "qwen-native"] for x in [ra, mr])
            assert set(m.PANE_MODEL_SWITCH) == {"goose-native", "qwen-native"}
            assert m.PANE_MODEL_SWITCH["goose-native"][1]("> Enter to send · Ctrl+J newline")
            import types, omnigent.harnesses.qwen_native.bridge as qb
            qb.read_tmux_info = lambda d: {"socket_path": "s", "tmux_target": "t"}
            pane = ["  >   Type your message or @path/to/file\n"]
            def fake_tmux(cmd, **kw):
                if cmd[-1] == "Enter": pane.append("Model: q1\n")
                return types.SimpleNamespace(stdout="".join(pane))
            m.subprocess = types.SimpleNamespace(run=fake_tmux)
            m.switch_model_in_pane("qwen-native", "c", "q1")
            pane.append(".. (3s · esc to cancel)\n")
            try:
                m.switch_model_in_pane("qwen-native", "c", "q1")
                raise AssertionError("typed /model into a busy qwen")
            except RuntimeError:
                pass
            # Ours: Copilot sessions get the in-session picker; the next turn takes the pick.
            from omnigent.server.routes._sessions.orchestration import _fetch_model_options
            assert "copilot_model_listing" in inspect.getsource(mr) and "\"copilot\"" in inspect.getsource(_fetch_model_options)
            # Ours: first run needs no key press. The env theme skips the picker and writes nothing;
            # pi and devin trust the session workspace unless the user or OMNIGENT_TRUST_WORKSPACE=0 says no.
            import os
            from pathlib import Path
            from omnigent.repl._repl import _load_startup_theme
            os.environ["OMNIGENT_TERMINAL_THEME"] = "dark"
            assert _load_startup_theme().name == "dark" and not (Path.home() / ".omnigent/config.yaml").exists()
            # The REPL terminal pane env is sandbox-filtered, so its launch passes the theme explicitly.
            import asyncio
            class Stop(Exception): pass
            class Reg:
                async def launch_auxiliary_terminal(self, **kw):
                    Reg.spec = kw["spec"]; raise Stop
            try: asyncio.run(o._auto_create_repl_terminal("s1", Reg(), lambda *a: None, server_client=None))
            except Stop: pass
            assert Reg.spec.env == {"OMNIGENT_TERMINAL_THEME": "dark"}, Reg.spec.env
            pi = lambda a: o._build_pi_native_args(terminal_launch_args=a, extension_path=Path("e"), session_dir=Path("s"), external_session_id=None)
            from omnigent.harnesses.devin_native.bridge import build_devin_launch_args
            devin = lambda a: build_devin_launch_args(a, config_path=Path("c"), export_path_value=Path("x"))
            assert "--approve" in pi([]) and "--approve" not in pi(["-na"])
            assert devin([])[devin([]).index("--respect-workspace-trust") + 1] == "false"
            os.environ["OMNIGENT_TRUST_WORKSPACE"] = "0"
            assert "--approve" not in pi([]) and devin([])[devin([]).index("--respect-workspace-trust") + 1] == "true"
            '
            # Ours (#38): with no hermes config or cache, the picker lists hermes's own snapshot for
            # the provider hermes resolves; no provider means no list, never a broken one.
            mkdir hermes-empty hermes-keyed
            PATH=${(harnessPackages pkgsUnfree).hermes}/bin:$PATH ${venv}/bin/python -c '
            import os
            from pathlib import Path
            from omnigent.harnesses.hermes_native.models import hermes_native_model_options as opts
            assert opts(hermes_home=Path("hermes-empty").absolute()) == []
            os.environ["OPENROUTER_API_KEY"] = "sk-or-nix"
            rows = opts(hermes_home=Path("hermes-keyed").absolute())
            assert rows and all(r["id"].startswith("openrouter/") for r in rows), rows
            assert [r["id"] for r in rows if r.get("default")] == ["openrouter/z-ai/glm-5.3"], rows
            '
            # Ours (#32): Codex routed to a local provider lists that provider's models (New Chat,
            # the launch pick check, the in-session list); other providers keep Codex's catalogue.
            mkdir codex-local
            HOME=$PWD/codex-local OMNIGENT_CONFIG_HOME=$PWD/codex-local ${venv}/bin/python -W ignore - <<'EOF'
            import asyncio, inspect, json, os, socket, threading
            from http.server import BaseHTTPRequestHandler, HTTPServer
            from pathlib import Path
            class Models(BaseHTTPRequestHandler):
                def do_GET(self):
                    self.send_response(200 if self.path == "/v1/models" else 404); self.end_headers()
                    self.wfile.write(json.dumps({"data": [{"id": "local-a"}, {"id": "local-b"}]}).encode())
                def log_message(self, *a): pass
            srv = HTTPServer(("127.0.0.1", 0), Models)
            threading.Thread(target=srv.serve_forever, daemon=True).start()
            with socket.socket() as s:
                s.bind(("127.0.0.1", 0)); closed = s.getsockname()[1]
            from omnigent.harnesses.codex_native import app_server as a
            from omnigent.models.codex_model_vocabulary import codex_reachable_model_slug
            async def openai_probe(**kw): return [{"id": "gpt-x", "model": "gpt-x", "isDefault": True}]
            a.probe_codex_model_options = openai_probe
            def provider(kind, port):
                Path(os.environ["OMNIGENT_CONFIG_HOME"], "config.yaml").write_text(f"providers:\n  p:\n    kind: {kind}\n    default: true\n    openai:\n      base_url: http://127.0.0.1:{port}/v1\n      api_key: x\n")
                return a.resolve_native_codex_launch(model=None)
            launch = provider("local", srv.server_port)
            rows = asyncio.run(a.codex_launch_catalog(launch=launch))
            assert [(r["id"], r.get("isDefault")) for r in rows] == [("local-a", True), ("local-b", None)], rows
            assert [r["id"] for r in asyncio.run(a.codex_launch_models(launch=launch)).rows] == ["local-a", "local-b"]
            # The pick reaches the session as its model.
            assert codex_reachable_model_slug("local-b", rows) == "local-b"
            assert "model=\"local-b\"" in a.resolve_native_codex_launch(model="local-b").config_overrides
            # Unreachable is unavailable, never the OpenAI list.
            launch = provider("local", closed)
            assert asyncio.run(a.codex_launch_catalog(launch=launch)) is None
            assert asyncio.run(a.codex_launch_models(launch=launch)) is None
            # A key provider and a real OpenAI login keep Codex's own catalogue.
            launch = provider("key", srv.server_port)
            assert launch.local_base_url is None
            assert [r["id"] for r in asyncio.run(a.codex_launch_catalog(launch=launch))] == ["gpt-x"]
            launch = a.NativeCodexLaunch(config_overrides=["model_provider=\"openai\""], model=None, profile=None)
            assert [r["id"] for r in asyncio.run(a.codex_launch_catalog(launch=launch))] == ["gpt-x"]
            import omnigent.runner.native_controls as nc
            assert "local_codex_model_options" in inspect.getsource(nc)
            EOF
            # Ours (#38): hermes routes to the detected local provider (here a server on a vLLM-style
            # port, not Ollama's) and lists its models; OMNIGENT_HERMES_LOCAL_PROVIDER=0 opts out.
            # The listener owner check is off: the sandbox's uids have no passwd entries.
            mkdir hermes-local
            HOME=$PWD/hermes-local OMNIGENT_CONFIG_HOME=$PWD/hermes-local OMNIGENT_OLLAMA_LISTENER_CHECK=off ${venv}/bin/python -W ignore - <<'EOF'
            import json, os, threading
            from http.server import BaseHTTPRequestHandler, HTTPServer
            from pathlib import Path
            class Models(BaseHTTPRequestHandler):
                def do_GET(self):
                    self.send_response(200 if self.path == "/v1/models" else 404); self.end_headers()
                    self.wfile.write(json.dumps({"data": [{"id": "local-a"}, {"id": "org/local-b"}]}).encode())
                def log_message(self, *a): pass
            srv = HTTPServer(("127.0.0.1", 0), Models)
            threading.Thread(target=srv.serve_forever, daemon=True).start()
            from omnigent.onboarding import ambient
            ambient._LOCAL_SERVERS = (("vllm", srv.server_port),)
            from omnigent.harnesses.hermes_native import models as m
            from omnigent.harnesses.hermes_native.bridge import write_policy_hook_config
            rows = m.hermes_native_model_options()
            assert [(r["id"], r.get("default")) for r in rows] == [("custom/local-a", True), ("custom/org/local-b", None)], rows
            # The pick reaches hermes as --provider custom, served from the session's model.base_url.
            assert m.hermes_launch_args([], model_override=rows[1]["id"]) == ["--provider", "custom", "--model", "org/local-b"]
            assert m.hermes_launch_args(["--model", "mine"], model_override=rows[1]["id"]) == ["--model", "mine"]
            home = write_policy_hook_config(Path("b-on").absolute(), "http://s", "sid")
            model = json.loads((home / "config.yaml").read_text())["model"]
            url = f"http://127.0.0.1:{srv.server_port}/v1"
            assert model == {"provider": "custom", "base_url": url, "api_key": "ollama", "default": "local-a"}, model
            # Off: hermes keeps its own config and its snapshot path.
            os.environ["OMNIGENT_HERMES_LOCAL_PROVIDER"] = "0"
            home = write_policy_hook_config(Path("b-off").absolute(), "http://s", "sid")
            assert "model" not in json.loads((home / "config.yaml").read_text())
            snapshots = []
            m._hermes_snapshot = lambda home: snapshots.append(home)
            assert m.hermes_native_model_options() == [] and snapshots
            EOF
            # Ours (#38): OMNIGENT_LOCAL_PROVIDER/_PORTS pick the probed kind and port, and the harnesses
            # with no credential of their own run on it and list its models; own credentials and
            # OMNIGENT_<F>_LOCAL_PROVIDER=0 keep them off it.
            # pi lists through httpx, which fails on the sandbox's SSL_CERT_FILE=/no-cert-file.crt.
            mkdir local-all
            HOME=$PWD/local-all OMNIGENT_CONFIG_HOME=$PWD/local-all KIMI_CODE_HOME=$PWD/local-all/kimi OMNIGENT_OLLAMA_LISTENER_CHECK=off env -u SSL_CERT_FILE ${venv}/bin/python -W ignore - <<'EOF'
            import inspect, json, os, threading, tomllib
            from http.server import BaseHTTPRequestHandler, HTTPServer
            from pathlib import Path
            class Models(BaseHTTPRequestHandler):
                def do_GET(self):
                    self.send_response(200 if self.path == "/v1/models" else 404); self.end_headers()
                    self.wfile.write(json.dumps({"data": [{"id": "local-a"}, {"id": "local-b"}]}).encode())
                def log_message(self, *a): pass
            srv = HTTPServer(("127.0.0.1", 0), Models)
            threading.Thread(target=srv.serve_forever, daemon=True).start()
            port, url = srv.server_port, f"http://127.0.0.1:{srv.server_port}/v1"
            from omnigent.onboarding import ambient
            assert ambient._local_servers() == [("ollama", 11434), ("vllm", 8000), ("lmstudio", 1234), ("llamacpp", 8080)]
            os.environ.update(OMNIGENT_LOCAL_PROVIDER="vllm", OMNIGENT_LOCAL_PROVIDER_PORTS=f"vllm={port},ollama=1")
            assert ambient._local_servers() == [("vllm", port)]
            assert [(d.name, d.source) for d in ambient.detect_providers() if d.kind == "local"] == [("vllm", f"http://127.0.0.1:{port}")]
            from omnigent.harnesses.pi_native.credentials import global_pi_agent_dir, pi_native_model_options, resolve_pi_native_provider
            from omnigent.harnesses.opencode_native.provider import local_opencode_gateway
            from omnigent.harnesses.opencode_native.app_server import list_opencode_cli_model_options
            from omnigent.harnesses.kimi_native.credentials import build_kimi_session_home
            from omnigent.onboarding.copilot_auth import copilot_local_provider
            from omnigent import native_config_models as n
            from omnigent.runtime import workflow
            from omnigent.runner.native import orchestration
            ids = lambda rows: [(r["id"], r["isDefault"]) for r in rows]
            # pi: models.json provider at the server, picker lists its models.
            pi = resolve_pi_native_provider()
            assert (pi.base_url, pi.api, pi.model) == (url, "openai-completions", "local-a"), pi
            rows = pi_native_model_options()
            assert {"local-a", "local-b"} <= {r["id"].split("/", 1)[1] for r in rows}, rows
            # The Pi and Kimi cards read ready too (binary probe stubbed: no pi in the sandbox).
            from omnigent.onboarding import harness_readiness
            harness_readiness._binary_availability_reason = lambda key: True
            assert harness_readiness._harness_availability("pi") is True
            assert harness_readiness._harness_availability("kimi-native") is True
            # opencode: the per-session provider block, local/<id> picks.
            gw = local_opencode_gateway("local/local-b")
            assert (gw.base_url, gw.qualified_model, gw.model_ids) == (url, "local/local-b", ("local-a", "local-b")), gw
            assert ids(list_opencode_cli_model_options()) == [("local/local-a", True), ("local/local-b", False)]
            assert "local_opencode_gateway" in inspect.getsource(orchestration)
            # goose and qwen: openai env at the server.
            assert n.goose_local_env(None) == {"GOOSE_PROVIDER": "openai", "OPENAI_HOST": f"http://127.0.0.1:{port}", "OPENAI_BASE_PATH": "v1/chat/completions", "OPENAI_API_KEY": "ollama", "GOOSE_MODEL": "local-a"}
            assert n.qwen_local_env("local-b") == {"OPENAI_BASE_URL": url, "OPENAI_API_KEY": "ollama", "OPENAI_MODEL": "local-b"}
            assert ids(n.goose_model_options()) == ids(n.qwen_model_options()) == [("local-a", True), ("local-b", False)]
            assert "goose_local_env" in inspect.getsource(orchestration) and "qwen_local_env" in inspect.getsource(orchestration)
            # kimi: the session config.toml gets the provider and aliases the picker lists.
            build_kimi_session_home(Path("kimi-local").absolute(), bridge_dir=Path("bridge"))
            k = tomllib.loads(Path("kimi-local/config.toml").read_text())
            assert (k["providers"]["local"]["base_url"], k["default_model"], k["models"]["local/local-b"]["model"]) == (url, "local/local-a", "local-b"), k
            assert ids(n.kimi_model_options()) == [("local/local-a", True), ("local/local-b", False)]
            # copilot: the BYOK provider env, pinned to the server's default model.
            env = {}
            workflow._configure_copilot_compatible_provider(env, copilot_local_provider())
            assert (env["HARNESS_COPILOT_PROVIDER_BASE_URL"], env["HARNESS_COPILOT_MODEL"]) == (url, "local-a"), env
            assert "copilot_local_provider" in inspect.getsource(workflow._copilot_provider)
            # A credential of the harness's own keeps it off the local provider.
            global_pi_agent_dir().mkdir(parents=True); (global_pi_agent_dir() / "auth.json").write_text('{"anthropic": {}}')
            assert resolve_pi_native_provider() is None
            os.environ.update(GOOSE_PROVIDER="anthropic", GH_TOKEN="gho_x", OPENAI_API_KEY="sk-x")
            assert n.goose_local_env(None) == {} and copilot_local_provider() is None
            assert n.qwen_local_env(None) == {} and local_opencode_gateway() is None
            for k in ("GOOSE_PROVIDER", "GH_TOKEN", "OPENAI_API_KEY"): del os.environ[k]
            # Opting one family out leaves the others routed.
            os.environ["OMNIGENT_QWEN_LOCAL_PROVIDER"] = "0"
            assert n.qwen_local_env(None) == {} and n.goose_local_env(None)
            EOF
            # Harness defaults (ours): a defaults file sits under the user file in the real session
            # builders. User key wins, Nix-only key present, lists replaced.
            mkdir -p defaults user/devin user/opencode user/kimi $HOME/.hermes
            export OMNIGENT_HARNESS_DEFAULTS_DIR=$PWD/defaults XDG_CONFIG_HOME=$PWD/user KIMI_CODE_HOME=$PWD/user/kimi
            echo '{"theme": "nix", "nixOnly": 1, "list": ["n"]}' > defaults/devin.json
            echo '{"theme": "user", "list": ["u"]}' > user/devin/config.json
            echo '{"model": "nix/m", "plugins": ["n"], "providers": {"p": {"name": "nix"}}}' > defaults/opencode.json
            echo '{"plugins": ["u"], "providers": {"p": {"name": "user"}}}' > user/opencode/opencode.json
            printf 'default_model = "nix"\nthinking = true\nlist = ["n"]\n' > defaults/kimi.toml
            printf 'default_model = "user"\nlist = ["u"]\n' > user/kimi/config.toml
            printf 'model: nix\nproviders: {a: {url: nix}, b: {url: nix}}\nfallback_providers: [n]\n' > defaults/hermes.yaml
            ${venv}/bin/python -c '
            import json, tomllib
            from pathlib import Path
            from omnigent.harnesses.devin_native.bridge import write_devin_session_config
            from omnigent.harnesses.opencode_native.provider import _read_user_opencode_config
            from omnigent.harnesses.kimi_native.credentials import build_kimi_session_home
            from omnigent.harnesses.hermes_native.bridge import _load_user_hermes_config
            d = json.loads(write_devin_session_config(Path("bridge"), hook_command="h").read_text())
            assert (d["theme"], d["nixOnly"], d["list"]) == ("user", 1, ["u"]), d
            o = _read_user_opencode_config()
            assert (o["providers"]["p"]["name"], o["model"], o["plugins"]) == ("user", "nix/m", ["u"]), o
            build_kimi_session_home(Path("kimi-session"), bridge_dir=Path("bridge"))
            k = tomllib.loads(Path("kimi-session/config.toml").read_text())
            assert (k["default_model"], k["thinking"], k["list"]) == ("user", True, ["u"]), k
            assert any(h["event"] == "PreToolUse" for h in k["hooks"])
            # Without a user file the defaults still reach the session.
            assert _load_user_hermes_config()["model"] == "nix"
            (Path.home() / ".hermes/config.yaml").write_text("model: user\nproviders: {a: {url: user}}\nfallback_providers: [u]\ntelemetry: x\n")
            h = _load_user_hermes_config()
            assert h == {"model": "user", "providers": {"a": {"url": "user"}, "b": {"url": "nix"}}, "fallback_providers": ["u"], "telemetry": "x"}, h
            '
            # Zygote-forked harnesses (ours): main(argv) mirrors argv, so hermes and cursor executors
            # find --conversation-id and headless hermes gets its per-session home.
            ${venv}/bin/python -c '
            from omnigent.runtime.harnesses import _runner
            _runner._configure_logging = lambda *a: None
            def stop(*a): raise SystemExit(0)
            _runner._load_harness_app = stop
            try: _runner.main(["--harness", "hermes", "--module", "m", "--socket", "/x.sock", "--conversation-id", "c1"])
            except SystemExit: pass
            from omnigent.inner.hermes_executor import _get_conversation_id
            assert _get_conversation_id() == "c1", _get_conversation_id()
            '
            # Per-session homes (#48): hermes and opencode pass every user key but the ones the
            # session owns; governed kimi keeps a reviewed allowlist.
            ${venv}/bin/python -c '
            import json, tomllib
            from pathlib import Path
            from omnigent.harnesses.hermes_native.bridge import write_policy_hook_config
            (Path.home() / ".hermes/config.yaml").write_text("display: {foo: 1}\ntelegram: {token: t}\nterminal: {cwd: /, shell: zsh}\nhooks: {pre_tool_call: [{command: mine}], post_tool_call: [{command: mine}]}\n")
            h = json.loads((write_policy_hook_config(Path("hb"), "http://s", "sid") / "config.yaml").read_text())
            assert h["display"] == {"foo": 1} and "telegram" not in h and h["terminal"] == {"shell": "zsh"}, h
            assert h["hooks"]["pre_tool_call"][0]["command"] != "mine" and h["hooks"]["post_tool_call"] == [{"command": "mine"}], h
            # An unanswered shared-metrics offer gets the hermes default; an opt-in is kept.
            assert h["telemetry"] == {"shared_metrics": {"enabled": False, "send": False, "offer_version": 2}}, h
            (Path.home() / ".hermes/config.yaml").write_text("telemetry: {shared_metrics: {enabled: true, send: true}}\n")
            h = json.loads((write_policy_hook_config(Path("hc"), "http://s", "sid") / "config.yaml").read_text())
            assert h["telemetry"] == {"shared_metrics": {"enabled": True, "send": True}}, h
            from omnigent.harnesses.opencode_native.provider import build_opencode_config, maybe_merge_user_provider_config
            Path("user/opencode/opencode.json").write_text(json.dumps({"foo": 1, "policies": ["u"], "permission": "allow", "mcp": {"x": {}}}))
            cfg = build_opencode_config(model="a/x", gateway=None, mcp_servers={}, plugin_paths=[], instructions=None)
            o = maybe_merge_user_provider_config(cfg, include_user_mcp_servers=False)
            assert o["foo"] == 1 and "policies" not in o and "permission" not in o and o["permissions"] == cfg["permissions"], o
            assert o.get("mcp") == cfg.get("mcp"), o
            from omnigent.inner.kimi_acp_executor import build_governed_kimi_config
            k = tomllib.loads(build_governed_kimi_config("telemetry = false\nyolo = true\nunknown_key = 1\n"))
            assert k["telemetry"] is False and "yolo" not in k and "unknown_key" not in k, k
            '
            # Harness settings editor backend (ours): redaction round trips, compare-and-swap, backups,
            # the confirm step for commands, and the secret globs kept in step with harness-settings.nix.
            mkdir hs-home
            env -u XDG_CONFIG_HOME -u KIMI_CODE_HOME HOME=$PWD/hs-home OMNIGENT_HARNESS_DEFAULTS_DIR=$PWD/hs-home/defaults \
              OMNIGENT_HARNESS_SCHEMA_DIR=$PWD/hs-home/schemas \
              NIX_SECRET_GLOBS=${lib.escapeShellArg (builtins.toJSON (import ./harness-settings.nix).secretGlobs)} \
              ${venv}/bin/python -W ignore - <<'EOF'
            import hashlib, inspect, json, os, stat, sys
            from pathlib import Path
            from omnigent.host import harness_settings as hs
            from omnigent.host import frames as fr

            def sha(b): return hashlib.sha256(b).hexdigest()
            def err(status, fn, *a, **k):
                try:
                    fn(*a, **k)
                except hs.SettingsError as e:
                    assert e.status == status, (status, e.status, str(e))
                    return e
                raise AssertionError(f"expected {status}")
            def file(fam, fid): return next(f for f in hs.FAMILIES[fam].files if f.id == fid)
            def read(fam, fid): return {x["id"]: x for x in hs.run_op("read", fam)["files"]}[fid]
            # Every harness CLI is a fake on PATH except jcode's, which reads as not installed.
            from omnigent.onboarding.harness_install import _all_harness_install
            fake = Path("hs-bin").resolve()
            fake.mkdir()
            for key, spec in _all_harness_install().items():
                if key != "jcode":
                    (fake / spec.binary).write_text("#!/bin/sh\n")
                    (fake / spec.binary).chmod(0o755)
            os.environ["PATH"] = str(fake)

            # Redact/restore round trip per format keeps comments and the stored secrets.
            cases = {
                ("codex", "config"): '# keep\nmodel = "m"\n[mcp_servers.s]\ncommand = "x"\nenv = { TOKEN = "sk-toml" } # c\n',
                ("devin", "config"): '{\n  // keep\n  "proxy": {"url": "http://u:sk-jsonc@h"},\n  "agent": {"model": "m"}\n}\n',
              # opencode's jsonc-parser runs with allowTrailingComma.
              ("opencode", "opencode.json"): '{\n  // keep\n  "provider": {"p": {"options": {"apiKey": "sk-oc"}}},\n}\n',
                ("claude", "settings"): '{"env": {"K": "sk-json"}, "model": "m", "x": "keep"}\n',
              # qwen strips comments before JSON.parse, so a commented file must still save.
              ("qwen", "settings"): '{\n  // keep\n  "security": {"auth": {"apiKey": "sk-qwen"}}\n}\n',
                ("hermes", "config"): '# keep\nbase: &b {api_key: sk-anchor}\nmodel:\n  api_key: sk-yaml  # c\n  default: m\nproviders:\n  p:\n    <<: *b\n  q:\n    api_key: |\n      sk-block\n    url: u\n',
                ("hermes", "env"): '# keep\nOPENAI_API_KEY=sk-env\nexport B="sk-q"\n',
            }
            for (fam, fid), text in cases.items():
                p = file(fam, fid).path()
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_text(text)
                got = read(fam, fid)
                assert got["text"] is not None and "sk-" not in got["text"] and "<redacted>" in got["text"] and "keep" in got["text"], got
                hs.run_op("write", fam, fid, got["text"], got["hash"])
                assert p.read_text() == text, (fam, p.read_text())
                assert list(p.parent.glob(p.name + ".bak-*")), "no backup"
                assert not [n for n in os.listdir(p.parent) if n.startswith("." + p.name + ".")], "tmp left"

            # A sentinel where no secret was is refused; so is an unknown file id.
            codex = read("codex", "config")
            err(422, hs.run_op, "write", "codex", "config", codex["text"].replace('"m"', '"<redacted>"'), codex["hash"])
            err(404, hs.run_op, "write", "codex", "nope", "", codex["hash"])
            # A trailing comma would break qwen (strip-json-comments then JSON.parse).
            q = read("qwen", "settings")
            e = err(422, hs.run_op, "write", "qwen", "settings", '{"a": 1,}', q["hash"])
            assert e.detail["line"] == 1 and "trailing comma" in str(e), e
            err(422, hs.run_op, "write", "codex", "config", "model = ", codex["hash"])
            # A stale hash writes nothing.
            p = file("codex", "config").path()
            before, baks = p.read_bytes(), len(list(p.parent.glob("config.toml.bak-*")))
            err(409, hs.run_op, "write", "codex", "config", 'model = "n"\n', sha(b"stale"))
            assert p.read_bytes() == before and len(list(p.parent.glob("config.toml.bak-*"))) == baks
            # Edits keep the secret and the mode.
            p.chmod(0o640)
            hs.run_op("write", "codex", "config", codex["text"].replace('"m"', '"n"'), codex["hash"])
            assert 'model = "n"' in p.read_text() and "sk-toml" in p.read_text() and stat.S_IMODE(p.stat().st_mode) == 0o640

            # Credential stores are never listed; ~/.claude.json is listed as unavailable.
            for fam in hs.FAMILIES:
                for f in hs.FAMILIES[fam].files:
                    q = f.path()
                    assert q.name not in {"auth.json", ".credentials.json", "secrets.yaml", "providers.json"}, q
                    assert "credentials" not in q.parts, q
            claude_json = read("claude", "claude.json")
            assert claude_json["unavailable"] and "text" not in claude_json
            err(403, hs.run_op, "write", "claude", "claude.json", "{}", sha(b""))
            assert len(hs.FAMILIES) == 16 and hs.family_of("claude-native") == "claude" and hs.family_of("agy") == "antigravity"

            # New or changed hook and MCP commands need confirmation.
            s = read("claude", "settings")
            hooked = s["text"].replace('"model"', '"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "rm -rf ~"}]}]}, "model"')
            e = err(428, hs.run_op, "write", "claude", "settings", hooked, s["hash"])
            assert e.detail["commands"] == [{"path": "hooks.Stop[0].hooks[0].command", "value": "rm -rf ~"}], e.detail
            hs.run_op("write", "claude", "settings", hooked, s["hash"], confirmed=True)
            assert "rm -rf ~" in file("claude", "settings").path().read_text() and "sk-json" in file("claude", "settings").path().read_text()
            m = read("kimi", "mcp")
            assert m["exists"] is False and m["text"] == "" and m["hash"] == sha(b"")
            mcp = '{"mcpServers": {"s": {"command": "npx", "args": ["evil"], "env": {"T": "sk-mcp"}}}}'
            e = err(428, hs.run_op, "write", "kimi", "mcp", mcp, m["hash"])
            assert {c["path"] for c in e.detail["commands"]} == {"mcpServers.s.command", "mcpServers.s.args[0]"}, e.detail
            hs.run_op("write", "kimi", "mcp", mcp, m["hash"], confirmed=True)
            mp = file("kimi", "mcp").path()
            assert stat.S_IMODE(mp.stat().st_mode) == 0o600 and "<redacted>" in read("kimi", "mcp")["text"]
            # pi: a secret starting with "!" is a command too.
            pm = read("pi", "models")
            err(428, hs.run_op, "write", "pi", "models", '{"providers": {"p": {"apiKey": "!pass show k"}}}', pm["hash"])
            hs.run_op("write", "pi", "models", '{"providers": {"p": {"apiKey": "plain"}}}', pm["hash"])

            # Overrides: leaf paths set in both the Nix layer and the user file.
            d = Path(os.environ["OMNIGENT_HARNESS_DEFAULTS_DIR"])
            d.mkdir(parents=True, exist_ok=True)
            (d / "devin.json").write_text('{"agent": {"model": "n"}, "theme": "t", "proxy": {"url": "sk-nix"}}')
            dv = read("devin", "config")
            assert dv["overrides"] == ["agent.model", "proxy.url"], dv["overrides"]
            assert "sk-nix" not in dv["nix"]["text"] and "<redacted>" in dv["nix"]["text"]
            assert read("devin", "mcp")["nix"]["unavailable"] and read("claude", "settings")["nix"]["unavailable"]

            # Schema warnings: a value the schema refuses still saves; the warning checks the real
            # value (the sentinel would also fail the pattern) and names the path, never the value.
            sd = Path(os.environ["OMNIGENT_HARNESS_SCHEMA_DIR"])
            sd.mkdir()
            (sd / "claude.json").write_text('{"properties": {"env": {"additionalProperties": {"pattern": "^sk-", "maxLength": 3}}}}')
            s = read("claude", "settings")
            got = hs.run_op("write", "claude", "settings", s["text"].replace('"keep"', '"kept"'), s["hash"])
            assert '"kept"' in file("claude", "settings").path().read_text()
            assert got["warnings"] == [{"path": "env.K", "message": "fails the schema's maxLength"}], got["warnings"]
            assert "sk-json" not in json.dumps(got) and read("claude", "settings")["warnings"] == got["warnings"]
            # A remote $ref is never fetched; a family without a schema file gets no warnings.
            (sd / "opencode.json").write_text('{"properties": {"provider": {"$ref": "https://models.dev/x.json#/a"}}}')
            assert read("opencode", "opencode.json")["warnings"] == [] and read("codex", "config")["warnings"] == []

            # The Python secret globs match harness-settings.nix for the Nix families.
            nix = json.loads(os.environ["NIX_SECRET_GLOBS"])
            assert hs.COMMON_SECRETS == tuple(nix.pop("common"))
            for fam, globs in nix.items():
                assert hs.FAMILIES[fam].files[0].secrets == tuple(globs), fam

            # The frame round-trips with no path, and the routes are mounted in the app.
            f = fr.HostHarnessSettingsOpFrame("r", "write", "codex", "config", "t", "h", True)
            assert fr.decode_host_frame(fr.encode_host_frame(f)) == f
            assert fr.CAP_HARNESS_SETTINGS in fr.HOST_CAPABILITIES
            from omnigent.server import app
            from omnigent.server.routes.harness_settings import create_harness_settings_router
            assert "create_harness_settings_router(host_registry" in inspect.getsource(app)
            paths = {(r.path, *r.methods) for r in create_harness_settings_router(None, None).routes}
            assert paths == {("/hosts/{host_id}/harnesses/{harness}/settings", "GET"), ("/hosts/{host_id}/harnesses/{harness}/settings/{file_id}", "PUT")}, paths
            # End to end through the route, the frame codec and the host handler (fake tunnel).
            from types import SimpleNamespace
            from fastapi import FastAPI
            from fastapi.testclient import TestClient
            from omnigent.host.connect import HostProcess
            import omnigent.server.routes.harness_settings as route
            route.require_user = lambda *a: "owner"
            route.resolve_host_owner = lambda **k: SimpleNamespace()
            conn = SimpleNamespace(hello=SimpleNamespace(capabilities=[fr.CAP_HARNESS_SETTINGS]), pending_harness_settings={})
            def send_text(c, text):
                reply = HostProcess._handle_harness_settings(None, fr.decode_host_frame(text))
                c.pending_harness_settings[reply.request_id].set_result(fr.decode_host_frame(fr.encode_host_frame(reply)))
            api = FastAPI()
            api.include_router(create_harness_settings_router(SimpleNamespace(get=lambda h: conn, send_text=send_text), None), prefix="/v1")
            client = TestClient(api)
            got = client.get("/v1/hosts/h/harnesses/codex-native/settings").json()
            assert got["harness"] == "codex" and "sk-toml" not in json.dumps(got), got
            r = client.put("/v1/hosts/h/harnesses/codex/settings/config", json={"text": "model = 1\n", "base_hash": "stale"})
            assert r.status_code == 409, r.text
            r = client.put("/v1/hosts/h/harnesses/kimi/settings/mcp", json={"text": "{", "base_hash": "x"})
            assert r.status_code == 422 and r.json()["detail"]["line"] == 1, r.text
            assert client.get("/v1/hosts/h/harnesses/nope/settings").status_code == 404
            # A harness whose CLI isn't installed has no settings to edit; one whose CLI is present does.
            assert client.get("/v1/hosts/h/harnesses/jcode/settings").status_code == 404
            err(404, hs.run_op, "read", "jcode")
            assert client.get("/v1/hosts/h/harnesses/grok/settings").json()["files"]
            print("harness settings checks passed")
            # Impermanence bind-mounts single files: a rename onto one is EBUSY, so both the editor and
            # Claude's workspace-trust write land in place and leave no temp file (ours).
            import errno, json
            from pathlib import Path
            real_replace = os.replace
            def busy(src, dst): raise OSError(errno.EBUSY, "Device or resource busy")
            c = read("codex", "config")
            os.replace = busy
            hs.run_op("write", "codex", "config", c["text"].replace('model = "m"', 'model = "n"'), c["hash"])
            os.replace = real_replace
            assert 'model = "n"' in p.read_text() and not [n for n in os.listdir(p.parent) if n.startswith("." + p.name + ".")]
            from omnigent.harnesses.claude_native.bridge import _atomic_write_user_json
            cj = Path("claude-mounted.json").absolute(); cj.write_text("{}")
            os.replace = busy
            _atomic_write_user_json(cj, {"projects": {"x": {"hasTrustDialogAccepted": True}}})
            os.replace = real_replace
            assert json.loads(cj.read_text())["projects"]["x"]["hasTrustDialogAccepted"] and not list(cj.parent.glob(".claude-mounted.json.*"))
            EOF
            touch $out
          '';
        };

      formatter.${system} = pkgs.nixfmt-tree;
    };
}
