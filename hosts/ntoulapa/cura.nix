{ config, pkgs, ... }:
let
  # Just socat, nix-built rather than pulling a third-party image for it -
  # its only job is forwarding one TCP port to a Unix socket.
  relayImage = pkgs.dockerTools.buildLayeredImage {
    name = "cura-relay";
    tag = "latest";
    config.Entrypoint = [ "${pkgs.socat}/bin/socat" ];
  };
in
{
  # Same directory the microVM version used - real bind mount now instead of
  # virtiofs, so none of the security_model=none/posixAcl weirdness applies:
  # this is just a normal Linux filesystem, chown works exactly as expected.
  #
  # cura-sock holds nothing but the relay's Unix socket. Owned by nginx
  # specifically (not world-traversable) so only it can even reach the
  # directory; the socket file itself still gets mode 666 from socat
  # (owned by whatever UID the relay's socat process runs as, not nginx),
  # but that no longer matters once nginx can get into the directory.
  systemd.tmpfiles.rules = [
    "d /zfs/cura 0750 1000 1000 -"
    "d /zfs/cura-sock 0750 nginx nginx -"
  ];

  # podman's default network NATs container traffic out through the host's
  # normal default route - i.e. the main LAN. This isolated macvlan network
  # on br-vlan106 gives cura a presence on the same VLAN cine already uses
  # for exactly this reason - and cura is single-homed onto *only* this
  # network below, so there's no default-network path back to the main LAN
  # to leak through even by accident.
  systemd.services."podman-network-cura" = {
    description = "Create podman macvlan network for cura on br-vlan106";
    after = [ "br-vlan106-netdev.service" ];
    requires = [ "br-vlan106-netdev.service" ];
    before = [ "podman-cura.service" ];
    wantedBy = [ "podman-cura.service" ];
    serviceConfig.Type = "oneshot";
    serviceConfig.RemainAfterExit = true;
    path = [ pkgs.podman ];
    script = ''
      podman network exists cura-net || \
        podman network create -d macvlan -o parent=br-vlan106 \
          --subnet=192.168.5.0/24 --gateway=192.168.5.1 cura-net
    '';
  };

  virtualisation.podman.enable = true;
  virtualisation.oci-containers = {
    backend = "podman";
    containers.cura = {
      image = "lscr.io/linuxserver/cura:latest";
      autoStart = true;
      volumes = [ "/zfs/cura:/config" ];
      environment = {
        PUID = "1000";
        PGID = "1000";
        TZ = "Europe/Athens";
        DRI_NODE = "/dev/dri/renderD128";
      };
      # Device-node passthrough, not exclusive PCI ownership like VFIO would
      # need - the kernel's DRM render node supports concurrent access from
      # multiple processes, same as any desktop running several GPU-using
      # apps at once. cine's /dev/dri bind-mount for jellyfin's hardware
      # transcode is unaffected; both can use the node at the same time.
      devices = [ "/dev/dri/renderD128" ];
      extraOptions = [
        "--shm-size=1gb"

        # Single-homed on the isolated network only - no default-network
        # attachment at all, so there's no NAT path to the main LAN to
        # begin with. Reachable from the host purely via the relay below,
        # not via any network interface directly.
        "--network=cura-net"
        "--ip=192.168.5.4"
        "--mac-address=02:00:00:00:6f:01"

        # VLAN106's DNS points at 1.1.1.1, not the internal resolver, so
        # sfiri.lgian.com doesn't resolve here even though the printer's
        # actually reachable at this IP over the isolated network. This
        # lets Cura connect via the real hostname (and its valid cert)
        # instead of a raw IP with a certificate mismatch.
        "--add-host=sfiri.lgian.com:192.168.2.187"

        "--security-opt=no-new-privileges"

        # Bounds CuraEngine's known unbounded-memory-during-slicing bug to
        # this container instead of it being able to pressure the whole
        # host. A slice that hits this dies cleanly inside the container -
        # annoying, but contained, versus risking ntoulapa's other services.
        "--memory=8g"
        "--memory-swap=8g"

        "--pids-limit=512"
      ];
    };

    # Bridges cura's one HTTP port out to a Unix socket the host can reach.
    # Shares cura's network namespace outright (--network=container:cura)
    # rather than being a second participant on cura-net - no IP/MAC of its
    # own, "localhost" here is literally cura's own loopback. Zero
    # independent network identity, so nothing new to isolate.
    containers.cura-relay = {
      imageFile = relayImage;
      image = "cura-relay:latest";
      autoStart = true;
      cmd = [
        "UNIX-LISTEN:/shared/cura.sock,fork,mode=666,unlink-early"
        "TCP:127.0.0.1:3000"
      ];
      volumes = [ "/zfs/cura-sock:/shared" ];
      extraOptions = [
        "--network=container:cura"
        "--security-opt=no-new-privileges"
        "--memory=128m"
        "--pids-limit=32"
      ];
    };
  };

  # --network=container:cura means the relay needs cura's network namespace
  # to already exist before it can start.
  systemd.services."podman-cura-relay" = {
    after = [ "podman-cura.service" ];
    requires = [ "podman-cura.service" ];
  };
}
