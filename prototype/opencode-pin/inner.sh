#!/usr/bin/env bash
# PROTOTYPE: runs inside the namespace made by run.sh.
set -uo pipefail
if [ -z "${PHASE2:-}" ]; then
  # Phase 1, as namespace root: loopback up, hide the real /tmp behind a private
  # exec-able tmpfs (omnigent writes /tmp/omnigent-$UID regardless of TMPDIR; the
  # host /tmp is noexec and opencode's TUI dlopens a .so it extracts to TMPDIR),
  # then drop back to our real uid.
  set -e
  ip link set lo up
  mount --bind "$T" /srv; mount -t tmpfs -o mode=1777 tmpfs /tmp
  PHASE2=1 T=/srv SOCK=/srv/ollama.sock exec unshare --user --map-user="$UID0" --map-group="$GID0" bash "$0"
fi
socat TCP-LISTEN:11434,bind=127.0.0.1,fork,reuseaddr UNIX-CONNECT:"$SOCK" &
export HOME=$T/home TMPDIR=/tmp TMUX_TMPDIR=/tmp XDG_RUNTIME_DIR=$T/run
mkdir -p "$HOME/.config/opencode" "$XDG_RUNTIME_DIR" "$T/ws"
chmod 700 "$XDG_RUNTIME_DIR"
echo BANANA42 > "$T/ws/note.txt"
cat > "$HOME/.config/opencode/opencode.json" <<'J'
{
  "$schema": "https://opencode.ai/config.json",
  "providers": {
    "ollama": {
      "name": "Ollama",
      "package": "@opencode/ai/providers/openai-compatible",
      "settings": { "baseURL": "http://127.0.0.1:11434/v1" },
      "models": { "qwen4:35b-a3b": { "name": "qwen4 35b-a3b" } }
    }
  },
  "model": "ollama/qwen4:35b-a3b"
}
J
if [ -n "$SKIP" ]; then
  export OMNIGENT_OPENCODE_SKIP_VERSION_CHECK=1
  [ -n "$NOPASS" ] || export OMNIGENT_RUNNER_ENV_PASSTHROUGH=OMNIGENT_OPENCODE_SKIP_VERSION_CHECK
fi
export OMNIGENT_HARNESS_STDERR_ENABLED=1
echo "== opencode --version: $(opencode --version)"
TMUX_BIN=$(grep -o "/nix/store/[^:]*-tmux-[^:/]*/bin" "$(command -v omni)" | head -1)/tmux  # the tmux omnigent itself uses
cd "$T/ws"
[ -n "${DEBUG:-}" ] && { bash "$(dirname "$0")/debug.sh"; omni stop >/dev/null 2>&1; exit; }
echo "== session create"
id=$(omni session create --agent opencode --title proto17 -m "$PROMPT_TEXT" 2>"$T/create.err") || { cat "$T/create.err"; }
echo "id=$id"
for i in $(seq 1 ${POLLS:-60}); do
  sleep 5
  omni session export --id "$id" -o "$T/export.jsonl" >/dev/null 2>&1 || continue
  if jq -e -s 'any(.[]; .record_type=="item" and .role=="assistant")' "$T/export.jsonl" >/dev/null; then
    echo "== assistant reply after $((i*5))s"; break
  fi
done
cat "$T/export.jsonl" 2>/dev/null | cut -c1-600
echo "== TUI pane (is the opencode TUI alive?)"
for s in /tmp/omnigent-terminal-*/tmux.sock; do $TMUX_BIN -S "$s" capture-pane -p -t "$($TMUX_BIN -S "$s" list-panes -a -F '#{pane_id}' | head -1)" 2>&1 | grep -v '^\s*$' | head -25; done
echo "== opencode log errors"; grep -h 'level=ERROR' "$HOME"/.omnigent/opencode-native/*/xdg-data/opencode/log/opencode.log | cut -c1-300
echo "== logs"; find "$HOME/.omnigent" -name '*.log' 2>/dev/null
omni stop >/dev/null 2>&1
