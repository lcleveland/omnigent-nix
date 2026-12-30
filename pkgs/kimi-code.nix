# Kimi Code CLI: the npm package has no dependencies, so run its bundled main.mjs on nodejs_24.
{
  lib,
  stdenvNoCC,
  fetchurl,
  makeWrapper,
  nodejs_24,
}:
stdenvNoCC.mkDerivation (f: {
  pname = "kimi-code";
  version = "2.11.1";
  src = fetchurl {
    url = "https://registry.npmjs.org/@moonshot-ai/kimi-code/-/kimi-code-${f.version}.tgz";
    hash = "sha256-fKK7fmlKAVZXBSFdvEc4N92Hl4DU14iZ8tYfXlkEVGU=";
  };
  nativeBuildInputs = [ makeWrapper ];
  installPhase = ''
    mkdir -p $out/lib/kimi-code && cp -r . $out/lib/kimi-code
    makeWrapper ${nodejs_24}/bin/node $out/bin/kimi \
      --add-flags $out/lib/kimi-code/dist/main.mjs --set KIMI_CODE_NO_AUTO_UPDATE 1
  '';
  meta = {
    description = "Kimi Code CLI";
    homepage = "https://github.com/MoonshotAI/kimi-code";
    license = lib.licenses.mit;
    mainProgram = "kimi";
  };
})
