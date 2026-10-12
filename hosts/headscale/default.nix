{
  config,
  pkgs,
  unstablePkgs,
  ...
}:
{
  imports = [
    ../../blueprints/server.nix
    ./hardware-configuration.nix
    ../../modules/strovilos
  ];
  networking.hostName = "headscale";

  sops = {
    defaultSopsFile = ../../secrets/headscale/secrets.yaml;
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];
  };

  networking.firewall.allowedTCPPorts = [
    22
    80
  ];
  networking.firewall.allowedUDPPorts = [ 41641 ];

  system.stateVersion = "25.05";
}
