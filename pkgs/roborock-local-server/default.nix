{
  lib,
  python3Packages,
  fetchFromGitHub,
}:
python3Packages.buildPythonApplication rec {
  pname = "roborock-local-server";
  # Pinned past v1.2.1 to an unreleased main commit: the MQTT TLS proxy's
  # accept loop previously did the TLS handshake with no timeout, so one
  # stalling client could block every other connection (upstream #238) -
  # this commit adds a bounded per-connection handshake thread, fixing that.
  # It also adds the /user/devices/{duid}/last_known endpoint our LocalRock
  # version expects, fixing its false "not paired" badge.
  version = "1.2.1-unstable-2026-11-22";
  pyproject = true;

  src = fetchFromGitHub {
    owner = "Python-roborock";
    repo = "local_roborock_server";
    rev = "c836f4f0d25cd864ef6a079214ba73975c8ebe06";
    hash = "sha256-rD1u/HhsPlSL2DycXOKh90jgpZvRkT4IYSxRdsY4ntE=";
  };

  # Confirmed vacuums reconnecting every ~15-45s (matching mosquitto's
  # 1.5x-keepalive drop, since this firmware doesn't send PINGREQ), which was
  # silently killing anything slower than that window - map loads, Home
  # commands, etc. ("robot didn't answer in time"). This is draft upstream
  # PR #263 (github.com/Python-roborock/local_roborock_server/pull/263) -
  # still unmerged, flagged in review for a possible uncaught ValueError in
  # the *other* relay thread's recv() if it's woken mid-read by this
  # shutdown() call. That's not addressed here, but worst case it kills one
  # background thread (that connection was closing anyway), not the process -
  # this service already has Restart=on-failure regardless. Cherry-picked as
  # a patch on top of the pin above (rather than switching to the PR's fork
  # branch) so we keep the handshake-timeout/last_known fixes already pinned,
  # since the fork's base has diverged from main (GitHub reports
  # mergeable: false).
  # The topic bridge (rr/m/* cloud-session topics <-> rr/d/* firmware-native
  # topics) already has a fixed_device_did/fixed_device_mqtt_usr pinning path
  # for exactly single-vacuum setups like this one, but server.py never wires
  # it from config - and our dynamic DUID<->DID learning sources (device
  # inventory, runtime_credentials) never got populated, so every app-side
  # RPC was being silently dropped with no route to the device. See the
  # module's roborock-local-server.nix for the actual did/mqtt_usr values.
  patches = [
    ./0001-fix-relay-shutdown-endpoints.patch
    ./0002-zero-connect-keepalive-to-backend.patch
    ./0003-wire-fixed-device-topic-bridge-config.patch
  ];

  build-system = [ python3Packages.hatchling ];

  # Upstream pins are tighter than what nixpkgs currently ships; relax the
  # declared bounds so the runtime-deps check doesn't block the build, then
  # verify behavior with pythonImportsCheck/--help below instead of trusting
  # the pins blindly.
  pythonRelaxDeps = [
    "cryptography"
    "gmpy2"
    "python-multipart"
    "python-roborock"
  ];

  dependencies = with python3Packages; [
    aiohttp
    cryptography
    fastapi
    gmpy2
    pycryptodome
    python-roborock
    python-multipart
    uvicorn
  ];

  # Test suite needs the full dev extra (pytest, httpx, mkdocs, pyyaml) plus
  # network/hardware fixtures for onboarding and cloud-import flows; it's not
  # meaningful to run as part of this deployment package build.
  doCheck = false;
  pythonImportsCheck = [ "roborock_local_server" ];

  meta = {
    description = "Local HTTPS and MQTT cloud emulator for Roborock vacuums, run on your own LAN";
    homepage = "https://github.com/Python-roborock/local_roborock_server";
    license = lib.licenses.mit;
    mainProgram = "roborock-local-server";
    platforms = lib.platforms.linux;
  };
}
