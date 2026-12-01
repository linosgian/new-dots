{
  lib,
  config,
  pkgs,
  unstablePkgs,
  ...
}:
{
  imports = [
    ../../blueprints/workstation.nix
    ../../blueprints/laptop.nix
    ./hardware-configuration.nix
  ];

  hardware.sane = {
    enable = true;
    openFirewall = true;
  };
  systemd.services.bt-pcie-reset = {
    description = "Reset Intel Bluetooth PCIe device at boot";
    after = [
      "bluetooth.service"
      "systemd-udev-settle.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "bt-reset" ''
        echo 1 > /sys/bus/pci/devices/0000:00:14.7/remove
        sleep 1
        echo 1 > /sys/bus/pci/rescan
        sleep 2
      '';
    };
  };
  # Override pixma.conf in sane.configDir
  environment.etc."sane-config" = lib.mkForce {
    source = pkgs.runCommand "custom-sane-config" { } ''
      mkdir -p $out
      cp -r ${config.hardware.sane.configDir}/* $out/
      rm $out/pixma.conf
      cat > $out/pixma.conf << EOF
      # Hardcoded Canon scanner on remote network
      networking=true
      bjnp://192.168.3.127:8612
      EOF
    '';
  };
  nix = {
    settings = {
      substituters = [
        "https://cache.nixos.org/"
      ];
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      ];
      extra-sandbox-paths = [
        "/etc/skopeo/auth.json=/etc/nix/skopeo/auth.json?"
      ];
    };
  };
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];
  networking.hostName = "dell";

  systemd.services.nix-daemon.environment.TMPDIR = "/var/tmp";
  services.irqbalance.enable = true;
  services.tailscale.enable = true;
  environment.systemPackages = with pkgs; [
    tailscale
    jellyfin-desktop
    claude-code
    skopeo
    aws-vault
    awscli2
    python3
    k9s
    kubectl
    kubectx
    mcp-grafana
    (callPackage ../../pkgs/chrome-devtools-mcp { })
    slack
    simple-scan
    darktable
    unstablePkgs.cura-appimage
    git-credential-oauth
    glab
    gcx
  ];

  # Autoloads the "soundbar-bass-cut" easyeffects preset (defined in modules/home.nix)
  # whenever the dock's analog aux-out (where the soundbar is plugged in) becomes the
  # active output. Schema reverse-engineered from easyeffects' presets_autoload_manager.cpp:
  # https://github.com/wwmm/easyeffects
  home-manager.users.lgian.xdg.dataFile."easyeffects/autoload/output/alsa_output.usb-Generic_USB_Audio_200901010001-00.HiFi__Headphones__sink:Headphones.json".text =
    builtins.toJSON {
      device = "alsa_output.usb-Generic_USB_Audio_200901010001-00.HiFi__Headphones__sink";
      device-description = "USB Audio Headphones";
      device-profile = "Headphones";
      preset-name = "soundbar-bass-cut";
    };

  home-manager.users.lgian.programs.git-credential-oauth.enable = true;
  home-manager.users.lgian.programs.ssh = {
    enable = true;
    settings = {
      "gitlab-mgr.cf" = {
        hostname = "gitlab-runner-manager.util.eu-central-1a.ec2.cfl";
      };
      "gitlab.cf" = {
        hostname = "gitlab.cloud.contextflow.com";
        port = 2222;
      };
      "*.cf" = {
        identityFile = "/home/lgian/.ssh/work";
        identitiesOnly = true;
      };
      "*.cfl" = {
        identityFile = "/home/lgian/.ssh/work";
        identitiesOnly = true;
      };
      "*.contextflow.com" = {
        identityFile = "/home/lgian/.ssh/work";
        identitiesOnly = true;
      };
      "*.dcm.gg" = {
        identityFile = "/home/lgian/.ssh/work";
        identitiesOnly = true;
      };
    };
  };

  networking.nat.enable = true;
  networking.nat.internalInterfaces = [ "ve-+" ];
  networking.nat.externalInterface = "enp59s0u2u4";

  networking.wg-quick.interfaces = {
    wg0 = {
      autostart = true;
      address = [ "192.168.10.28/32" ];
      listenPort = 51822;
      privateKeyFile = "/etc/nixos/cf-privkey";

      peers = [
        {
          publicKey = "bqOVQlwuEu3mXx/k0rRoMF4csjnG54uFz8JuEf63xQA=";

          allowedIPs = [
            "192.168.160.0/22"
            "192.168.2.15/32"
            "192.168.163.231/24"
            "192.168.10.3/32"
            "192.168.128.0/24"
            "192.168.10.0/24"
            "192.168.129.206/24"
            "192.168.129.206/24"
            "192.168.131.0/24"
            "192.168.130.214/24"
            "192.168.140.200/24"
            "10.100.0.0/16"
            "10.250.0.0/16"
            "10.200.0.0/16"
            "10.1.0.0/16"
          ];
          endpoint = "cf-wg-eu-90544ccb5a9cb155.elb.eu-central-1.amazonaws.com:55442";
        }
      ];
      mtu = 1080;
    };

    wg1 = {
      autostart = false;
      address = [ "10.192.123.2/32" ];
      listenPort = 51821;
      privateKeyFile = "/etc/nixos/home-privkey";

      peers = [
        {
          publicKey = "mr231PdFN46Os/OH+lXpTbfSN61pKdbiW1hqYY9n9Hk=";

          allowedIPs = [ "10.192.123.0/24" ];
          endpoint = "hm.lgian.com:51820";
        }
      ];

      mtu = 1080;
    };
  };

  systemd.services."wg-quick-wg0" = {
    after = [
      "network-online.target"
      "nss-lookup.target"
    ];
    wants = [
      "network-online.target"
      "nss-lookup.target"
    ];
  };
  services.dnsmasq = {
    enable = true;
    settings = {
      listen-address = "127.0.0.1";
      bind-interfaces = true;
    };
    resolveLocalQueries = true;
    settings.server = [
      "/.cfl/10.100.0.2"
      "/.cf/10.100.0.2"
      "/*.cloud.contextflow.com/10.100.0.2"
      "/*.dcm.gg/10.100.0.2"
      "/937DE1F752050623115CE038A346EA0E.gr7.eu-central-1.eks.amazonaws.com/10.100.0.2"
    ];
  };

  home-manager.users.lgian.services.kanshi.settings = [
    {
      profile.name = "default";
      profile.outputs = [
        {
          criteria = "AU Optronics 0x8AB8 Unknown";
          status = "enable";
          position = "0,0";
        }
      ];
    }
    {
      profile.name = "tilda2";
      profile.outputs = [
        {
          criteria = "AU Optronics 0x8AB8 Unknown";
          status = "disable";
        }
        {
          criteria = "Hewlett Packard HP 2311gt 3CQ208NPY6";
          status = "enable";
          mode = "1920x1080@60.000000Hz";
          position = "0,0";
          scale = 1.0;
        }

      ];
    }
    {
      profile.name = "tilda";
      profile.outputs = [
        {
          criteria = "AU Optronics 0x8AB8 Unknown";
          status = "disable";
        }
        {
          criteria = "Lenovo Group Limited LEN T2324pA V1H70807";
          status = "enable";
          mode = "1920x1080@60.000000Hz";
          position = "0,0";
          scale = 1.0;
        }

      ];
    }
    {
      profile.name = "hp4k";
      profile.outputs = [
        {
          criteria = "AU Optronics 0x8AB8 Unknown";
          status = "disable";
        }
        {
          criteria = "HP Inc. HP Z27k G3 CN420409X8";
          status = "enable";
          mode = "2560x1440@59.951Hz";
          position = "0,0";
          scale = 1.0;
        }
      ];
    }
    {
      profile.exec = [
        ''${pkgs.sway}/bin/swaymsg workspace 3, move workspace to '"BNQ BenQ EL2870U W4M06094SL0"' ''
        ''${pkgs.sway}/bin/swaymsg workspace 5, move workspace to '"BNQ BenQ EL2870U W4M06094SL0"' ''
      ];
      profile.name = "docked";
      profile.outputs = [
        {
          criteria = "AU Optronics 0x8AB8 Unknown";
          status = "disable";
        }
        {
          criteria = "Dell Inc. DELL S2721DGF CTPGZ83";
          status = "enable";
          mode = "2560x1440@59.951Hz";
          position = "2560,0";
          scale = 1.0;
        }
        {
          criteria = "BNQ BenQ EL2870U W4M06094SL0";
          status = "enable";
          mode = "2560x1440@59.951Hz";
          position = "0,0";
          scale = 1.0;
        }
      ];
    }
  ];
  system.stateVersion = "25.05";
}
