{ lib
, stdenv
, fetchFromGitHub
, rustPlatform
, cargo
, rustc
, cmake
, kdePackages
, pkg-config
, git
, fcitx5
, libxkbcommon
, openssl
, oniguruma
, aws-lc
}:
# ニューラルかな漢字変換のfcitx5アドオン。nixpkgsには無いのでソースからビルドする。
# Rust製の libkarukan_fcitx5.so を CMake の custom target が cargo で作り、
# それを C++ の karukan.so がリンクする構成。cargoはcargoSetupHookでオフライン化する。
stdenv.mkDerivation (finalAttrs: {
  pname = "fcitx5-karukan";
  version = "0.1.0-unstable-2026-12-06";

  src = fetchFromGitHub {
    owner = "togatoga";
    repo = "karukan";
    rev = "9e98d966d2481d2aefe9910416ce78778462fca6";
    hash = "sha256-fZHr2hObJ2me73jcXFvBYaJLE4Kbu7wmahFBJMvs2Fg=";
  };

  patches = [
    # 単体の「の」がライブ変換で「ノ」になるのを防ぐ。モデルは読みをカタカナで受け取り、
    # 1文字だとそのまま返すことがある。ライブ変換は学習を見ないので選び直しても直らない
    ./lone-kana.patch
  ];

  cargoDeps = rustPlatform.importCargoLock {
    lockFile = "${finalAttrs.src}/Cargo.lock";
  };

  # CMakeLists.txt はアドオンのディレクトリにあり、cargo はリポジトリ直下で走る
  cmakeDir = "../karukan-im/fcitx5/fcitx5-addon";

  nativeBuildInputs = [
    rustPlatform.cargoSetupHook
    rustPlatform.bindgenHook # llama-cpp-sys-2 の bindgen 用 LIBCLANG_PATH
    cargo
    rustc
    cmake # CMake本体と、llama-cpp-sys-2 が llama.cpp をビルドするのに使う
    kdePackages.extra-cmake-modules
    pkg-config
    git
  ];

  buildInputs = [
    fcitx5
    libxkbcommon
    openssl
    oniguruma # tokenizers -> onig_sys
    aws-lc # rustls -> aws-lc-sys (nixpkgs sets AWS_LC_SYS_USE_SYSTEM)
  ];

  cmakeFlags = [
    # -C target-cpu=native を付けない。Nixのビルドはマシン固有にしない
    (lib.cmakeBool "KARUKAN_NATIVE" false)
    # fcitx5 自身のprefixではなく $out にインストールさせる
    (lib.cmakeFeature "FCITX_INSTALL_ADDONDIR" "${placeholder "out"}/lib/fcitx5")
    (lib.cmakeFeature "FCITX_INSTALL_PKGDATADIR" "${placeholder "out"}/share/fcitx5")
  ];

  env = {
    # 「ばーじょん」変換で出る文字列。ソースはtarballなのでgitからは取れない
    KARUKAN_VERSION = finalAttrs.version;
    # llama.cpp もビルドマシンのCPU命令を使わない
    GGML_NATIVE = "OFF";
    RUSTONIG_SYSTEM_LIBONIG = true;
  };

  meta = {
    description = "Japanese input method for fcitx5 with neural kana-kanji conversion";
    homepage = "https://github.com/togatoga/karukan";
    license = with lib.licenses; [ mit asl20 ];
    platforms = lib.platforms.linux;
  };
})
