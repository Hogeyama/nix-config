{ lib, fetchurl, stdenvNoCC }:
# karukan のシステム辞書。IMEには同梱されず、リリースに置かれたビルド済みのものを使う。
# SudachiDict由来の dict.bin だけを取り出す(tarballにはSudachiのライセンス文書も入っている)。
stdenvNoCC.mkDerivation rec {
  pname = "karukan-dict";
  version = "0.1.0";

  src = fetchurl {
    url = "https://github.com/togatoga/karukan/releases/download/v${version}/dict.tgz";
    # GitHub releaseのassetに載っているdigest
    hash = "sha256-8ZTSUmv4JmIrxbr3wH51Ja2b3i3GOJbNkpBFKDpK7M0=";
  };

  sourceRoot = ".";

  installPhase = ''
    runHook preInstall
    install -Dm644 dict.bin $out/dict.bin
    install -Dm644 -t $out/share/doc/karukan-dict docs/*
    runHook postInstall
  '';

  meta = {
    description = "System dictionary for karukan, built from SudachiDict";
    homepage = "https://github.com/togatoga/karukan";
    license = lib.licenses.asl20; # SudachiDict
  };
}
