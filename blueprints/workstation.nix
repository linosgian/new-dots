{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ../modules/vim
    ./common.nix
    ../modules/boot.nix
    ../modules/home.nix
    ../modules/wayland.nix
  ];
  environment.systemPackages = with pkgs; [
    gcc
    opencode
    lazygit
    go-task
    geeqie
    gnome-keyring
    linuxPackages.cpupower
    cmake
    wl-clipboard
    wlr-randr
    gphoto2
    bluez-tools
    bluez
    blueman
    pulseaudio
    networkmanagerapplet
    pavucontrol
    gnome-calculator
    kitty
    gnome-disk-utility
    evince
    spotify
    playerctl
    docker-compose
    nix-index
    nix-direnv
    nix-diff
    nh
    nix-tree
    dive
    virt-manager
    qemu
    virt-viewer
    ansible
    entr
    whitesur-cursors
    terraform
    age
    sops
    obsidian
    eog
    ghostscript
    unzip
    zip
    vlc
  ];
  services.udisks2.enable = true;
  services.avahi = {
    enable = true;
    nssmdns4 = true;
  };
  virtualisation.docker.enable = true;
  security.rtkit.enable = true;
  programs.ssh = {
  };
  services.printing = {
    enable = true;
  };
  programs.firefox = {
    enable = true;
  };
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
    extraConfig.pipewire."99-disable-x11-bell" = {
      "context.properties" = {
        "module.x11.bell" = false;
      };
    };
    wireplumber = {
      enable = true;
      extraConfig = {
        "98-switch-to-bt" = {
          monitor.bluez.rules = [
            {
              matches = [
                {
                  # Match all bluetooth devices
                  device.name = "~bluez_card.*";
                }
              ];
              actions = {
                update-props = {
                  # Connect directly in A2DP (high quality); WirePlumber's
                  # built-in autoswitch-to-headset-profile handles switching
                  # to hfp/hsp (and back) when a mic stream is actually needed.
                  bluez5.auto-connect = [
                    "a2dp_sink"
                  ];
                  device.profile.switch-on-connect = true;
                };
              };
            }
          ];
        };
        "99-disable-suspend" = {
          "monitor.alsa.rules" = [
            {
              matches = [
                {
                  "node.name" = "~alsa_input.*";
                }
              ];
              actions = {
                update-props = {
                  "session.suspend-timeout-seconds" = 0;
                  "api.alsa.period-size" = 1024;
                  "api.alsa.headroom" = 8192;
                };
              };
            }
          ];
        };
      };
    };
  };
}
