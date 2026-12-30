

# --- omnigent-nix: appended at build time. SDK extras are built in by
# programs.omnigent.harnesses.<family>.enable; the store is read-only.
_NIX_MANAGED = "SDK harnesses are managed by Nix: set programs.omnigent.harnesses.<family>.enable and rebuild"


def extra_install_command(extra: str) -> list[str]:
    return ["sh", "-c", f"echo '{_NIX_MANAGED}' >&2; exit 1"]


def extra_install_display(extra: str) -> str:
    return _NIX_MANAGED
