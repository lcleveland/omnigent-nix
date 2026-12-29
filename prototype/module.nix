# PROTOTYPE stub: only what the impermanence VM test needs.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.omnigent;
in
{
  options.programs.omnigent = {
    enable = lib.mkEnableOption "omnigent";
    package = lib.mkOption { type = lib.types.package; };
    persistedHomePaths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        ".omnigent"
        "omnigent-projects"
      ];
      readOnly = true;
    };
  };
  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];
    environment.sessionVariables = {
      OMNIGENT_NO_UPDATE_CHECK = "1";
      DO_NOT_TRACK = "1";
    };
  };
}
