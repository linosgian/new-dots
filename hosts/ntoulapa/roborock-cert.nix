{ config, pkgs, ... }:
let
  fqdn = "api-rb.lgian.com";
in
{
  # ACME/DNS-01 for the vacuum-facing cert runs here, not inside the
  # roborock-local-server VM ("mikro") - keeps the DigitalOcean/Actalis
  # credentials off the more exposed, isolated guest entirely, and avoids
  # needing a second persistent volume there just to survive cert renewal
  # across VM restarts (ntoulapa's own root filesystem is already
  # persistent). The renewed cert is pushed into the VM over a locked-down
  # forced-command SSH connection (hosts/mikro/default.nix's root
  # authorized_keys entry) - ntoulapa initiating into the VM is the
  # established, allowed direction; the VM never reaches back out. A
  # virtiofs share was tried first and abandoned (see that host's own
  # comment) - its permission model made the cert unreadable by the
  # unprivileged service user, and the fix for that broke the mount outright.
  #
  # S6 Pure's embedded TLS client rejected both a custom mitm CA and a
  # genuine RSA2048 Let's Encrypt cert (chaining to ISRG Root X1) with the
  # identical failure signature (TLS alert right after receiving the
  # certificate chain, confirmed via packet capture) - so this isn't about
  # RSA vs ECDSA, it's that this firmware's CA bundle is old enough to miss
  # even ISRG Root X1 (~2015). Actalis is the CA a prior community report
  # confirmed actually works on this hardware - its chain goes through an
  # older, more broadly-embedded root than Let's Encrypt's.
  security.acme.certs."${fqdn}" = {
    domain = fqdn;
    keyType = "rsa2048";
    dnsProvider = "digitalocean";
    dnsPropagationCheck = true;
    # lego's default propagation-check nameservers include ::1:53, which
    # nothing listens on here ("connection refused") - point it at a public
    # resolver instead of the local loopback.
    dnsResolver = "1.1.1.1:53";
    server = "https://acme-api.actalis.com/acme/directory";
    # kid/hmac come in via LEGO_EAB_KID/LEGO_EAB_HMAC env vars (see
    # roborock-acme-opts below), not as literal flag values, so they never
    # land in the Nix store or this repo in plaintext.
    extraLegoFlags = [
      "--eab"
      # DigitalOcean's own authoritative nameservers have been flaky about
      # consistently answering the challenge TXT record within lego's check
      # window (confirmed via direct dig: record visible then gone within
      # ~30s, nothing on our end deleting it). The recursive check via
      # dnsResolver above succeeds every time, so skip the stricter
      # all-authoritative-NS consensus requirement instead of the record
      # itself.
      "--dns.propagation-disable-ans"
    ];
    environmentFile = config.sops.templates."roborock-acme-opts".path;
    reloadServices = [ "roborock-cert-sync.service" ];
  };

  sops.templates."roborock-acme-opts".content = ''
    DO_AUTH_TOKEN=${config.sops.placeholder.digitalocean_api_token}
    LEGO_EAB_KID=${config.sops.placeholder.actalis_eab_kid}
    LEGO_EAB_HMAC=${config.sops.placeholder.actalis_eab_hmac}
  '';

  sops.secrets.roborock_cert_sync_ssh_key = {
    owner = "root";
    mode = "0400";
  };

  systemd.tmpfiles.rules = [
    "d /var/lib/roborock-cert-sync 0700 root root -"
  ];

  # tar's the renewed cert over SSH into the VM's data volume - the forced
  # command on the other end (hosts/mikro/default.nix) ignores anything
  # sent here beyond the tar stream itself, extracts it, fixes ownership,
  # and restarts just the service (not the whole VM): no outage beyond a
  # few seconds, unlike a full VM restart.
  systemd.services.roborock-cert-sync = {
    description = "Push the renewed ${fqdn} cert to the mikro VM";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "roborock-cert-sync" ''
        set -eu
        ${pkgs.gnutar}/bin/tar -cf - -C /var/lib/acme/${fqdn} fullchain.pem key.pem \
          | ${pkgs.openssh}/bin/ssh -i ${config.sops.secrets.roborock_cert_sync_ssh_key.path} \
              -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/var/lib/roborock-cert-sync/known_hosts \
              root@192.168.5.6
      '';
    };
  };

  # Best-effort safety net: if the cert renewal ever fails (DO token
  # rotated, rate limit, whatever), get a ntfy ping instead of silently
  # losing vacuum connectivity when the cert lapses. Safe to push over the
  # network from here (unlike from inside the VM) - this is ntoulapa's own
  # existing ntfy instance/credential.
  sops.templates."roborock-ntfy-opts".content = ''
    NTFY_PASSWORD=${config.sops.placeholder.ntfy_user_password}
  '';

  systemd.services."acme-${fqdn}".onFailure = [ "roborock-acme-alert.service" ];

  systemd.services.roborock-acme-alert = {
    description = "Notify via ntfy when the cert renewal for ${fqdn} fails";
    serviceConfig = {
      Type = "oneshot";
      EnvironmentFile = config.sops.templates."roborock-ntfy-opts".path;
      ExecStart = "${pkgs.writeShellScript "roborock-acme-alert" ''
        ${pkgs.curl}/bin/curl -fsS -u "notifs:$NTFY_PASSWORD" \
          -d "Cert renewal failed for ${fqdn} - vacuum connectivity will break once the current cert expires. Check: systemctl status acme-${fqdn}.service" \
          "http://127.0.0.1:${toString config.services.deployedSvcs.defs."ntfy-sh".port}/roborock-alerts"
      ''}";
    };
  };
}
