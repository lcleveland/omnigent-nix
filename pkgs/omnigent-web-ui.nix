# omnigent's web UI built from source (web/ at the release tag), so features can ship as
# patches on web/src. Same bundle the wheel ships; flake.nix swaps it into the venv.
# shortcut: no binary cache, so every host fetches ~815 MiB of npm deps (~45 s build); add a cache if that hurts.
{
  stdenvNoCC,
  fetchFromGitHub,
  fetchPnpmDeps,
  pnpmConfigHook,
  pnpm_11,
  lib,
  nodejs_22,
}:
stdenvNoCC.mkDerivation (f: {
  pname = "omnigent-web-ui";
  version = "0.27.0";
  src = fetchFromGitHub {
    owner = "omnigent-ai";
    repo = "omnigent";
    tag = "v${f.version}";
    hash = "sha256-obF7coSA137GovA86ai7rMkEGYDzccyBUW5+rK/KKk8=";
  };
  # One patch per upstream PR (fetchpatch, or ../patches/web/<name>.patch), -p1 at the repo root;
  # drop each when its PR merges. One that stops applying fails the build.
  patches = [
    ../patches/web/18051-antigravity-grok-models.patch
    ../patches/web/7633-hermes-models.patch
    ../patches/web/7502-opencode-models.patch
    ../patches/web/kiro-launch-models.patch
    ../patches/web/config-launch-models.patch
    ../patches/web/copilot-session-models.patch
    ../patches/web/harness-settings-editor.patch
    ../patches/web/create-agent-model-picker.patch
    ../patches/web/team-role-pickers.patch
  ];
  pnpmWorkspaces = [ "web" ];
  pnpmDeps = fetchPnpmDeps {
    inherit (f)
      pname
      version
      src
      pnpmWorkspaces
      ;
    pnpm = pnpm_11;
    fetcherVersion = 5;
    hash = "sha256-Mcw3EQvc/xmj2OXMhjAfxbG2IvyARQkp6lJj6NG/3pk=";
  };
  nativeBuildInputs = [
    nodejs_22
    pnpm_11
    pnpmConfigHook
  ];
  # A version bump with a stale src hash would silently reuse the old source.
  buildPhase = ''
    runHook preBuild
    grep -qx 'version = "${f.version}"' pyproject.toml || { echo "src is not omnigent ${f.version}: update its hash"; exit 1; }
    pnpm --filter web run build
    runHook postBuild
  '';
  # vite build skips type-checking; the vitest files are ours (the 428 confirm flow, where editors render).
  doCheck = true;
  checkPhase = ''
    runHook preCheck
    NODE_OPTIONS=--max-old-space-size=8192 pnpm --filter web exec tsc -b
    pnpm --filter web exec vitest run src/pages/settings/HarnessSettingsEditor.test.tsx src/pages/settings/HarnessSettingsPlacement.test.tsx src/shell/CreateAgentModelPicker.test.tsx src/projectHome/TeamRolePickers.test.tsx
    runHook postCheck
  '';
  # Vite's outDir is ../omnigent/server/static/web-ui (web/vite.config.ts).
  installPhase = ''
    runHook preInstall
    cp -r omnigent/server/static/web-ui $out
    runHook postInstall
  '';
  meta = {
    description = "omnigent web UI, built from source";
    homepage = "https://github.com/omnigent-ai/omnigent";
    license = lib.licenses.asl20;
    platforms = [ "x86_64-linux" ];
  };
})
