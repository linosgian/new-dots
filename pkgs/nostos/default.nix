{
  config,
  pkgs,
  lib,
  ...
}:
let
  # Only the classifier subprocess needs Python - no equivalent Go tooling
  # exists in nixpkgs for VAD (py-silero-vad) or audio fingerprinting
  # (pyacoustid/chromaprint).
  pythonEnv = pkgs.python3.withPackages (ps: [
    ps.pysilero-vad
    ps.pyacoustid
  ]);
in
pkgs.buildGoModule {
  pname = "nostos";
  version = "0.0.1";

  # Point to your app's source directory
  src = ./src;

  # You'll need to generate this - see instructions below
  vendorHash = null;
  # Or use vendorHash = null; if you're not using vendored dependencies

  # Optional: specify the main package path if not at root
  # subPackages = [ "cmd/myapp" ];

  nativeBuildInputs = [ pkgs.makeWrapper ];

  postInstall = ''
    install -Dm755 ${./src/classify.py} $out/libexec/nostos/classify.py
    wrapProgram $out/bin/nostos \
      --set NOSTOS_CLASSIFY_SCRIPT $out/libexec/nostos/classify.py \
      --prefix PATH : ${
        lib.makeBinPath [
          pkgs.ffmpeg
          # fpcalc, shelled out to by classify.py's acoustid.fingerprint_file(force_fpcalc=True)
          pkgs.chromaprint
          pythonEnv
        ]
      } \
      --prefix LD_LIBRARY_PATH : ${pkgs.chromaprint}/lib
  '';

  meta = with lib; {
    description = "";
    homepage = "https://github.com/linosgian/nostos";
    license = licenses.mit;
    maintainers = [ ];
  };
}
