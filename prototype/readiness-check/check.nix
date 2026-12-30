# Throwaway: omnigent's own binary+version gate (harness_cli_installed) per harness, in the build sandbox.
let
  flake = builtins.getFlake (toString ../..);
  pkgs = import flake.inputs.nixpkgs { system = "x86_64-linux"; config.allowUnfree = true; };
  venv = flake.packages.x86_64-linux.default.venv;
  # install key (omnigent's name) -> package; versions live only in omnigent's install specs.
  harnesses = with pkgs; {
    anthropic = claude-code; openai = codex; pi = pi-coding-agent; qwen = qwen-code; goose = goose-cli;
    cursor = cursor-cli; kiro = kiro-cli; gemini = antigravity-cli; devin = devin-cli; grok = grok-build;
    opencode = opencode;
  };
  readinessCheck = name: env: hs: pkgs.runCommand "omnigent-readiness-${name}" env ''
    # Keep stdenv coreutils on PATH: cursor-agent's launcher script needs basename/dirname/realpath.
    export HOME=$TMPDIR PATH=${pkgs.lib.makeBinPath (builtins.attrValues hs)}:$PATH
    ${venv}/bin/python - ${toString (builtins.attrNames hs)} <<'PY'
    import sys
    from omnigent.onboarding.harness_install import harness_cli_installed, harness_cli_version
    bad = [k for k in sys.argv[1:] if print(k, *harness_cli_version(k), flush=True) or not harness_cli_installed(k)]
    sys.exit(f"not installed or out of range: {bad}" if bad else 0)
    PY
    touch $out
  '';
  # A harness whose binary prints a too-old version.
  oldClaude = pkgs.writeShellScriptBin "claude" "echo '1.0.0 (Claude Code)'";
  failLog = drv: pkgs.runCommand "${drv.name}-fails" { } ''
    grep -F "not installed or out of range" ${pkgs.testers.testBuildFailure drv}/testBuildFailure.log && touch $out
  '';
in
{
  # The module sets this for opencode (nixpkgs ships 2.6.x, upstream pins <2.1.0).
  all = readinessCheck "all" { OMNIGENT_OPENCODE_SKIP_VERSION_CHECK = 1; } harnesses;
  opencode-no-skip = failLog (readinessCheck "opencode-no-skip" { } { inherit (harnesses) opencode; });
  too-old = failLog (readinessCheck "too-old" { } { anthropic = oldClaude; });
  missing = failLog (readinessCheck "missing" { } { anthropic = pkgs.emptyDirectory; });
}
