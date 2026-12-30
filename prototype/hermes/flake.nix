# PROTOTYPE (issue #15, throwaway): two routes to a hermes >= 0.17.0 for omnigent.
# No `follows`: each input builds against its own pinned nixpkgs, as upstream tests it.
{
  inputs = {
    hermes-agent.url = "github:NousResearch/hermes-agent/v1.1.2";
    llm-agents.url = "github:numtide/llm-agents.nix/4a9b839ee2688cec960a0fc490e82b16a4b1daaa";
  };
  outputs =
    { hermes-agent, llm-agents, ... }:
    let
      system = "x86_64-linux";
    in
    {
      packages.${system} = {
        # Route 1: upstream flake; its version arg defaults to 0.0.0 (nix/hermes-agent.nix:46).
        upstream = hermes-agent.packages.${system}.default.override { version = "1.1.2"; };
        upstream-unpatched = hermes-agent.packages.${system}.default;
        # Route 2: numtide/llm-agents.nix.
        llm-agents = llm-agents.packages.${system}.hermes-agent;
      };
    };
}
