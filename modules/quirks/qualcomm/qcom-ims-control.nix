{ stdenv, pkg-config, libqmi, glib, libqrtr-glib }:

stdenv.mkDerivation {
  pname = "qcom-ims-control";
  version = "0.1";
  src = ./qcom-ims-control.c;
  dontUnpack = true;
  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ libqmi glib libqrtr-glib ];
  buildPhase = ''
    runHook preBuild
    $CC -Wall -Wextra "$src" -o qcom-ims-control $(pkg-config --cflags --libs qmi-glib)
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -Dm755 qcom-ims-control "$out/bin/qcom-ims-control"
    runHook postInstall
  '';
}
