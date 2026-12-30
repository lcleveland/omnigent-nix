# Throwaway: omnigent's own binary+version gate per install key, and agy with a dummy key.
from omnigent.onboarding.harness_install import harness_cli_binary, harness_cli_installed, harness_install_spec
for k in ["anthropic", "openai", "pi", "qwen", "goose", "cursor", "kiro", "gemini", "devin", "opencode"]:
    s = harness_install_spec(k)
    print(f"{k:10} bin={harness_cli_binary(k)!s:60} min={getattr(s,'min_version',None)!s:12} max={getattr(s,'max_version',None)!s:8} installed={harness_cli_installed(k)}")
from omnigent.onboarding.harness_readiness import configured_harness_map
print("antigravity-native with GEMINI_API_KEY=dummy:", configured_harness_map()["antigravity-native"])
