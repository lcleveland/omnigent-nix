# programs.omnigent: omnigent on PATH for every user, the harnesses it drives, and an optional
# systemd user service. Without the service, `omni` spawns its own host daemon and local server.
{
  config,
  options,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.omnigent;
  h = cfg.harnesses;

  # family -> nixpkgs attr (in-flake ones get their default from nixosModules.default).
  harnessAttrs = {
    claude = "claude-code";
    codex = "codex";
    pi = "pi-coding-agent";
    opencode = "opencode";
    qwen = "qwen-code";
    goose = "goose-cli";
    kimi = "kimi-code";
    hermes = "hermes-agent";
    cursor = "cursor-cli";
    kiro = "kiro-cli";
    antigravity = "antigravity-cli";
    devin = "devin-cli";
    genie = "genie";
    grok = "grok-build";
    jcode = "jcode";
    copilot = "github-copilot-cli";
  };
  # family -> narrowest home dir holding the settings it edits (#49).
  harnessHomes = {
    claude = ".claude";
    codex = ".codex";
    pi = ".pi/agent";
    opencode = ".config/opencode";
    qwen = ".qwen";
    goose = ".config/goose";
    kimi = ".kimi-code";
    hermes = ".hermes";
    cursor = ".cursor";
    kiro = ".kiro/settings";
    antigravity = ".gemini/antigravity-cli";
    devin = ".config/devin";
    genie = ".genie";
    grok = ".grok";
    jcode = ".jcode";
    copilot = ".copilot";
  };
  # Families whose native config is toml or yaml; json elsewhere, so unsupported ones still type-check
  # and reach the "unavailable" assertion.
  settingsFormats = lib.mapAttrs (_: _: pkgs.formats.json { }) harnessAttrs // {
    codex = pkgs.formats.toml { };
    kimi = pkgs.formats.toml { };
    hermes = pkgs.formats.yaml { };
  };
  # family -> /etc layer that sits under the user file (#51); every other family is unavailable.
  # omnigent/<f>.<ext> is read by omnigent's session builders (patches/py/harness-defaults.patch).
  settingsEtc = {
    codex = "codex/config.toml";
    qwen = "qwen-code/system-defaults.json";
    devin = "omnigent/devin.json";
    opencode = "omnigent/opencode.json";
    kimi = "omnigent/kimi.toml";
    hermes = "omnigent/hermes.yaml";
  };
  # Families that can run on omnigent's local provider (patches/py/local-provider-*.patch).
  localProviderFamilies = [
    "pi"
    "opencode"
    "goose"
    "qwen"
    "kimi"
    "hermes"
    "copilot"
  ];
  localPorts = {
    ollama = 11434;
    vllm = 8000;
    lmstudio = 1234;
    llamacpp = 8080;
  };
  keys = import ./harness-settings.nix;
  toGlob = g: lib.splitString "." (lib.replaceStrings [ "[]" ] [ ".[]" ] g);
  # Does glob match a prefix of path, so everything under a secret key counts too?
  globMatch =
    g: p:
    g == [ ]
    || (lib.head g == "**" && (globMatch (lib.tail g) p || (p != [ ] && globMatch g (lib.tail p))))
    || (
      p != [ ]
      && (lib.head g == lib.head p || (lib.head g == "*" && lib.head p != "[]"))
      && globMatch (lib.tail g) (lib.tail p)
    );
  leafPaths =
    p: v:
    if lib.isAttrs v && !lib.isDerivation v then
      lib.concatLists (lib.mapAttrsToList (k: leafPaths (p ++ [ k ])) v)
    else if lib.isList v then
      lib.concatMap (leafPaths (p ++ [ "[]" ])) v
    else
      [ p ];
  # shortcut: refuses `$VAR` references in secret paths too; allow the exact reference syntaxes if users ask
  secretLeaves =
    f:
    map (lib.concatStringsSep ".") (
      lib.filter (
        p: lib.any (g: globMatch (toGlob g) p) (keys.secretGlobs.common ++ keys.secretGlobs.${f})
      ) (leafPaths [ ] h.${f}.settings)
    );
  qwenFixedLists = lib.filter (
    k: lib.attrByPath (lib.splitString "." k) [ ] h.qwen.settings != [ ]
  ) keys.qwenListMergePaths;
  # Families whose omnigent harness is an SDK built into the venv.
  sdkExtras = [
    "antigravity"
    "copilot"
  ];
  wantedExtras = lib.filter (f: h.${f}.enable) sdkExtras;

  finalPackage =
    if wantedExtras == [ ] then
      cfg.package
    else
      (cfg.package.override
        or (throw "programs.omnigent.harnesses: SDK harnesses need an overridable package, like this flake's")
      )
        (
          old:
          {
            extras = lib.unique ((old.extras or [ ]) ++ wantedExtras);
          }
          // lib.optionalAttrs h.copilot.enable { copilot-cli = h.copilot.package; }
        );

  # omnigent drives opencode 2.0.x; nixpkgs' newer one works once the pin is skipped.
  # shortcut: drop with omnigent-ai/omnigent#14569 (the runner then honours the skip itself)
  opencodeSkip = "OMNIGENT_OPENCODE_SKIP_VERSION_CHECK";
  # bun unpacks a library into TMPDIR and must run it; /tmp may be noexec.
  opencode = pkgs.symlinkJoin {
    inherit (h.opencode.package) name meta;
    paths = [ h.opencode.package ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/opencode \
        --run 'export TMPDIR="''${XDG_RUNTIME_DIR:-$HOME/.cache}/opencode-tmp"; mkdir -p "$TMPDIR"'
    '';
  };

  # family -> the JSON Schema its settings editor warns from (#42), pinned at the shipped version.
  # shortcut: no antigravity: its only schema (antigravity.google/schemas/v1/settings.json) is
  # unversioned and republished often, so a hash would break; add it once a versioned copy exists.
  harnessSchemas = pkgs.linkFarm "omnigent-harness-schemas" (
    lib.mapAttrsToList
      (f: path: {
        name = "${f}.json";
        inherit path;
      })
      (
        lib.filterAttrs (f: _: h.${f}.enable) {
          # shortcut: schemastore lags claude and has no version tags, so this is a dated commit; bump with the CLI.
          claude = pkgs.fetchurl {
            url = "https://raw.githubusercontent.com/SchemaStore/schemastore/5e3e9063eb6dc7aec2bbe2cbbf851533610af7b7/src/schemas/json/claude-code-settings.json";
            hash = "sha256-H7fVciYosxxgjKXC+GpD/7CSz+4yqbhzv6eAxuC4aT0=";
          };
          # shortcut: the codex and qwen tags are written by hand; bump them when nixpkgs bumps the CLI.
          codex = pkgs.fetchurl {
            url = "https://raw.githubusercontent.com/openai/codex/rust-v0.180.0/codex-rs/core/config.schema.json";
            hash = "sha256-5f+QqMERSTW9HYHvChJ22WtQoiONpWseNDWmxUhP6do=";
          };
          qwen = pkgs.fetchurl {
            url = "https://raw.githubusercontent.com/QwenLM/qwen-code/v0.30.6/packages/vscode-ide-companion/schemas/settings.schema.json";
            hash = "sha256-8aMxg3pXRyMAFj06FdR9i2f51Lz8vLr0Di8lb3yvDGU=";
          };
          # These two ship their schema, so it always matches the installed version.
          pi = "${h.pi.package}/lib/node_modules/pi-monorepo/schemas/settings.schema.json";
          opencode = "${h.opencode.package}/share/config.json";
        }
      )
  );

  # One env for login shells and the service: a mismatch makes `omni` respawn the server.
  settingsEnv = {
    # harness_install turns on the web UI's harness panel (keys, logins); its installers are
    # patched out at build time, so nothing can install a harness from there.
    OMNIGENT_FEATURES = lib.concatStringsSep "," ([ "harness_install" ] ++ cfg.features);
    OMNIGENT_HARNESS_SCHEMA_DIR = "${harnessSchemas}";
  }
  // lib.optionalAttrs h.opencode.enable {
    ${opencodeSkip} = "1";
  }
  // lib.optionalAttrs (cfg.terminalTheme != null) {
    OMNIGENT_TERMINAL_THEME = cfg.terminalTheme;
  }
  // lib.optionalAttrs (!cfg.trustWorkspace) {
    OMNIGENT_TRUST_WORKSPACE = "0";
  }
  // lib.optionalAttrs (cfg.localProvider.default != "auto") {
    OMNIGENT_LOCAL_PROVIDER = cfg.localProvider.default;
  }
  // lib.optionalAttrs (cfg.localProvider.ports != localPorts) {
    OMNIGENT_LOCAL_PROVIDER_PORTS = lib.concatStringsSep "," (
      lib.mapAttrsToList (k: p: "${k}=${toString p}") cfg.localProvider.ports
    );
  }
  // lib.listToAttrs (
    map (f: lib.nameValuePair "OMNIGENT_${lib.toUpper f}_LOCAL_PROVIDER" "0") (
      lib.filter (f: !h.${f}.localProvider) localProviderFamilies
    )
  );
  # Runners get an allowlisted env (omnigent host/connect.py), so every setting above is forwarded.
  # shortcut: a user value replaces this (the assertion below catches a missing entry); merge
  # comma lists if users need their own passthrough often
  env = settingsEnv // {
    OMNIGENT_RUNNER_ENV_PASSTHROUGH = lib.mkDefault (
      lib.concatStringsSep "," (lib.attrNames settingsEnv)
    );
  };
  sessionEnv = lib.getAttrs (lib.attrNames env) config.environment.sessionVariables;
  # What the rest of the config installs, so a harness the user already has isn't added again.
  # shortcut: matches meta.mainProgram only; wrappers without meta and installs outside this config
  # (nix profile, standalone home-manager) aren't seen, detect by bin/ if users hit that.
  # Another module whose systemPackages mkIf reads config.environment.systemPackages would now recurse.
  installedElsewhere =
    lib.concatMap (d: d.value) (
      lib.filter (
        d: d.file != toString ./module.nix
      ) options.environment.systemPackages.definitionsWithLocations
    )
    ++ lib.concatMap (u: u.packages) (lib.attrValues config.users.users)
    ++ lib.concatMap (u: u.home.packages) (lib.attrValues (config.home-manager.users or { }));
  providedBy =
    p:
    lib.findFirst (
      o: (o.meta.mainProgram or null) != null && o.meta.mainProgram == (p.meta.mainProgram or null)
    ) null installedElsewhere;
  harnessList = map (
    f:
    let
      mine = h.${f}.package;
    in
    {
      inherit f;
      pkg = if f == "opencode" then opencode else mine;
      theirs = providedBy mine;
    }
  ) (lib.filter (f: h.${f}.enable) (lib.attrNames harnessAttrs));
  skipped = lib.filter (x: x.theirs != null) harnessList;
  # Same length whatever is detected: a filter here would make systemPackages depend on itself.
  harnessSlots = map (x: if x.theirs != null then pkgs.emptyDirectory else x.pkg) harnessList;
  installedHarnesses = map (x: x.pkg) (lib.filter (x: x.theirs == null) harnessList);
in
{
  options.programs.omnigent = {
    enable = lib.mkEnableOption "omnigent";
    package = lib.mkPackageOption pkgs "omnigent" { };
    harnesses = lib.mapAttrs (
      family: attr:
      {
        enable = lib.mkEnableOption "the ${family} harness";
        package = lib.mkPackageOption pkgs attr { };
        settings = lib.mkOption {
          inherit (settingsFormats.${family}) type;
          default = { };
          description =
            if settingsEtc ? ${family} then
              ''
                ${family} defaults, written to `/etc/${settingsEtc.${family}}`. ${
                  if lib.hasPrefix "omnigent/" settingsEtc.${family} then
                    "They apply only inside omnigent sessions, merged"
                  else
                    "They apply outside omnigent too, and sit"
                } under the user's own file, so web UI and in-harness edits
                win. Project files, `-c` flags and omnigent's session `model` can also beat them.${
                  lib.optionalString
                    (lib.elem family [
                      "opencode"
                      "hermes"
                    ])
                    " A session leaves out the keys it owns (hooks, MCP servers, permissions${
                       lib.optionalString (family == "hermes") ", messaging gateways"
                     })."
                }
                No secrets: the Nix store is world-readable, so keys, tokens and every `env`/`headers`
                value are refused at eval.${
                  lib.optionalString (
                    family == "qwen"
                  ) " Lists at qwen's concat/union merge paths are refused too: users could never remove them."
                }
              ''
            else
              "Nix defaults unavailable for ${family}; set it in the web UI. Any value fails eval.";
        };
      }
      // lib.optionalAttrs (lib.elem family localProviderFamilies) {
        localProvider = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description =
            if family == "hermes" then
              "Route bundled hermes to omnigent's detected local provider (see `localProvider`); set false to use hermes's own provider config."
            else
              "Route ${family} to omnigent's detected local provider (see `localProvider`) when it has no login or key of its own; set false to never do that.";
        };
      }
    ) harnessAttrs;
    terminalTheme = lib.mkOption {
      type = lib.types.nullOr (
        lib.types.enum [
          "dark"
          "light"
        ]
      );
      default = "dark";
      description = "Theme `omnigent attach` uses until `/theme` saves one; null shows the first-run picker.";
    };
    trustWorkspace = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Pi and devin sessions trust the workspace omnigent picked, as claude, codex, cursor and kimi
        sessions always do; set false to get their trust prompts back.
      '';
    };
    localProvider = {
      default = lib.mkOption {
        type = lib.types.enum ([ "auto" ] ++ lib.attrNames localPorts);
        default = "auto";
        description = ''
          The local OpenAI-compatible server omnigent detects and routes harnesses to. `auto`
          adopts the first that answers, in the order ollama, vllm, lmstudio, llamacpp; a named
          kind probes only that one.
        '';
      };
      ports = lib.mapAttrs (
        kind: port:
        lib.mkOption {
          type = lib.types.port;
          default = port;
          description = "Port the ${kind} server listens on at 127.0.0.1.";
        }
      ) localPorts;
    };
    features = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "-?[a-z0-9_]+");
      # Upstream ships these betas off; this is a starting set. Setting the option replaces it.
      default = [
        "factory"
        "factory_home_ideas"
        "canvas"
        "usage_page"
        "session_overview"
        "side_chat_anchors"
        "vega_lite_charts"
        "workspace_sidebar_v2"
        "pull_requests_v2"
        "terminal_file_upload"
        "terminal_theme_colors"
        "splittable_terminal_view_ui"
      ];
      example = [
        "factory"
        "-claude_osc_status"
      ];
      description = ''
        OMNIGENT_FEATURES names (`-name` disables one). Defaults to a starting set of betas
        (Factory, Canvas, usage pages, the new sidebars); setting this replaces that set. Names are checked against the
        packaged release at build time, so a flag a version bump removed fails the rebuild
        instead of omnigent's startup.
      '';
    };
    service = {
      enable = lib.mkEnableOption "a systemd user service that keeps omnigent's host and local server running";
      users = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Users the service runs for (every other user manager skips it).";
      };
      startAtBoot = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Start at boot instead of at login, by enabling linger for `users`. Keys in the
          keyring can't be read until the user logs in.
        '';
      };
    };
    persistedHomePaths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        ".omnigent"
        "omnigent-projects"
      ];
      readOnly = true;
      description = ''
        Home-relative directories that hold omnigent state, for an impermanence setup to
        persist, e.g. `itera.impermanence.users.<name>.directories`. Persist `.omnigent` whole:
        chat.db's WAL files live beside it.
      '';
    };
    harnessHomePaths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      # Skipped harnesses (installed elsewhere) count: their dir still holds the settings.
      default = map (f: harnessHomes.${f}) (lib.filter (f: h.${f}.enable) (lib.attrNames harnessAttrs));
      defaultText = lib.literalMD "the config dirs of the enabled harnesses";
      readOnly = true;
      description = ''
        Home-relative config directories of the enabled harnesses, so settings changed in the
        web UI survive a reboot on an impermanence setup. Not part of `persistedHomePaths`:
        wire it in yourself. These directories hold credentials and session logs.
        `~/.claude.json` is a file and isn't covered. Drop directories you already persist
        (impermanence rejects duplicates), e.g.
        `lib.subtractLists [ ".claude" ] config.programs.omnigent.harnessHomePaths`.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.service.enable -> cfg.service.users != [ ];
        message = "programs.omnigent.service.users must list who the service runs for.";
      }
      {
        assertion = lib.all (
          n: lib.elem n (lib.splitString "," sessionEnv.OMNIGENT_RUNNER_ENV_PASSTHROUGH)
        ) (lib.attrNames settingsEnv);
        message = "OMNIGENT_RUNNER_ENV_PASSTHROUGH must include ${lib.concatStringsSep "," (lib.attrNames settingsEnv)} so sessions see these settings.";
      }
      {
        assertion = qwenFixedLists == [ ];
        message = "programs.omnigent.harnesses.qwen.settings: lists at ${lib.concatStringsSep ", " qwenFixedLists} merge into the user's and could never be removed; set them in the web UI.";
      }
    ]
    ++ lib.mapAttrsToList (f: _: {
      assertion = h.${f}.settings == { } || settingsEtc ? ${f};
      message = "Nix defaults unavailable for ${f}; set it in the web UI (programs.omnigent.harnesses.${f}.settings).";
    }) harnessAttrs
    ++ lib.mapAttrsToList (f: _: {
      assertion = secretLeaves f == [ ];
      message = "programs.omnigent.harnesses.${f}.settings: ${lib.concatStringsSep ", " (secretLeaves f)} hold secrets, and the Nix store is world-readable; set them in the web UI.";
    }) settingsEtc;

    environment.systemPackages = [ finalPackage ] ++ harnessSlots;
    environment.etc = lib.mapAttrs' (
      f: path:
      lib.nameValuePair path { source = settingsFormats.${f}.generate "${f}-settings" h.${f}.settings; }
    ) (lib.filterAttrs (f: _: h.${f}.settings != { }) settingsEtc);
    warnings = map (
      x:
      "programs.omnigent.harnesses.${x.f}: using ${lib.getName x.theirs} from elsewhere in your config instead of installing it again"
      + lib.optionalString (x.f == "opencode") " (omnigent's opencode TMPDIR fix doesn't apply to it)"
    ) skipped;
    # Every login gets the same flags (PAM).
    environment.sessionVariables = env;

    # Validate with upstream's own resolver; retired names only warn.
    system.checks = lib.optional (cfg.features != [ ]) (
      pkgs.runCommand "omnigent-features-check" { } ''
        ${
          finalPackage.venv
            or (throw "programs.omnigent.features needs a package with passthru.venv, like this flake's")
        }/bin/python -c 'from omnigent.server.feature_flags import resolve_feature_flags; resolve_feature_flags({"OMNIGENT_FEATURES": "${env.OMNIGENT_FEATURES}"})'
        touch $out
      ''
    );

    systemd.user.services.omnigent = lib.mkIf cfg.service.enable {
      description = "omnigent host and local server";
      wantedBy = [ "default.target" ];
      # The system profile, so sessions find whatever harnesses the profile holds.
      path = [
        "/run/wrappers"
        "/etc/profiles/per-user/%u"
        "/run/current-system/sw"
      ];
      environment = sessionEnv;
      # A switch that adds, drops or bumps a harness restarts the service, so it sees the change.
      restartTriggers = installedHarnesses;
      unitConfig.ConditionUser = map (u: "|${u}") cfg.service.users;
      serviceConfig = {
        ExecStart = "${finalPackage}/bin/omni host-service-entry --local";
        # upstream's own unit (host/service.py): 78 = auth/config failure, 143 = `omni stop`
        Restart = "on-failure";
        RestartPreventExitStatus = "78 143";
        RestartSec = "10s";
      };
    };
    users.users = lib.mkIf cfg.service.enable (
      lib.genAttrs cfg.service.users (_: {
        linger = lib.mkDefault cfg.service.startAtBoot;
      })
    );
  };
}
