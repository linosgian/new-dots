{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.deployedSvcs;
in
{
  services.transmission = {
    package = pkgs.transmission_4;
    enable = true;
    group = "media";
    webHome = pkgs.flood-for-transmission;
    settings = {
      dht-enabled = false;
      download-dir = "/zfs/transmission/downloads/";
      incomplete-dir = "/zfs/transmission/downloads/incomplete";
      rpc-bind-address = "127.0.0.1";
      rpc-port = cfg.defs.transmission.port;
      rpc-authentication-required = false;
      rpc-host-whitelist-enabled = false;
      rpc-whitelist-enabled = false;
    };
  };

  # Observed peak RSS is ~400M; MemoryMax gives it room to spike well past
  # that while still containing a runaway to this cgroup (a contained kill,
  # same approach as cura.nix) instead of risking a host-wide OOM. Restart
  # +OOMScoreAdjust mean a kill (contained or not) is a few-second blip
  # instead of sonarr/radarr stuck polling a dead daemon indefinitely.
  systemd.services.transmission.serviceConfig = {
    Restart = "on-failure";
    RestartSec = "5s";
    OOMScoreAdjust = -500;
    MemoryHigh = "1536M";
    MemoryMax = "3G";
  };
}
