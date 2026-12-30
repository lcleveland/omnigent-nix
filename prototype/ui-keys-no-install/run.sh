#!/usr/bin/env bash
# PROTOTYPE, throwaway. Runs a second omnigent (harness_install on, no-ui-install.py
# appended) in a private user+net+pid+mount namespace with a throwaway HOME, then
# drives its web API/UI with a fake key. Never touches the owner's omnigent.
# usage: run.sh <omnigent-store-path> <chromium-store-path> <state-dir> [patch=1]
set -euo pipefail
OMNI=$1 CHR=$2 T=$3 PATCH=${4:-1}
here=$(cd "$(dirname "$0")" && pwd)
rm -rf "$T"; mkdir -p "$T"
HI=$(dirname "$(readlink -f "$OMNI/bin/omni")")/..; HI=$(grep -o '/nix/store/[^ "]*-omnigent-env' "$OMNI/bin/omni" | head -1)
HI=$(ls -d "$HI"/lib/python3*/site-packages)/omnigent/onboarding/harness_install.py
cp "$HI" "$T/harness_install.py"; chmod u+w "$T/harness_install.py"
[ "$PATCH" = 1 ] && cat "$here/no-ui-install.py" >> "$T/harness_install.py"
env -i TERM=xterm-256color LANG=C.UTF-8 \
  PATH="$OMNI/bin:$CHR/bin:$(dirname "$(readlink -f /run/current-system/sw/bin/claude)"):/run/current-system/sw/bin" \
  T="$T" HI="$HI" UI="${UI:-}" NOKEY="${NOKEY:-}" UIDIR="$here" UID0=$(id -u) GID0=$(id -g) \
  unshare --user --map-root-user --net --pid --fork --mount --mount-proc \
  bash "$here/inner.sh"
