

# --- omnigent-nix: appended at build time. On NixOS every program and its libc live under
# /nix/store (reached via /run/current-system and /etc/static), so the sandbox needs them read-only.
_DEFAULT_RO_DIRS = (*_DEFAULT_RO_DIRS, "/nix/store", "/run/current-system", "/etc/static")
