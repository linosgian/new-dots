{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";
    # -small instead of nixos-26.05: lighter Hydra jobset, promotes security
    # fixes (e.g. nginx HTTP/2 RCE, NixOS/nixpkgs#589970) faster than the
    # full channel. Server hosts only: it doesn't build heavy packages like
    # chromium, which workstations need.
    nixpkgs-small.url = "github:nixos/nixpkgs/nixos-26.05-small";
    unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    nixpkgs-master.url = "github:nixos/nixpkgs/master";
    hardware.url = "github:nixos/nixos-hardware/master";

    openwrt-imagebuilder.url = "github:astro/nix-openwrt-imagebuilder";
    home-manager.url = "github:nix-community/home-manager/release-26.05";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    sops-nix.url = "github:Mic92/sops-nix";
    strovilos.url = "github:linosgian/strovilos";
    strovilos.flake = false;
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs-small";
    nixvirt = {
      url = "https://flakehub.com/f/AshleyYakeley/NixVirt/*.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs-small";
    };
    microvm = {
      url = "github:microvm-nix/microvm.nix";
      inputs.nixpkgs.follows = "nixpkgs-small";
    };

  };
  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-small,
      hardware,
      home-manager,
      openwrt-imagebuilder,
      disko,
      nixvirt,
      microvm,
      unstable,
      nixpkgs-master,
      sops-nix,
      strovilos,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      unstablePkgs = import unstable {
        system = "x86_64-linux"; # Adjust your system architecture
        config.allowUnfree = true; # Allow unfree packages in unstable channel
      };
      masterPkgs = import nixpkgs-master {
        system = "x86_64-linux";
        config.allowUnfree = true;
      };
    in
    rec {
      formatter.x86_64-linux = nixpkgs.legacyPackages.${system}.nixfmt-tree;
      nixosConfigurations = {
        okeanos = nixpkgs-small.lib.nixosSystem {
          inherit system;
          specialArgs = { inherit self unstablePkgs; };
          modules = [
            ./hosts/okeanos
            sops-nix.nixosModules.sops
          ];
        };
        dell = nixpkgs.lib.nixosSystem {
          specialArgs = { inherit self unstablePkgs; };
          inherit system;
          modules = [
            ./hosts/dell
            home-manager.nixosModules.home-manager
            hardware.nixosModules.common-cpu-intel
            hardware.nixosModules.common-pc-laptop
          ];
        };
        desktop = nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            ./hosts/desktop
            home-manager.nixosModules.home-manager
          ];
          specialArgs = { inherit self masterPkgs; };
        };
        cine = nixpkgs-small.lib.nixosSystem {
          specialArgs = { inherit self unstablePkgs; };
          inherit system;
          modules = [
            ./hosts/cine
          ];
        };
        sfiri = nixpkgs-small.lib.nixosSystem {
          system = "aarch64-linux";

          specialArgs = { inherit self unstablePkgs; };

          modules = [
            hardware.nixosModules.raspberry-pi-4
            ./hosts/sfiri
            sops-nix.nixosModules.sops

            {
              nixpkgs.hostPlatform = "aarch64-linux";
            }
          ];
        };
        ntoulapa = nixpkgs-small.lib.nixosSystem {
          inherit system;
          specialArgs = {
            inherit
              self
              unstable
              unstablePkgs
              nixvirt
              microvm
              ;
          };
          modules = [
            disko.nixosModules.disko
            ./hosts/ntoulapa
            sops-nix.nixosModules.sops
            nixvirt.nixosModules.default
          ];
        };
        mikro = nixpkgs-small.lib.nixosSystem {
          inherit system;
          specialArgs = { inherit self unstablePkgs; };
          modules = [
            ./hosts/mikro
            sops-nix.nixosModules.sops
            microvm.nixosModules.microvm
          ];
        };
      };

      images.sfiri = nixosConfigurations.sfiri.config.system.build.sdImage;

      packages.x86_64-linux = {
        newrouter =
          let
            pkgs = unstable.legacyPackages.x86_64-linux;

            lib = unstable.lib;
            mkPackageEntry = filename: {
              filename = filename;
              file = builtins.path {
                path = ./pkgs/prebuilt-openwrt/${filename};
                name = filename;
              };
              depends = [ ];
              provides = [ ];
              type = "real";
            };

            localPackages =
              let
                apkFiles = lib.filter (lib.hasSuffix ".apk") (
                  builtins.attrNames (builtins.readDir ./pkgs/prebuilt-openwrt)
                );

                toPackageAttr = filename: {
                  name = lib.removeSuffix ".apk" filename;
                  value = mkPackageEntry filename;
                };
              in
              builtins.listToAttrs (map toPackageAttr apkFiles);

            profiles = openwrt-imagebuilder.lib.profiles {
              inherit pkgs;
              release = "25.12.5";
            };
            config = profiles.identifyProfile "asus_tuf-ax4200" // {
              extraPackages = localPackages;
              packages = [
                "odhcpd"
                "tcpdump"
                "dnsmasq"
                "bind-host"
                "bind-dig"
                "coreutils"
                "curl"
                "https-dns-proxy"
                "ddns-scripts-digitalocean"
                "file"
                "luci-app-package-manager"
                "openssh-server"
                "openssh-sftp-server"
                "openssh-client"
                "ethtool-full"
                "htop"
                "ip-full"
                "iperf3"
                "jq"
                "python3"
                "irqbalance"
                "adblock"
                "luci-ssl"
                "acme-acmesh"
                "acme-acmesh-dnsapi"
                "zsh"
                "vim-fuller"
                "netcat"
                "lm-sensors"
                "lua-cjson"
                "prometheus-node-exporter-lua"
                "prometheus-node-exporter-lua-openwrt"
                "prometheus-node-exporter-lua-wifi"
                "prometheus-node-exporter-lua-wifi_stations"
                "prometheus-node-exporter-lua-thermal"
                "prometheus-node-exporter-lua-hwmon"
                "qosify"
                "ss"
                "tc-full"
                "smokeping_prober"
                "prometheus-node-exporter-lua-sqm"
              ];
              files = pkgs.runCommand "image-files" { } ''
                mkdir -p $out/etc/uci-defaults
                  cat > $out/etc/uci-defaults/99-custom <<EOF
                  sed -i '/\s*devices = {{ fw4\.set(flowtable_devices, true) }};/s/{{.*}}/{ "eth1", "lan1", "lan2", "lan3", "lan4", "phy0-ap0", "phy0-ap1", "phy1-ap0", "phy1-ap1" }/' /usr/share/firewall4/templates/ruleset.uc
                  EOF
              '';
            };
          in
          openwrt-imagebuilder.lib.build config;
        tilda =
          let
            pkgs = unstable.legacyPackages.x86_64-linux;

            profiles = openwrt-imagebuilder.lib.profiles {
              inherit pkgs;
              release = "25.12.2";
            };

            config = profiles.identifyProfile "xiaomi_redmi-router-ax6s" // {
              packages = [
                "-odhcpd-ipv6only"
                "odhcpd"
                "tcpdump"
                "dnsmasq"
                "bind-host"
                "bind-dig"
                "coreutils"
                "curl"
                "openssh-server"
                "openssh-sftp-server"
                "openssh-client"
                "ethtool-full"
                "htop"
                "ip-full"
                "iperf3"
                "jq"
                "python3"
                "irqbalance"
                "adblock"
                "luci-ssl"
                "zsh"
                "vim-fuller"
                "netcat"
                "lm-sensors"
                "lua-cjson"
                "prometheus-node-exporter-lua"
                "prometheus-node-exporter-lua-openwrt"
                "prometheus-node-exporter-lua-wifi"
                "prometheus-node-exporter-lua-wifi_stations"
                "qosify"
                "ss"
              ];
            };
          in
          openwrt-imagebuilder.lib.build config;
        ap =
          let
            pkgs = unstable.legacyPackages.x86_64-linux;

            profiles = openwrt-imagebuilder.lib.profiles {
              inherit pkgs;
              release = "25.12.5";
            };
            config = profiles.identifyProfile "xiaomi_mi-router-4a-100m" // {
              packages = [
                "tcpdump"
                "dnsmasq"
                "openssh-server"
                "openssh-sftp-server"
                "htop"
                "luci-ssl"
                "mosquitto-ssl"
                "acme-acmesh"
                "acme-acmesh-dnsapi"
                "zsh"
                "vim"
                "ss"
                "curl"
              ];
            };
          in
          openwrt-imagebuilder.lib.build config;
        lte =
          let
            pkgs = unstable.legacyPackages.x86_64-linux;

            profiles = openwrt-imagebuilder.lib.profiles {
              inherit pkgs;
              release = "25.12.5";
            };
            config = profiles.identifyProfile "tplink_mr600-v2-eu" // {
              packages = [
                "tcpdump"
                "dnsmasq"
                "curl"
                "openssh-server"
                "ss"
                "openssh-sftp-server"
                "htop"
                "iperf3"
                "luci-ssl"
                "tc-full"
                "qmi-utils"
                "zsh"
                "vim"
              ];
            };
          in
          openwrt-imagebuilder.lib.build config;
      };
    };
}
