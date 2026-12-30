# Runs before omnigent's CLI: removes commands that can't work on a Nix install, so they are gone
# rather than documented as "don't use" (installers are patched out at build time: patches/).
# A KeyError here means upstream renamed a command: the package-surface check fails the build.
import importlib.util
import sys

from omnigent import cli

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
