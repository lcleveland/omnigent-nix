# PROTOTYPE: does omnigent state survive a tmpfs-root reboot with plain impermanence? (issue #7)
# Wipe simulation copied from impermanence's own checks: / and /home are tmpfs, the qcow2 disk is /persist.
{ self, impermanence }:
{
  name = "omnigent-impermanence";
  nodes.machine =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [
        self.nixosModules.default
        impermanence.nixosModules.default
      ];
      programs.omnigent.enable = true;
      environment.systemPackages = [ pkgs.sqlite ];
      programs.omnigent.package = self.packages.x86_64-linux.default;
      virtualisation.memorySize = 2048;
      virtualisation.fileSystems = {
        "/" = {
          fsType = lib.mkForce "tmpfs";
          device = lib.mkForce "none";
          neededForBoot = true;
        };
        "/home" = {
          fsType = lib.mkForce "tmpfs";
          device = lib.mkForce "none";
          neededForBoot = true;
        };
        "/persist" = {
          device = "/dev/vda";
          fsType = "ext4";
          neededForBoot = true;
        };
      };
      users.users.alice = {
        isNormalUser = true;
        uid = 1000;
      };
      environment.persistence."/persist" = {
        directories = [ "/var/lib/nixos" ]; # keeps uid stable across boots
        users.alice.directories = config.programs.omnigent.persistedHomePaths;
      };
    };

  testScript = ''
    import shlex

    def as_alice(cmd):
        # login shell so PAM sessionVariables apply, as on a real host
        return machine.succeed(f"su - alice -c {shlex.quote(cmd)}")

    # identity omnigent keeps: host_id in config.yaml, the hosts row + migration head in chat.db
    state = 'grep host_id ~/.omnigent/config.yaml; sqlite3 ~/.omnigent/chat.db "select hex(host_id), created_at from hosts; select * from alembic_version"'

    machine.start(allow_reboot=True)
    machine.wait_for_unit("multi-user.target")
    machine.succeed("findmnt -n -o FSTYPE / | grep -x tmpfs")
    as_alice("test $OMNIGENT_NO_UPDATE_CHECK$DO_NOT_TRACK = 11")

    as_alice("touch ~/not-persisted")
    as_alice("omnigent start --no-open --non-interactive")
    machine.wait_until_succeeds("curl -sf http://127.0.0.1:6767/health")
    as_alice("mkdir -p ~/omnigent-projects/demo && echo hi > ~/omnigent-projects/demo/f")
    as_alice("omnigent stop")
    print(as_alice("find ~ -maxdepth 2 | sort"))
    before = as_alice(state)
    print(before)
    assert "host_id" in before

    machine.reboot()
    machine.wait_for_unit("multi-user.target")

    machine.fail("test -e /home/alice/not-persisted")
    machine.succeed("test -f /persist/home/alice/.omnigent/chat.db")
    after = as_alice(state)
    assert after == before, (before, after)
    as_alice("grep -x hi ~/omnigent-projects/demo/f")
    as_alice("omnigent start --no-open --non-interactive")
    machine.wait_until_succeeds("curl -sf http://127.0.0.1:6767/health")
    assert as_alice(state) == before
    as_alice("omnigent stop")
  '';
}
