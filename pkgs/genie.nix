# Databricks Genie Code CLI: static binaries that find their resources by walking up to
# genie-package.json, so the tree is kept whole.
{
  lib,
  stdenvNoCC,
  fetchurl,
}:
stdenvNoCC.mkDerivation (f: {
  pname = "genie";
  version = "0.6.0";
  src = fetchurl {
    url = "https://github.com/databricks/genie-code-cli/releases/download/v${f.version}/genie-package-x86_64-unknown-linux-musl.tar.gz";
    hash = "sha256-UA7QZXQnM18ob98D5gizFn/GX6qmGu17l6rl1a43fT0=";
  };
  sourceRoot = ".";
  dontFixup = true; # static binaries; stripping/patching would only risk them
  # shortcut: genie has no self-update switch; its updater follows a marker it cannot write in the store
  installPhase = ''
    mkdir -p $out/libexec/genie $out/bin
    cp -r . $out/libexec/genie
    ln -s $out/libexec/genie/bin/genie $out/bin/genie
  '';
  meta = {
    description = "Databricks Genie Code CLI";
    homepage = "https://github.com/databricks/genie-code-cli";
    license = lib.licenses.databricks-license;
    mainProgram = "genie";
    platforms = [ "x86_64-linux" ];
  };
})
