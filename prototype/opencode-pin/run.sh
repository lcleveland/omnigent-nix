#!/usr/bin/env bash
# PROTOTYPE (issue #17), throwaway. Runs one opencode-native turn through omnigent
# in a private user+net+pid+mount namespace, so its :6767, daemon registry, tmux
# and /proc are separate from the owner's running omnigent. Ollama is reached
# through a unix-socket bridge into the namespace.
# usage: run.sh <omnigent-store-path> <opencode-store-path> <state-dir>
set -euo pipefail
OMNI=$1 OC=$2 T=$3
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$T"
sock=$T/ollama.sock; rm -f "$sock"
socat UNIX-LISTEN:"$sock",fork TCP:127.0.0.1:11434 & bridge=$!
trap 'kill $bridge 2>/dev/null' EXIT
env -i TERM=xterm-256color LANG=C.UTF-8 \
  PATH="$OMNI/bin:$OC/bin:/run/current-system/sw/bin" \
  T="$T" SOCK="$sock" PROMPT_TEXT="${PROMPT_TEXT:-Reply with exactly the word PONG and nothing else.}" \
  SKIP="${SKIP-1}" DEBUG="${DEBUG:-}" NOPASS="${NOPASS:-}" POLLS="${POLLS:-60}" UID0=$(id -u) GID0=$(id -g) \
  unshare --user --map-root-user --net --pid --fork --mount --mount-proc \
  bash "$here/inner.sh"
