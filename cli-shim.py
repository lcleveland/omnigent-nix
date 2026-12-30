# Runs before omnigent's CLI: removes what can't work on a Nix install, so it is gone rather
# than documented as "don't use". A KeyError or AttributeError here means upstream renamed
# something: the package-surface check fails the build.
import importlib.util
import sys

from omnigent.onboarding import extra_install, harness_install


def nix(name):
    return f"{name} is installed by NixOS: set programs.omnigent.harnesses.{name}.enable and rebuild"


def refuse(name):
    return ["sh", "-c", f"echo '{nix(name)}' >&2; exit 1"]


# Harness CLIs and SDK extras come from Nix; the store is read-only.
for module, name, stub in (
    (harness_install, "try_install_harness_cli", lambda key: harness_install.HarnessInstallResult(False, nix(key))),
    (harness_install, "install_harness_cli", lambda key: False),
    (harness_install, "harness_install_command", refuse),
    (harness_install, "harness_install_display", nix),
    (extra_install, "extra_install_command", refuse),
    (extra_install, "extra_install_display", nix),
):
    getattr(module, name)  # fail loudly if upstream renamed it
    setattr(module, name, stub)

from omnigent import cli  # noqa: E402  (after the patches, so lazy importers see them)

for group, names in (
    (cli.cli, ("setup", "upgrade", "update", "uninstall", "doctor", "_internal")),
    (cli.host, ("enable", "disable")),  # programs.omnigent.service replaces these
):
    for name in names:
        del group.commands[name]
# SDK harness commands only exist when their SDK was built in (harnesses.<family>.enable).
for name, module in (("copilot", "copilot"), ("cursor", "cursor_sdk")):
    if importlib.util.find_spec(module) is None:
        del cli.cli.commands[name]

sys.argv[0] = sys.argv.pop(1)  # the wrapper's own path, so re-execs go through this shim again
sys.exit(cli.main())
