# Paseo (daemon, bundled web UI and CLI) for x86_64-linux from the tarball GitHub Actions built
# (.github/workflows/build.yml): `npm ci` from the committed lock (upstream linux-x64 prebuilds, nothing compiled),
# native modules and the daemon smoke-tested, other platforms pruned. A host that uses this compiles
# nothing and downloads one file whose hash is pinned in pins.json.
#
# The tarball has no top-level directory: node_modules/, package.json and package-lock.json sit at its root.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  nodejs_22,
}:
let
  pin = (lib.importJSON ./pins.json).paseo;
  root = "$out/lib/paseo";
  server = "${root}/node_modules/@getpaseo/server";
in
stdenv.mkDerivation {
  pname = "paseo-bin";
  inherit (pin) version;

  src = fetchurl { inherit (pin) url hash; };
  sourceRoot = ".";

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
  ];
  # libstdc++ and libgcc_s for node-pty and sherpa-onnx; libc comes with stdenv.
  buildInputs = [ stdenv.cc.cc.lib ];

  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  dontPatchShebangs = true;

  installPhase = ''
    runHook preInstall
    mkdir -p ${root} $out/bin
    cp -r node_modules package.json package-lock.json ${root}/
    test -f ${server}/dist/scripts/supervisor-entrypoint.js
    test -d ${server}/dist/server/web-ui

    # The CLI. The daemon finds it through PASEO_CLI (terminal hooks, `paseo` inside agent terminals).
    makeWrapper ${lib.getExe nodejs_22} $out/bin/paseo \
      --add-flags "--disable-warning=DEP0040 ${root}/node_modules/@getpaseo/cli/bin/paseo"

    # The daemon (supervisor plus worker), as upstream's nix/package.nix starts it. PASEO_NODE_ENV is
    # Paseo's own mode; NODE_ENV is left to the agents it spawns.
    makeWrapper ${lib.getExe nodejs_22} $out/bin/paseo-server \
      --add-flags ${server}/dist/scripts/supervisor-entrypoint.js \
      --set PASEO_NODE_ENV production \
      --set-default PASEO_CLI $out/bin/paseo \
      --prefix PATH : ${lib.makeBinPath [ nodejs_22 ]}
    runHook postInstall
  '';

  passthru.nodejs = nodejs_22;

  meta = {
    description = "Paseo: a self-hosted daemon, web UI and CLI for coding agents, prebuilt by CI";
    homepage = "https://github.com/getpaseo/paseo";
    license = lib.licenses.asl20;
    sourceProvenance = [
      lib.sourceTypes.binaryNativeCode
      lib.sourceTypes.binaryBytecode
    ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "paseo";
  };
}
