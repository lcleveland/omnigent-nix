# Throwaway: the 11 nixpkgs harness CLIs from the omnigent-nix flake's locked nixpkgs, unfree allowed.
let
  flake = builtins.getFlake (toString ../..);
  pkgs = import flake.inputs.nixpkgs { system = "x86_64-linux"; config.allowUnfree = true; };
in
pkgs.symlinkJoin {
  name = "harness-clis";
  paths = with pkgs; [ claude-code codex pi-coding-agent qwen-code goose-cli cursor-cli kiro-cli antigravity-cli devin-cli grok-build opencode ];
}
