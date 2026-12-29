# Blood's own release build. Update `version` here, in workspace.blood and in the README, and take
# the hashes from the release's SHA256SUMS.txt.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  llvmPackages,
}:
let
  version = "0.0.26";
  archives = {
    aarch64-darwin = {
      host = "macos-arm64";
      sha256 = "d057a989731a975d68da322a5cee546b72dff5a0553ae9a7df0bf3cdbe2bf028";
    };
    x86_64-linux = {
      host = "linux-x86_64";
      sha256 = "48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6";
    };
    aarch64-linux = {
      host = "linux-arm64";
      sha256 = "5dfb7513c951b806aa32caf6c2bfedefd07e509571634624f5f27062ad219870";
    };
  };
  archive = archives.${stdenv.hostPlatform.system};
in
stdenv.mkDerivation {
  pname = "blood";
  inherit version;
  src = fetchurl {
    url = "https://github.com/anomalyco/blood/releases/download/v${version}/blood-${version}-${archive.host}.tar.gz";
    inherit (archive) sha256;
  };
  sourceRoot = ".";
  nativeBuildInputs = [ makeWrapper ] ++ lib.optional stdenv.hostPlatform.isLinux autoPatchelfHook;
  buildInputs = lib.optional stdenv.hostPlatform.isLinux stdenv.cc.cc.lib;
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  # Blood finds its standard library beside its executable, so they stay together.
  # It also loads libLLVM at run time. On Linux it would look in /usr/lib first, and a library built
  # for the system's glibc can't load into this one.
  installPhase = ''
    mkdir -p $out/lib/blood $out/bin
    cp -R . $out/lib/blood
    makeWrapper $out/lib/blood/blood $out/bin/blood --set BLOOD_TOOLCHAIN local ${lib.optionalString stdenv.hostPlatform.isLinux "--set BLOOD_LIBLLVM ${lib.getLib llvmPackages.libllvm}/lib/libLLVM.so"}
  '';
  meta = {
    homepage = "https://blood-lang.org";
    license = lib.licenses.mit;
    platforms = builtins.attrNames archives;
    mainProgram = "blood";
  };
}
