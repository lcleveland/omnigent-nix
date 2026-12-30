#!/usr/bin/env bash
# PROTOTYPE: runs inside the namespace made by run.sh.
set -uo pipefail
if [ -z "${PHASE2:-}" ]; then
  set -e
  ip link set lo up
  mount --bind "$T/harness_install.py" "$HI"   # same bytes the build-time append would produce
  mount --bind "$T" /srv; mount -t tmpfs -o mode=1777 tmpfs /tmp
  PHASE2=1 T=/srv exec unshare --user --map-user="$UID0" --map-group="$GID0" bash "$0"
fi
export HOME=$T/home TMPDIR=/tmp XDG_RUNTIME_DIR=$T/run OMNIGENT_FEATURES=harness_install
mkdir -p "$HOME" "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
B=http://127.0.0.1:6767
omni start >"$T/start.log" 2>&1
for i in $(seq 60); do curl -sf $B/health >/dev/null 2>&1 && break; sleep 1; done
sleep 8  # let the local host daemon connect
j() { curl -s "$@"; echo; }
echo "== installable_harnesses / harness_install_enabled"
j $B/v1/info | jq -c "{harness_install_enabled, installable_harnesses, features}"
echo "== hosts"; j $B/v1/hosts | tee "$T/hosts.json" | head -c 1500; echo
H=$(jq -r '(.data // .hosts // .)[0].host_id' "$T/hosts.json")
echo "host=$H"
if [ -z "${NOKEY:-}" ]; then echo "== install claude (expect refusal)"; j -X POST "$B/v1/hosts/$H/harnesses/claude/install"
echo "== credential claude key"; j -X POST -H 'content-type: application/json' -d '{"kind":"key","secret":"sk-test-fake"}' "$B/v1/hosts/$H/harnesses/claude/credential"
echo "== credential codex key"; j -X POST -H 'content-type: application/json' -d '{"kind":"key","secret":"sk-test-fake"}' "$B/v1/hosts/$H/harnesses/codex/credential"
fi; echo "== where did it land"; ls -la "$HOME/.omnigent"; grep -rl "sk-test-fake" "$HOME" "$T/run" 2>/dev/null; echo "-- config.yaml"; cat "$HOME/.omnigent/config.yaml" 2>/dev/null
if [ -n "${UI:-}" ]; then
  chromium --headless=new --no-sandbox --disable-gpu --remote-debugging-port=9222 --user-data-dir=/tmp/chr about:blank >/tmp/chr.log 2>&1 &
  sleep 4; PY=$(grep -o '/nix/store/[^ "]*-omnigent-env/bin/python' "$(command -v omni)" | head -1)
  mkdir -p "$T/shots"; "$PY" -I "$UIDIR/cdp.py" "$T/shots" "$UI"
fi
omni stop >/dev/null 2>&1
