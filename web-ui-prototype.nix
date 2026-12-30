# Throwaway prototype for #41: build omnigent's web UI (web/) from the v0.27.0 tag.
# nix build --impure --expr 'let f = builtins.getFlake (toString ./.); in (import f.inputs.nixpkgs { system = "x86_64-linux"; }).callPackage ./web-ui-prototype.nix { }'
{
  stdenvNoCC,
  fetchFromGitHub,
  fetchPnpmDeps,
  pnpmConfigHook,
  pnpm_11,
  nodejs_22,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "omnigent-web-ui";
  version = "0.27.0";
  src = fetchFromGitHub {
    owner = "omnigent-ai";
    repo = "omnigent";
    tag = "v${finalAttrs.version}";
    hash = "sha256-obF7coSA137GovA86ai7rMkEGYDzccyBUW5+rK/KKk8=";
  };
  pnpmWorkspaces = [ "web" ];
  pnpmDeps = fetchPnpmDeps {
    inherit (finalAttrs) pname version src pnpmWorkspaces;
    pnpm = pnpm_11;
    fetcherVersion = 5;
    hash = "sha256-Mcw3EQvc/xmj2OXMhjAfxbG2IvyARQkp6lJj6NG/3pk=";
  };
  nativeBuildInputs = [
    nodejs_22
    pnpm_11
    pnpmConfigHook
  ];
  buildPhase = ''
    runHook preBuild
    pnpm --filter web run build
    runHook postBuild
  '';
  # Vite's outDir is ../omnigent/server/static/web-ui (web/vite.config.ts).
  installPhase = ''
    runHook preInstall
    cp -r omnigent/server/static/web-ui $out
    runHook postInstall
  '';
})
