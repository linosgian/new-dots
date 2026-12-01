{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  defaultExtraConfig = {
    client_max_body_size = "1024M";
  };

  cfg = config.services.deployedSvcs;
  # turn attrset into multiline string
  configToString = cfg: lib.concatStringsSep "\n" (lib.mapAttrsToList (k: v: "${k} ${v};") cfg);
  mkVhost =
    name:
    {
      port,
      host,
      extraConfig ? { },
    }:
    {
      "${host}" = {
        serverName = "${host}.lgian.com";
        forceSSL = true;
        enableACME = false;
        useACMEHost = "lgian.com";
        locations = {
          "/" = {
            proxyPass = "http://127.0.0.1:${toString port}";
            proxyWebsockets = true;
            recommendedProxySettings = true;
            extraConfig = ''
              ${configToString (defaultExtraConfig // extraConfig)}
            '';
          };
        };
      };
    };
in
{
  options.services.deployedSvcs.defs = lib.mkOption {
    type = lib.types.attrsOf lib.types.anything;
    default = {
      pass = {
        port = 8999;
        host = "pass";
      };
      mealie = {
        port = 9000;
        host = "recipes";
      };
      audiobookshelf = {
        port = 9001;
        host = "podcasts";
      };
      bazarr = {
        port = 9002;
        host = "subs";
      };
      grafana = {
        port = 9003;
        host = "grafana";
      };
      homeassistant = {
        port = 9004;
        host = "assistant";
      };
      livesync = {
        port = 9005;
        host = "livesync";
      };
      sonarr = {
        port = 9006;
        host = "series";
        # Interactive search can take well over nginx's default 60s
        # proxy_read_timeout when an indexer is slow (seen with Prowlarr's
        # Pirate Bay indexer), causing a 504 the UI reports as "Unable to
        # load results" even though Sonarr itself never errors.
        extraConfig = {
          proxy_read_timeout = "120s";
          proxy_send_timeout = "120s";
          send_timeout = "120s";
        };
      };
      radarr = {
        port = 9007;
        host = "movies";
        extraConfig = {
          proxy_read_timeout = "120s";
          proxy_send_timeout = "120s";
          send_timeout = "120s";
        };
      };
      transmission = {
        port = 9009;
        host = "torrents-old";
      };
      rqbit = {
        port = 9013;
        host = "torrents";
      };
      ntfy-sh = {
        port = 9011;
        host = "notifs";
      };
      jellyfin = {
        port = 8096;
        host = "jellyfin";
      };
      prometheus = {
        port = 9090;
        host = "prometheus";
      };
      alertmanager = {
        port = 9093;
        host = "alerts";
      };
      indexer = {
        port = 9095;
        host = "indexer";
      };
      seerr = {
        port = 9098;
        host = "imdb";
      };
      immich = {
        port = 9012;
        host = "immich";
        extraConfig = {
          client_max_body_size = "50000M";
          proxy_read_timeout = "600s";
          proxy_send_timeout = "600s";
          send_timeout = "600s";
        };
      };
    };
    description = "Custom service definitions shared across modules.";
  };
  imports = [
    ../../modules/services/vaultwarden.nix
    ../../modules/services/mealie.nix
    ../../modules/services/audiobookshelf.nix
    ../../modules/services/bazarr.nix
    ../../modules/services/grafana.nix
    ../../modules/services/homeassistant.nix
    ../../modules/services/livesync.nix
    ../../modules/services/sonarr.nix
    ../../modules/services/radarr.nix
    ../../modules/services/transmission.nix
    ../../modules/services/rqbit.nix
    ../../modules/services/ntfy-sh.nix
    ../../modules/services/jellyfin.nix
    ../../modules/services/immich.nix
    ../../modules/services/indexer.nix
  ];
  config = {
    services.nginx = {
      enable = true;
      virtualHosts = lib.mkMerge (
        (lib.mapAttrsToList mkVhost cfg.defs)
        ++ [
          {
            # Catch-all default server. Without it, a request for any
            # *.lgian.com name that has no vhost of its own falls through to
            # whichever vhost nginx happens to treat as default (it was
            # serving Alertmanager), silently exposing an unrelated service.
            # Answer unknown hostnames with 404 instead.
            "catchall" = {
              serverName = "_";
              default = true;
              useACMEHost = "lgian.com";
              addSSL = true;
              locations."/".return = "404";
            };
          }
          {
            # Backed by a Unix socket (hosts/ntoulapa/cura.nix's relay
            # container), not a TCP port, so it can't go through
            # mkVhost/deployedSvcs.
            "slicer" = {
              serverName = "slicer.lgian.com";
              forceSSL = true;
              enableACME = false;
              useACMEHost = "lgian.com";
              locations."/" = {
                proxyPass = "http://unix:/zfs/cura-sock/cura.sock:/";
                proxyWebsockets = true;
                recommendedProxySettings = true;
                extraConfig = ''
                  ${configToString defaultExtraConfig}
                '';
              };
            };
          }
          {
            # Admin/app access to roborock-local-server's :555 on the VM
            # ("mikro"), for remote use over the wg0 VPN. Completely
            # separate from api-rb.lgian.com (the vacuum's own direct-TLS
            # endpoint on the VM) - nginx fronting the vacuum's own
            # connection was already tried and broke its TLS handshake;
            # this only proxies human/app access to the same backend port,
            # never the vacuum's own traffic. Backed by a remote host's IP,
            # not a local port, so it can't go through mkVhost/deployedSvcs.
            "roborock" = {
              serverName = "roborock.lgian.com";
              forceSSL = true;
              enableACME = false;
              useACMEHost = "lgian.com";
              locations."/" = {
                proxyPass = "https://192.168.5.6:555";
                proxyWebsockets = true;
                recommendedProxySettings = true;
                extraConfig = ''
                  ${configToString defaultExtraConfig}
                '';
              };
            };
          }
        ]
      );
    };
    users.users.nginx.extraGroups = [ "acme" ];
    # Used by sonarr, bazarr, torrent client and jellyfin.
    users.groups.media = { };
  };

}
