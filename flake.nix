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
  };

  outputs =
    {
      self,
      nixpkgs,
      pyproject-nix,
      uv2nix,
      pyproject-build-systems,
    }:
    let
      inherit (nixpkgs) lib;
      system = "x86_64-linux"; # shortcut: x86_64-linux only (all owner hosts); add systems if a consumer needs one
      pkgs = nixpkgs.legacyPackages.${system};

      workspace = uv2nix.lib.workspace.loadWorkspace { workspaceRoot = ./.; };
      pythonSet =
        (pkgs.callPackage pyproject-nix.build.packages { python = pkgs.python313; }).overrideScope
          (
            lib.composeManyExtensions [
              pyproject-build-systems.overlays.wheel
              (workspace.mkPyprojectOverlay { sourcePreference = "wheel"; })
              # The SDK's bundled claude (~313 MiB) won't run on NixOS (stub-ld) and is only a
              # fallback when no `claude` is on PATH; users bring claude-code from nixpkgs.
              (final: prev: {
                # prototype #19: default the SDK to our pinned CLI; the host daemon scrubs COPILOT_CLI_PATH.
                github-copilot-sdk = prev.github-copilot-sdk.overrideAttrs (old: {
                  postInstall = (old.postInstall or "") + ''
                    substituteInPlace $out/${final.python.sitePackages}/copilot/client.py \
                      --replace-fail 'env_cli_path = lookup.get("COPILOT_CLI_PATH")' \
                        'env_cli_path = lookup.get("COPILOT_CLI_PATH") or "${copilotCli}/bin/copilot"'
                  '';
                });
                # prototype #19: the bridge launcher shells out to dirname, absent from the runner's PATH.
                cursor-sdk = prev.cursor-sdk.overrideAttrs (old: {
                  postInstall = (old.postInstall or "") + ''
                    substituteInPlace $out/${final.python.sitePackages}/cursor_sdk/_vendor/bridge/bin/cursor-sdk-bridge \
                      --replace-fail '$(dirname' '$(${pkgs.coreutils}/bin/dirname'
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
      # github-copilot-sdk 1.0.35 speaks protocol 3; nixpkgs' CLI 1.0.129 speaks 4. Pin the SDK's CLI.
      copilotCli =
        (import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        }).github-copilot-cli.overrideAttrs
          (old: rec {
            version = "1.0.112";
            src = pkgs.fetchurl {
              url = "https://github.com/github/copilot-cli/releases/download/v${version}/github-copilot-${version}-linux-x64.tgz";
              hash = "sha256-ydyrndNN1TZjzuAE5iinmVORVYUPzU22qpTiYVsM4Vc=";
            };
          });
      venv = pythonSet.mkVirtualEnv "omnigent-env" workspace.deps.default;

      # Expose only the two CLIs. tmux goes first so it beats the tuios shim; the env defaults
      # can be overridden by the user (`--set-default`).
      omnigent =
        pkgs.runCommand "omnigent-${pythonSet.omnigent.version}"
          {
            nativeBuildInputs = [ pkgs.makeWrapper ];
            passthru = { inherit venv; };
            meta.mainProgram = "omni";
          }
          ''
            for bin in omni omnigent; do
              makeWrapper ${venv}/bin/$bin $out/bin/$bin \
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
          '';
    in
    {
      packages.${system} = {
        inherit omnigent;
        default = omnigent;
      }
      # prototype #19: one venv per SDK extra, plus all three
      // lib.genAttrs [ "cursor" "antigravity" "copilot" ] (
        e: pythonSet.mkVirtualEnv "omnigent-env-${e}" { omnigent-env = [ e ]; }
      )
      // {
        sdk-all = pythonSet.mkVirtualEnv "omnigent-env-all" workspace.deps.all;
        copilot-cli = copilotCli;
      };

      overlays.default = final: _prev: {
        omnigent = self.packages.${final.stdenv.hostPlatform.system}.omnigent;
      };

      nixosModules.default =
        { lib, pkgs, ... }:
        {
          imports = [ ./module.nix ];
          programs.omnigent.package = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.omnigent;
        };

      checks.${system} =
        let
          # The validation derivation the module adds to system.checks for a features list.
          featureCheck =
            features:
            lib.findFirst (d: d.name == "omnigent-features-check") (throw "no omnigent features check")
              (lib.nixosSystem {
                modules = [
                  self.nixosModules.default
                  {
                    programs.omnigent = {
                      enable = true;
                      inherit features;
                    };
                    boot.isContainer = true;
                    nixpkgs.hostPlatform = system;
                    system.stateVersion = "26.11";
                  }
                ];
              }).config.system.checks;
        in
        {
          features-known = featureCheck [ "factory" ];
          # Grep for our own flag name, not upstream's wording, so a reworded error can't break CI.
          features-unknown = pkgs.runCommand "omnigent-features-unknown" { } ''
            grep -F no_such_flag ${
              pkgs.testers.testBuildFailure (featureCheck [ "no_such_flag" ])
            }/testBuildFailure.log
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
            touch $out
          '';
        };

      # prototype #19: offline VM, so no paid service can be reached; each SDK harness runs to its auth stop.
      legacyPackages.${system}.sdk-extras-vm = pkgs.testers.runNixOSTest {
        name = "omnigent-sdk-extras";
        nodes.machine = {
          virtualisation.memorySize = 4096;
          environment.systemPackages = [
            pkgs.tmux
            pkgs.git
          ];
          environment.variables = {
            OMNIGENT_NO_UPDATE_CHECK = "1";
            # Fake keys get past omnigent's launch gate to each SDK's own auth failure; the VM is offline.
            CURSOR_API_KEY = "fake-key";
            COPILOT_GITHUB_TOKEN = "fake-token";
            # The host daemon scrubs env; forward the fake keys explicitly.
            OMNIGENT_RUNNER_ENV_PASSTHROUGH = "CURSOR_API_KEY,COPILOT_GITHUB_TOKEN";
          };
        };
        testScript =
          builtins.readFile ./proto-sdk-extras.py + "\nrun_all('${self.packages.${system}.sdk-all}')\n";
      };

      formatter.${system} = pkgs.nixfmt-tree;
    };
}
