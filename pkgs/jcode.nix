# jcode: upstream's checksummed release binary; its sh launcher only sets LD_LIBRARY_PATH,
# which autoPatchelf replaces.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:
stdenv.mkDerivation (f: {
  pname = "jcode";
  version = "1.12.0";
  src = fetchurl {
    url = "https://github.com/1jehuang/jcode/releases/download/v${f.version}/jcode-linux-x86_64.tar.gz";
    hash = "sha256-7vhJsJcFz0FOuBtuvadFjKpVAMSBE82pE5PG4FP03Dw=";
  };
  sourceRoot = ".";
  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ stdenv.cc.cc.lib ];
  # shortcut: jcode has no documented self-update switch; its updater can't write the store
  installPhase = "install -Dm755 jcode-linux-x86_64.bin $out/bin/jcode";
  meta = {
    description = "jcode coding agent";
    homepage = "https://github.com/1jehuang/jcode";
    license = lib.licenses.mit;
    mainProgram = "jcode";
    platforms = [ "x86_64-linux" ];
  };
})
