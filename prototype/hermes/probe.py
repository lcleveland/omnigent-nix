# PROTOTYPE (issue #15): ask omnigent 0.27's own code about the `hermes` on PATH.
# Run with the omnigent venv python, an isolated HOME and PATH=<hermes>/bin:<tmux>/bin.
import asyncio, shutil, sys, time
from omnigent.onboarding.harness_install import HERMES_KEY, harness_install_spec, _harness_cli_version_string
from omnigent.onboarding.harness_readiness import configured_harness_map

hermes = shutil.which("hermes")
t = time.monotonic()
print("version probe:", _harness_cli_version_string(harness_install_spec(HERMES_KEY), hermes), f"({time.monotonic() - t:.1f}s)")
print("readiness:", {k: v for k, v in configured_harness_map().items() if "hermes" in k})

if "--turn" in sys.argv:  # one real turn through omnigent's headless hermes executor
    from omnigent.inner.hermes_harness import _build_hermes_executor
    async def turn():
        ex = _build_hermes_executor()
        async for ev in ex.run_turn([{"role": "user", "content": "Reply with exactly: PONG"}], [], ""):
            print("event:", type(ev).__name__, repr(ev)[:300])
        await ex.close()
    asyncio.run(turn())
