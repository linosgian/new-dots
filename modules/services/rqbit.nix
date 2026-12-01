{
  config,
  lib,
  pkgs,
  unstablePkgs,
  ...
}:
let
  cfg = config.services.deployedSvcs;

  # Remove a finished torrent once it's been seeding 14 days OR hit a 1:1
  # ratio, whichever comes first. rqbit exposes neither natively (no
  # seed-ratio limit, no completion timestamp anywhere in its API), so this
  # tracks "first seen finished" itself in a state file and enforces both
  # thresholds externally. Sonarr and Radarr share this one instance — each
  # app tracks which torrents are its own via info_hash against its own grab
  # history, not via anything on the client side, so a shared instance (and
  # a single uniform seed policy) doesn't need any per-app distinction here.
  seedLimiter = pkgs.writeShellApplication {
    name = "rqbit-seed-limiter";
    runtimeInputs = [
      pkgs.curl
      pkgs.jq
      pkgs.gawk
    ];
    text = ''
      state_file="$STATE_DIRECTORY/seen.json"
      [ -f "$state_file" ] || echo '{}' > "$state_file"
      now=$(date +%s)

      seed_time_limit_s=$((14 * 24 * 3600))
      seed_ratio_limit="1.0"
      port=${toString cfg.defs.rqbit.port}

      torrents=$(curl -sf "http://127.0.0.1:$port/torrents?with_stats=true") || {
        echo "rqbit not reachable on port $port, skipping this run"
        exit 0
      }

      echo "$torrents" | jq -c '.torrents[]' | while read -r t; do
        hash=$(echo "$t" | jq -r '.info_hash')
        finished=$(echo "$t" | jq -r '.stats.finished')
        uploaded=$(echo "$t" | jq -r '.stats.uploaded_bytes')
        total=$(echo "$t" | jq -r '.stats.total_bytes')

        [ "$finished" = "true" ] || continue

        first_seen=$(jq -r --arg k "$hash" '.[$k] // empty' "$state_file")
        if [ -z "$first_seen" ]; then
          first_seen=$now
          jq --arg k "$hash" --argjson v "$now" '.[$k] = $v' "$state_file" > "$state_file.tmp"
          mv "$state_file.tmp" "$state_file"
        fi

        elapsed=$((now - first_seen))
        ratio_hit=$(awk -v u="$uploaded" -v t="$total" -v r="$seed_ratio_limit" \
          'BEGIN { print (t > 0 && u / t >= r) ? "yes" : "no" }')

        if [ "$elapsed" -ge "$seed_time_limit_s" ] || [ "$ratio_hit" = "yes" ]; then
          echo "removing torrent $hash (elapsed=''${elapsed}s ratio_hit=$ratio_hit)"
          curl -sf -X POST "http://127.0.0.1:$port/torrents/$hash/delete" >/dev/null || true
          jq --arg k "$hash" 'del(.[$k])' "$state_file" > "$state_file.tmp"
          mv "$state_file.tmp" "$state_file"
        fi
      done
    '';
  };
in
{
  services.rqbit = {
    enable = true;
    group = "media";
    downloadDir = "/zfs/rqbit/downloads";
    httpPort = cfg.defs.rqbit.port;
    # nixpkgs stable still ships 8.1.1, which has no `peers6` field on its
    # tracker-response struct at all and so silently drops every IPv6 peer a
    # tracker returns. 9.0.1 (from unstable) parses `peers6` — the only peer
    # list TorrentLeech hands back for these torrents — but still marks the
    # IPv4 `peers` key required, so a `peers6`-only response fails to
    # deserialize ("missing field `peers`"). The patch marks `peers`
    # `#[serde(default)]` so such responses parse and the IPv6 peers flow
    # through. See modules/services/rqbit-peers-default.patch.
    package = unstablePkgs.rqbit.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ./rqbit-peers-default.patch ];
    });
  };

  # Sonarr v4 (the version actually packaged in nixpkgs) has no native rqbit
  # download-client type — that only exists in Sonarr v5+, still prerelease
  # upstream. So Sonarr talks to rqbit via the generic "Torrent Blackhole"
  # client instead: it drops a .torrent/.magnet file here, rqbit's
  # watch-folder picks it up (it understands both extensions, see
  # crates/librqbit/src/watch.rs). Radarr is already on v6 with native rqbit
  # support, so it talks to the API directly.
  systemd.services.rqbit.environment.RQBIT_WATCH_FOLDER = "/zfs/rqbit/watch";

  systemd.tmpfiles.rules = [
    "d /zfs/rqbit 0750 rqbit media -"
    "d /zfs/rqbit/downloads 0770 rqbit media -"
    "d /zfs/rqbit/watch 0770 rqbit media -"
  ];

  systemd.services.rqbit-seed-limiter = {
    description = "Remove finished rqbit torrents past the seed time/ratio limit";
    after = [ "rqbit.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe seedLimiter;
      DynamicUser = true;
      StateDirectory = "rqbit-seed-limiter";
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
    };
  };

  systemd.timers.rqbit-seed-limiter = {
    description = "Periodic rqbit seed time/ratio enforcement";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "5m";
      OnUnitActiveSec = "15m";
    };
  };
}
