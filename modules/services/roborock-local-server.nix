{
  config,
  lib,
  pkgs,
  ...
}:
let
  pkg = pkgs.callPackage ../../pkgs/roborock-local-server { };

  # Short on purpose: LocalRock's camera/Matter fields truncate the server
  # name (after stripping a leading "api-", which the vacuum firmware always
  # re-adds itself) to 15 chars including the trailing slash. "rb.lgian.com/"
  # is 13 - api-roborock.lgian.com's sanitized form was 19, already too long
  # even before adding a port.
  fqdn = "api-rb.lgian.com";
  dataDir = "/zfs/roborock-local-server";
  # ACME/DNS-01 for this cert runs on ntoulapa, not here (hosts/ntoulapa/
  # roborock-cert.nix) - this host only needs outbound reachability for its
  # own protocol traffic, not DigitalOcean/Actalis credentials. The cert
  # arrives via an SSH push (hosts/mikro/default.nix's forced-command root
  # key) onto this volume instead of running its own ACME client.
  certDir = "${dataDir}/certs";

  # Public-facing ports (what the vacuum/LocalRock/onboarding tools are told
  # to use). listener_mode = "local_tls" means the app terminates TLS itself
  # and binds these directly - no nginx in the path at all. Switched from
  # external_tls (nginx reverse proxy) after confirming the vacuum connects
  # and sends real rpc_response data under local_tls but never responds to
  # anything under the nginx-fronted setup, even with nginx's TLS
  # protocol/cipher range widened to match - matches the one confirmed-
  # working upstream report for this exact model (#191: "Docker Compose...
  # no reverse proxy, default ports 555/8881"). Keeping the public ports at
  # the project's documented defaults means onboarding tools and LocalRock
  # don't need a custom port typed in.
  publicHttpsPort = 555;
  publicMqttPort = 8881;
  brokerPort = 18830;
in
{
  sops.templates."roborock-local-server-config".content = ''
    [network]
    stack_fqdn = "${fqdn}"
    bind_host = "0.0.0.0"
    https_port = ${toString publicHttpsPort}
    mqtt_tls_port = ${toString publicMqttPort}
    advertised_https_port = ${toString publicHttpsPort}
    advertised_mqtt_tls_port = ${toString publicMqttPort}
    listener_mode = "local_tls"
    region = "eu"
    timezone = "${config.time.timeZone}"

    [broker]
    mode = "external"
    host = "127.0.0.1"
    port = ${toString brokerPort}
    enable_topic_bridge = true
    # This vacuum (S6 Pure a08, fw 02.13.68) only ever speaks the firmware-
    # native rr/d/* topic scheme, never the rr/m/* cloud-session scheme app
    # RPCs are published on - confirmed stable across many reconnects via
    # packet capture. Nothing populates the topic bridge's dynamic DUID<->DID
    # learning (device inventory/runtime_credentials stayed empty), so
    # without pinning this explicitly every app-side command (get_status,
    # get_map_v1, ...) was being silently dropped with no route to the
    # device - see pkgs/roborock-local-server/0003-*.patch.
    fixed_device_did = "1103810008018"
    fixed_device_mqtt_usr = "d377015e51d1bcbf"

    [storage]
    data_dir = "${dataDir}/data"

    [logging]
    max_size_mb = 10
    backup_count = 3

    [tls]
    mode = "provided"
    cert_file = "${certDir}/fullchain.pem"
    key_file = "${certDir}/key.pem"

    [admin]
    password_hash = "${config.sops.placeholder.roborock_admin_password_hash}"
    session_secret = "${config.sops.placeholder.roborock_session_secret}"
    session_ttl_seconds = 86400
    protocol_auth_enabled = true
    new_connections_enabled = true
    protocol_login_email = "linosgian00@gmail.com"
    protocol_login_pin_hash = "${config.sops.placeholder.roborock_protocol_pin_hash}"

    [turn]
    mode = "disabled"
  '';
  # Default sops-nix template owner is root:root mode 0400 - unreadable by
  # the roborock-local-server service user (ExecStart runs as that user).
  sops.templates."roborock-local-server-config".owner = "roborock-local-server";

  # Dedicated listener, isolated from the existing zigbee/homeassistant one:
  # anonymous (the app has no concept of a broker username/password - see
  # config.py's BrokerConfig) but ACL-scoped to the rr/* topic tree and bound
  # to loopback only, so nothing else on the host can ride along.
  services.mosquitto.listeners = [
    {
      port = brokerPort;
      address = "127.0.0.1";
      omitPasswordAuth = true;
      # omitPasswordAuth only skips the password_file plugin - allow_anonymous
      # still defaults to false per-listener, which was silently rejecting
      # every CONNECT before the ACL below was ever consulted.
      settings.allow_anonymous = true;
      # A bare "topic" entry in mosquitto's acl_file only applies to clients
      # with NO username at all. Both real clients here DO send a username
      # even though allow_anonymous lets them in without a password (the app
      # relay uses the hawk_id, the vacuum relay uses its mqtt_usr) - so
      # "topic" was silently dropping every PUBLISH from both of them with
      # no error anywhere, while a literal no-username test client worked
      # fine. "pattern" applies regardless of username - confirmed via
      # nixpkgs' own mosquitto.nix docs/example for exactly this case.
      acl = [ "pattern readwrite rr/#" ];
    }
  ];

  users.groups.roborock-local-server = { };
  users.users.roborock-local-server = {
    isSystemUser = true;
    group = "roborock-local-server";
  };

  systemd.tmpfiles.rules = [
    "d ${dataDir} 0750 roborock-local-server roborock-local-server -"
    "d ${dataDir}/data 0750 roborock-local-server roborock-local-server -"
  ];

  systemd.services.roborock-local-server = {
    description = "Local HTTPS/MQTT cloud emulator for Roborock vacuums";
    after = [
      "network.target"
      "sops-nix.service"
      "mosquitto.service"
    ];
    wants = [
      "mosquitto.service"
    ];
    wantedBy = [ "multi-user.target" ];

    serviceConfig = {
      Type = "simple";
      User = "roborock-local-server";
      Group = "roborock-local-server";
      # Port 555 is below 1024 - binding it as this unprivileged user needs
      # this capability explicitly, now that the app binds it directly
      # instead of nginx (which handles its own privileged-port binding).
      AmbientCapabilities = [ "CAP_NET_BIND_SERVICE" ];
      CapabilityBoundingSet = [ "CAP_NET_BIND_SERVICE" ];
      WorkingDirectory = dataDir;
      ExecStart = "${pkg}/bin/roborock-local-server serve --config ${
        config.sops.templates."roborock-local-server-config".path
      }";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  # Unscoped (not interface-pinned): this module runs on hosts with a single
  # relevant NIC and no physical-interface-name assumption to make (unlike
  # ntoulapa's "enp2s0", meaningless on a microvm guest). Actual reachability
  # is restricted at the network/firewall layer surrounding the host, not here.
  networking.firewall.allowedTCPPorts = [
    publicHttpsPort
    publicMqttPort
  ];
}
