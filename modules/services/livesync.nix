{ config, pkgs, ... }:
let
  cfg = config.services.deployedSvcs;

  # Stock vm.args leaves scheduler busy-waiting enabled, which under
  # systemd's cgroup CPU accounting shows up as constant, sizeable CPU use
  # even with an idle database (one scheduler thread per core, all spinning).
  # Also trims dirty IO schedulers from the stock 16, which is cluster-sized
  # for this single-digit-MB personal instance.
  vmArgs = pkgs.writeText "couchdb-vm.args" ''
    -name couchdb@127.0.0.1
    -kernel inet_dist_use_interface {127,0,0,1}
    -kernel error_logger silent
    -sasl sasl_error_logger false
    -kernel prevent_overlapping_partitions false
    +P 1048576
    +SDio 4
    +zdbbl 32768
    +sbwt none
    +sbwtdcpu none
    +sbwtdio none
    +Bd -noinput
    -ssl session_lifetime 300
    -os_mon start_cpu_sup false
    -os_mon start_memsup false
    -os_mon disk_space_check_interval 5
    -os_mon disk_almost_full_threshold 1.0
  '';
in
{
  services.couchdb = {
    enable = true;
    port = cfg.defs.livesync.port;
    argsFile = vmArgs;
  };
}
