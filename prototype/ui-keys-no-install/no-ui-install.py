
# omnigent-nix: harness CLIs come from Nix (programs.omnigent.harnesses.<family>.enable),
# so the web UI must never offer or run an install. Credential entry is gated separately
# (ui_credential_configurable_harnesses / ui_install_key), so it keeps working.
def ui_installable_harnesses() -> frozenset[str]:
    return frozenset()


def try_install_harness_cli(key: str) -> HarnessInstallResult:
    return HarnessInstallResult(False, "harness CLIs are managed by Nix: set programs.omnigent.harnesses.<family>.enable")
