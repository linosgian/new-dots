{
  home-manager,
  config,
  pkgs,
  ...
}:
{
  home-manager.useGlobalPkgs = true;
  home-manager.useUserPackages = true;
  home-manager.users.lgian =
    { lib, ... }:
    {
      home.stateVersion = "25.05";

      bwrap.enable = true;

      imports = [
        ./kitty
        ./sway
        ./swaync
        ./rofi
        ./kanshi
        ./git
        ./bwrap
        (import ./waybar {
          inherit config pkgs home-manager;
          bigger-bar-screens = [
            "Dell Inc. DELL S2721DGF CTPGZ83"
            "BNQ BenQ EL2870U W4M06094SL0"
            "HP Inc. HP Z27k G3 CN420409X8"
          ];
          smaller-bar-screens = [
            "eDP-1"
            "Lenovo Group Limited LEN T2324pA V1H70807"
            "Hewlett Packard HP 2311gt 3CQ208NPY6"
          ];
        })
      ];

      home.packages = with pkgs; [
        (import ../pkgs/sway-scripts { inherit pkgs; })
        fzf
        ripgrep
        evince
        eog
        tmux
      ];

      xdg.mimeApps = {
        enable = true;
        defaultApplications = {
          "image/avif" = "org.gnome.eog.desktop";
          "image/bmp" = "org.gnome.eog.desktop";
          "image/gif" = "org.gnome.eog.desktop";
          "image/heic" = "org.gnome.eog.desktop";
          "image/jpeg" = "org.gnome.eog.desktop";
          "image/jpg" = "org.gnome.eog.desktop";
          "image/jxl" = "org.gnome.eog.desktop";
          "image/pjpeg" = "org.gnome.eog.desktop";
          "image/png" = "org.gnome.eog.desktop";
          "image/tiff" = "org.gnome.eog.desktop";
          "image/webp" = "org.gnome.eog.desktop";
          "image/x-bmp" = "org.gnome.eog.desktop";
          "image/x-gray" = "org.gnome.eog.desktop";
          "image/x-icb" = "org.gnome.eog.desktop";
          "image/x-ico" = "org.gnome.eog.desktop";
          "image/x-png" = "org.gnome.eog.desktop";
          "image/x-portable-anymap" = "org.gnome.eog.desktop";
          "image/x-portable-bitmap" = "org.gnome.eog.desktop";
          "image/x-portable-graymap" = "org.gnome.eog.desktop";
          "image/x-portable-pixmap" = "org.gnome.eog.desktop";
          "image/x-xbitmap" = "org.gnome.eog.desktop";
          "image/x-xpixmap" = "org.gnome.eog.desktop";
          "image/x-pcx" = "org.gnome.eog.desktop";
          "image/svg+xml" = "org.gnome.eog.desktop";
          "image/svg+xml-compressed" = "org.gnome.eog.desktop";
          "image/vnd.wap.wbmp" = "org.gnome.eog.desktop";
          "image/x-icns" = "org.gnome.eog.desktop";
          "x-scheme-handler/slack" = "slack.desktop";
          "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
        };
      };

      services.easyeffects = {
        enable = true;
        extraPresets."soundbar-bass-cut".output = {
          blocklist = [ ];
          plugins_order = [ "equalizer#0" ];
          "equalizer#0" = {
            bypass = false;
            "input-gain" = 0.0;
            "output-gain" = 0.0;
            mode = "IIR";
            "split-channels" = false;
            balance = 0.0;
            "pitch-left" = 0.0;
            "pitch-right" = 0.0;
            "num-bands" = 2;
            left = {
              band0 = {
                type = "Hi-pass";
                mode = "RLC (BT)";
                slope = "x2";
                solo = false;
                mute = false;
                gain = 0.0;
                frequency = 50.0;
                q = 0.707;
                width = 0.0;
              };
              band1 = {
                type = "Lo-shelf";
                mode = "RLC (BT)";
                slope = "x1";
                solo = false;
                mute = false;
                gain = -6.0;
                frequency = 150.0;
                q = 0.707;
                width = 0.0;
              };
            };
            right = {
              band0 = {
                type = "Hi-pass";
                mode = "RLC (BT)";
                slope = "x2";
                solo = false;
                mute = false;
                gain = 0.0;
                frequency = 50.0;
                q = 0.707;
                width = 0.0;
              };
              band1 = {
                type = "Lo-shelf";
                mode = "RLC (BT)";
                slope = "x1";
                solo = false;
                mute = false;
                gain = -6.0;
                frequency = 150.0;
                q = 0.707;
                width = 0.0;
              };
            };
          };
        };
      };
      services.ssh-agent = {
        enable = true;
      };

      programs.ssh = {
        enable = true;
        enableDefaultConfig = false;
        settings = {
          "*" = {
            hashKnownHosts = true;
            sendEnv = "LANG LC_*";
          };
          "blog" = {
            hostname = "snf-24475.ok-kno.grnetcloud.net";
          };
          "router" = {
            hostname = "router.lgian.com";
            user = "root";
          };
          "mutual" = {
            hostname = "192.168.5.2";
          };
          "cine" = {
            hostname = "192.168.5.3";
          };
          "mikro" = {
            hostname = "192.168.5.6";
          };
          "okeanos" = {
            hostname = "snf-76883.ok-kno.grnetcloud.net";
          };
          "lte" = {
            hostname = "192.168.4.1";
            user = "root";
          };
          "ap" = {
            hostname = "ap.lgian.com";
            user = "root";
          };
          "strovilos" = {
            hostname = "strovilos.gr";
            port = 3000;
            user = "ragan";
          };
          "ntoulapa" = {
            hostname = "ntoulapa.lgian.com";
          };
        };
      };
    };
}
