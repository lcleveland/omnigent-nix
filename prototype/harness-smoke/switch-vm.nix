# PROTOTYPE (throwaway, issue #16): does an already-running omni daemon (frozen PATH) see a harness
# added to environment.systemPackages by a switch, without `omni stop`?
# Run: nix build --impure -f prototype/harness-smoke/switch-vm.nix -L
let
  flake = builtins.getFlake (toString ../..);
  pkgs = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
in
pkgs.testers.runNixOSTest {
  name = "omnigent-harness-switch";
  nodes.machine =
    { pkgs, ... }:
    {
      imports = [ flake.nixosModules.default ];
      programs.omnigent.enable = true;
      users.users.alice.isNormalUser = true;
      environment.systemPackages = [ pkgs.curl pkgs.jq ];
      virtualisation.memorySize = 4096;
      # goose-cli: free, and readiness reports plain `true` once the binary is found (no auth step).
      specialisation.goose.configuration.environment.systemPackages = [ pkgs.goose-cli ];
    };
  testScript = ''
    import json, re
    machine.wait_for_unit("multi-user.target")
    out = machine.succeed("su - alice -c 'omni start --no-open --non-interactive' 2>&1")
    m = re.search(r"server: (http://\S+)", out)
    assert m, out
    url = m.group(1)
    def goose():
        hosts = json.loads(machine.succeed(f"curl -sf {url}/v1/hosts"))["hosts"]
        return hosts[0]["configured_harnesses"]["goose-native"] if hosts else None
    machine.wait_until_succeeds(f"curl -sf {url}/v1/hosts | jq -e '.hosts | length > 0'", timeout=120)
    pid = machine.succeed("pgrep -u alice -f omnigent.host._daemon_entry").split()[0]
    print("daemon PATH:", machine.succeed(f"tr '\\0' '\\n' < /proc/{pid}/environ | grep ^PATH="))
    before = goose()
    print("goose-native before switch:", before)
    assert before is not True
    machine.succeed("/run/current-system/specialisation/goose/bin/switch-to-configuration test")
    machine.succeed("su - alice -c 'command -v goose'")
    # Full readiness refresh runs every 60s (omnigent/host/connect.py:383).
    machine.wait_until_succeeds(f"curl -sf {url}/v1/hosts | jq -e '.hosts[0].configured_harnesses[\"goose-native\"] == true'", timeout=180)
    assert pid == machine.succeed("pgrep -u alice -f omnigent.host._daemon_entry").split()[0], "daemon restarted"
    print("goose-native after switch:", goose(), "same daemon pid", pid)
  '';
}
