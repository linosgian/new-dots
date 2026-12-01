{
  config,
  lib,
  pkgs,
  unstablePkgs,
  ...
}:
let
  blog = import ../../pkgs/blog { inherit lib pkgs; };
in
{
  imports = [
    ./hardware-configuration.nix
    ../../blueprints/server.nix
    ../../modules/athinorama
    ../../modules/cintaye/default.nix
  ];
  sops = {
    defaultSopsFile = ../../secrets/digitalocean/secrets.yaml;
    secrets.digitalocean_api_token = { };
  };

  environment.systemPackages = with pkgs; [
    blog
  ];

  services.journald.extraConfig = ''
    SystemMaxUse=500M
    MaxRetentionSec=1month
  '';

  networking.hostName = "okeanos";

  networking.firewall.allowedTCPPorts = [
    22
    80
    443
    5201
    5202
  ];
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
  services.nginx.enable = true;
  services.nginx.virtualHosts."blog.lgian.com" = {
    forceSSL = true;
    enableACME = false;
    useACMEHost = "blog.lgian.com";
    root = "${blog}/";
  };

  users.users.nginx.extraGroups = [ "acme" ];
  security.acme.defaults.email = "linosgian00@gmail.com";
  security.acme.acceptTerms = true;
  security.acme.certs."blog.lgian.com" = {
    extraDomainNames = [
      "lgian.com"
    ];
    dnsProvider = "digitalocean";
    dnsPropagationCheck = true;
    environmentFile = config.sops.templates."acme-do-opts".path;
  };

  security.acme.certs."cinema.lgian.com" = {
    dnsProvider = "digitalocean";
    dnsPropagationCheck = true;
    environmentFile = config.sops.templates."acme-do-opts".path;
  };

  security.acme.certs."kitchen.lgian.com" = {
    dnsProvider = "digitalocean";
    dnsPropagationCheck = true;
    environmentFile = config.sops.templates."acme-do-opts".path;
  };

  sops.templates."acme-do-opts".content = ''
    DO_AUTH_TOKEN=${config.sops.placeholder.digitalocean_api_token}
    DO_PROPAGATION_TIMEOUT=600
    DO_POLLING_INTERVAL=60
    DO_SEQUENCE_INTERVAL=60
  '';

  services.tailscale = {
    enable = true;
    package = unstablePkgs.tailscale;
    extraUpFlags = [ "--accept-dns=false" ];
    extraSetFlags = [ "--advertise-exit-node" ];
  };

  boot.kernel.sysctl."net.ipv4.conf.all.forwarding" = true;
  boot.kernel.sysctl."net.ipv6.conf.all.forwarding" = true;
  networking.firewall.allowedUDPPorts = [ 41641 ];

  system.stateVersion = "25.05";
}
