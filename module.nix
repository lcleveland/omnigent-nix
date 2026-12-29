# programs.omnigent: puts omnigent on PATH for every user. There is no systemd unit:
# `omni` spawns and manages its own host daemon and local server.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.omnigent;
  features = lib.concatStringsSep "," cfg.features;
in
{
  options.programs.omnigent = {
    enable = lib.mkEnableOption "omnigent";
    package = lib.mkPackageOption pkgs "omnigent" { };
    features = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "-?[a-z0-9_]+");
      default = [ ];
      example = [
        "factory"
        "-claude_osc_status"
      ];
      description = ''
        OMNIGENT_FEATURES names (`-name` disables one). Names are checked against the
        packaged release at build time, so a flag a version bump removed fails the rebuild
        instead of omnigent's startup.
      '';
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
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];
    # sessionVariables reach every login (PAM), so shells agree; a mismatch makes `omni`
    # kill and respawn its daemon.
    environment.sessionVariables = {
      OMNIGENT_NO_UPDATE_CHECK = "1";
      DO_NOT_TRACK = "1";
    }
    // lib.optionalAttrs (cfg.features != [ ]) { OMNIGENT_FEATURES = features; };

    # Validate with upstream's own resolver; retired names only warn.
    system.checks = lib.optional (cfg.features != [ ]) (
      pkgs.runCommand "omnigent-features-check" { } ''
        ${cfg.package.venv}/bin/python -c 'from omnigent.server.feature_flags import resolve_feature_flags; resolve_feature_flags({"OMNIGENT_FEATURES": "${features}"})'
        touch $out
      ''
    );
  };
}
