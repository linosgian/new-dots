{
  config,
  pkgs,
  lib,
  ...
}:

let
  nostos = pkgs.callPackage ../../pkgs/nostos { };

  # ABS has no Nix-level option for libraries - this only exists once the
  # matching library has been created by hand in the Audiobookshelf UI (must
  # be a Book-type library, not Podcast - its chapter-update API rejects
  # anything else). Fill in after creating it.
  audiobookshelfLibraryId = "CHANGEME-audiobookshelf-library-id";
in
{
  environment.systemPackages = [ nostos ];
  # The instance name will be in format: duration-outputname
  # Example: nostos@2h-morning.service
  systemd.services."nostos@" = {
    description = "Nostos Recording Service - %i";
    after = [ "network.target" ];

    serviceConfig = {
      Type = "simple";
      User = "nostos";
      Group = "nostos";

      # Use ExecStart with a wrapper script
      ExecStart =
        let
          wrapper = pkgs.writeShellScript "nostos-wrapper" ''
            # Instance name format: duration-outputname
            # Example: 2h-morning or 3h30m-evening
            INSTANCE="$1"

            # Split on the first dash
            DURATION=$(echo "$INSTANCE" | cut -d'-' -f1)
            OUTPUT_NAME=$(echo "$INSTANCE" | cut -d'-' -f2-)

            # Set environment variables
            export STREAM_URL="''${STREAM_URL:-https://rdst.win:48051/}"
            export OUTPUT_PATH="/var/lib/nostos/$OUTPUT_NAME"
            export RECORDING_DURATION="$DURATION"

            export AUDIOBOOKSHELF_URL="http://127.0.0.1:${toString config.services.deployedSvcs.defs.audiobookshelf.port}"
            export AUDIOBOOKSHELF_LIBRARY_ID="${audiobookshelfLibraryId}"
            # $() trims the trailing newline sops-nix writes to secret files,
            # which a raw EnvironmentFile load wouldn't - same reasoning as
            # hosts/ntoulapa/default.nix's grafana_mcp_token wrapper.
            export AUDIOBOOKSHELF_API_TOKEN="$(cat ${config.sops.secrets.audiobookshelf_nostos_api_token.path})"

            # Create output directory if it doesn't exist
            mkdir -p "$OUTPUT_PATH"

            # Run the nostos binary
            exec ${nostos}/bin/nostos
          '';
        in
        "${wrapper} %i";

      # Allow writing to /var/lib/nostos
      ProtectSystem = "strict";
      ReadWritePaths = [
        "/var/lib/nostos"
        "/tmp"
      ];

      # Security hardening
      ProtectHome = true;
      NoNewPrivileges = true;
    };
  };

  # Format: nostos@<duration>-<output_name>.timer
  systemd.timers."nostos@4h-earlybirds" = {
    description = "Timer for Nostos - Early birds (3h)";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "Mon-Fri *-*-* 07:00:00";
      Persistent = false;
    };
  };

  # Create the user
  users.users.nostos = {
    isSystemUser = true;
    group = "nostos";
    description = "User for nostos service";
  };

  users.groups.nostos = { };
}
