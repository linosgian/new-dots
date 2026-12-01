{
  imports = [
    ../../blueprints/server.nix
    ../../modules/services/roborock-local-server.nix
  ];

  networking.hostName = "mikro";
  networking.useDHCP = false;
  networking.nameservers = [ "1.1.1.1" ];

  # Matched by Type instead of a guessed interface name - a microvm.nix tap
  # guest NIC's name isn't predictable ahead of first boot.
  systemd.network.enable = true;
  systemd.network.networks."20-lan" = {
    matchConfig.Type = "ether";
    networkConfig = {
      Address = [ "192.168.5.6/24" ];
      Gateway = "192.168.5.1";
      DNS = [ "1.1.1.1" ];
      DHCP = "no";
    };
  };

  services.mosquitto.enable = true;

  # server.nix enables sshd but leaves openFirewall = false by convention -
  # every host opens it explicitly. 9100 is node_exporter, scraped by
  # ntoulapa's Alloy over the router's lan->vms firewall rule
  # (ntoulapa-mikro-node-exporter) - ntoulapa has no direct IP on this
  # VLAN's bridge, so this traffic transits the router like everything else.
  networking.firewall.allowedTCPPorts = [
    22
    9100
  ];

  microvm = {
    vcpu = 1;
    mem = 1024;
    hypervisor = "qemu";
    interfaces = [
      {
        type = "bridge";
        id = "vm-mikro";
        bridge = "br-vlan106";
        mac = "52:54:00:10:c4:3a";
      }
    ];
    volumes = [
      {
        image = "/zfs/microvms/mikro/data.img";
        mountPoint = "/zfs/roborock-local-server";
        size = 4096;
        fsType = "ext4";
        autoCreate = false; # pre-populated by the data migration, not blank
      }
    ];
  };

  # microvm.nix's root is an ephemeral overlay by default - /etc/ssh resets
  # on every restart, which breaks sops decryption (secrets/mikro/secrets.yaml
  # is encrypted to the age identity derived from this specific host key).
  # A second volume mounted at /var was tried and broke microvm.nix's own
  # initrd activation (boots into emergency mode - /var collides with
  # whatever microvm.nix's own writable-overlay scheme expects there).
  # Reusing the already-proven /zfs/roborock-local-server volume for just
  # this one file avoids that entirely.
  #
  # sops-nix's own secret decryption ("setupSecrets") runs as part of early
  # initrd-stage activation, before this volume's normal (stage-2) mount
  # would otherwise happen - without neededForBoot, decryption fails every
  # boot with "no such file or directory" on the host key, since the volume
  # holding it isn't mounted yet at that point.
  fileSystems."/zfs/roborock-local-server".neededForBoot = true;

  # Cert hand-off: ntoulapa's own ACME/DNS-01 client (hosts/ntoulapa/
  # roborock-cert.nix) pushes the renewed fullchain.pem/key.pem here over a
  # locked-down forced-command SSH connection, then restarts the service -
  # this guest never holds DigitalOcean/Actalis credentials or talks to
  # either directly. A virtiofs share was tried first for this and
  # abandoned: its default securityModel made stat() fail with ENOTSUP for
  # any non-root caller, and enabling allow_other to fix that broke the
  # mount outright (microvm.nix's virtiofsd invocation doesn't negotiate
  # that capability) - this push avoids the whole virtiofs permission model.
  systemd.tmpfiles.rules = [
    "d /zfs/roborock-local-server/ssh-host-keys 0700 root root -"
    "d /zfs/roborock-local-server/certs 0750 roborock-local-server roborock-local-server -"
  ];

  # server.nix defaults PermitRootLogin to "no" (mkDefault) - narrowly
  # reopened for root, but only for a key carrying a forced command (below);
  # sshd itself refuses any other use of root login even if a different key
  # were added. server.nix's AllowUsers = ["lgian"] also blocks root
  # entirely regardless of PermitRootLogin - merges with this list (NixOS
  # concatenates list-type options across modules) rather than replacing it.
  services.openssh.settings.PermitRootLogin = "forced-commands-only";
  services.openssh.settings.AllowUsers = [ "root" ];

  users.users.root.openssh.authorizedKeys.keys = [
    ''command="tar -xf - -C /zfs/roborock-local-server/certs && chown roborock-local-server:roborock-local-server /zfs/roborock-local-server/certs/fullchain.pem /zfs/roborock-local-server/certs/key.pem && systemctl restart roborock-local-server.service",no-port-forwarding,no-X11-forwarding,no-agent-forwarding,no-pty ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIHEhaYVEJgcpGUaHjxVSQnHFeXrblvMQD5KJ6yNsq8K roborock-cert-sync''
  ];

  services.openssh.hostKeys = [
    {
      path = "/zfs/roborock-local-server/ssh-host-keys/ssh_host_ed25519_key";
      type = "ed25519";
    }
  ];

  sops.defaultSopsFile = ../../secrets/mikro/secrets.yaml;
  sops.secrets = {
    roborock_admin_password_hash = { };
    roborock_session_secret = { };
    roborock_protocol_pin_hash = { };
  };

  system.stateVersion = "25.05";
}
