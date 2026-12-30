# prototype #19 VM driver: appended call run_all(<sdk-all venv>) comes from flake.nix.
SPEC = """
import importlib.util as u
for m in ["cursor_sdk", "google.antigravity", "copilot"]:
    print("find_spec", m, u.find_spec(m) is not None)
from omnigent.onboarding.harness_readiness import configured_harness_map
r = configured_harness_map()
for k in ["cursor", "antigravity", "copilot"]:
    print("readiness", k, r.get(k))
"""


def show(label, cmd):
    rc, out = machine.execute(cmd)
    print(f"===== {label} (rc={rc})\n{out}")


def run_all(venv):
    sp = f"{venv}/lib/python3.13/site-packages"
    machine.wait_for_unit("multi-user.target")
    machine.succeed(f"cat > /tmp/spec.py <<'EOF'\n{SPEC}\nEOF")
    show("find_spec + readiness", f"cd /tmp && {venv}/bin/python -I /tmp/spec.py 2>&1")
    show("cursor node", f"{sp}/cursor_sdk/_vendor/bridge/bin/node --version 2>&1")
    show("cursor bridge", f"timeout 5 {sp}/cursor_sdk/_vendor/bridge/bin/cursor-sdk-bridge --verbose 2>&1 | head -5")
    show("localharness", f"{sp}/google/antigravity/bin/localharness --help 2>&1 | head -5")
    show("copilot env", "env | grep COPILOT")
    show("copilot sdk ping", f"cd /tmp && timeout 60 {venv}/bin/python -I -c 'import asyncio, copilot\nasync def m():\n c = copilot.CopilotClient(working_directory=\".\", log_level=\"error\"); await c.start(); print(await c.ping(\"hi\")); print(await c.get_auth_status()); await c.stop()\nasyncio.run(m())' 2>&1 | tail -5")
    for h in ["cursor", "antigravity", "copilot"]:
        show(
            f"run --harness {h}",
            f"cd /tmp && timeout 90 script -qec '{venv}/bin/omnigent run --harness {h} -p hi' /dev/null < /dev/null 2>&1 | tail -40",
        )
    show("processes", "ps -eo args | grep -E 'cursor-sdk-bridge|copilot|localharness' | grep -v grep")
    show("gate in-process", f"cd /tmp && {venv}/bin/python -I -c 'from omnigent.onboarding.harness_readiness import harness_is_configured as h; print([(k, h(k)) for k in (\"cursor\", \"copilot\")])' 2>&1")
    show("daemon env", "for p in $(pgrep -f omnigent); do echo \"$p $(tr '\\0' ' ' < /proc/$p/cmdline | cut -c1-200)\"; tr '\\0' '\\n' < /proc/$p/environ | grep -E 'CURSOR|COPILOT|^PATH' ; done")
    show("host log", "find / -xdev -path /nix -prune -o -name '*.log' -path '*omnigent*' -print 2>/dev/null | head; grep -rh -iE 'cursor|copilot' $(find / -xdev -path /nix -prune -o -name '*.log' -path '*omnigent*' -print 2>/dev/null) | tail -20")
    show("cursor runner log", "grep -l 'harness=cursor\\|cursor-sdk' /root/.omnigent/logs/runner/*.log | xargs grep -hiE 'error|bridge|auth|fetch|ENOTFOUND|EAI_AGAIN' | grep -v '^ ' | cut -c1-400 | tail -25")
