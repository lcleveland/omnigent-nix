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

  # One env for login shells and the service: a mismatch makes `omni` respawn the server.
  env = {
    # harness_install turns on the web UI's harness panel (keys, logins); its installers are
    # patched out at build time, so nothing can install a harness from there.
    OMNIGENT_FEATURES = lib.concatStringsSep "," ([ "harness_install" ] ++ cfg.features);
  }
  // lib.optionalAttrs h.opencode.enable {
    ${opencodeSkip} = "1";
    # shortcut: a user value replaces this (the assertion below catches a missing entry); merge
    # comma lists if users need their own passthrough often
    OMNIGENT_RUNNER_ENV_PASSTHROUGH = lib.mkDefault opencodeSkip;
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
    harnesses = lib.mapAttrs (family: attr: {
      enable = lib.mkEnableOption "the ${family} harness";
      package = lib.mkPackageOption pkgs attr { };
    }) harnessAttrs;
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
        assertion =
          h.opencode.enable
          -> lib.elem opencodeSkip (lib.splitString "," sessionEnv.OMNIGENT_RUNNER_ENV_PASSTHROUGH);
        message = "OMNIGENT_RUNNER_ENV_PASSTHROUGH must include ${opencodeSkip} for the opencode harness.";
      }
    ];

    environment.systemPackages = [ finalPackage ] ++ harnessSlots;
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
