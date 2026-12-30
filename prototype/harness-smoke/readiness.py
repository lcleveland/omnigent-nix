# Throwaway: print omnigent 0.27's readiness map (the one the host daemon sends in its hello) for the 11 nixpkgs CLIs.
import json, shutil
from omnigent.onboarding.harness_readiness import configured_harness_map
from omnigent.onboarding.harness_install import harness_cli_binary, harness_cli_installed
ids = ["claude-native", "claude-sdk", "codex-native", "codex", "pi-native", "pi", "qwen-native", "qwen",
       "goose-native", "goose", "cursor-native", "kiro-native", "antigravity-native", "devin-native", "grok", "opencode-native"]
m = configured_harness_map()
for i in ids:
    print(f"{i:20} {m.get(i, '<absent>')!s:18}")
print("tmux:", shutil.which("tmux"))
