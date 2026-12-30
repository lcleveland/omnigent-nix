

# --- omnigent-nix: appended at build time. Harness CLIs come from Nix, so nothing offers or runs an
# install (web UI, daemon, CLI); the UI's key forms use separate checks and keep working.
_NIX_MANAGED = "harness CLIs are managed by Nix: set programs.omnigent.harnesses.<family>.enable and rebuild"


def ui_installable_harnesses() -> frozenset[str]:
    return frozenset()


def try_install_harness_cli(key: str) -> HarnessInstallResult:
    return HarnessInstallResult(False, _NIX_MANAGED)


def harness_install_display(key: str) -> str:
    return _NIX_MANAGED


# Shown in pickers and setup hints (it would say `npm install -g …` or `omni setup`); never run.
def harness_install_command(key: str) -> list[str]:
    return [_NIX_MANAGED]


def harness_setup_hint(harness: str | None) -> str:
    return _NIX_MANAGED
