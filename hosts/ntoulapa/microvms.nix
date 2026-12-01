{
  self,
  microvm,
  ...
}:
{
  imports = [ microvm.nixosModules.host ];

  # Declarative deployment: builds the "mikro" nixosConfiguration (defined in
  # flake.nix/hosts/mikro) as a microvm guest hosted here. The guest's own
  # `microvm.interfaces` uses type = "bridge" (qemu-bridge-helper), which
  # attaches/detaches its tap from br-vlan106 itself at VM start/stop -
  # deliberately NOT declared here via networking.bridges.*.interfaces: that
  # persistent-membership approach tears down and recreates the whole bridge
  # device on every VM restart (since the tap gets recreated each time),
  # which also knocked cine's container off the same bridge. vms.nix's
  # `virtualisation.libvirt.enable` is a different (NixVirt) option from the
  # legacy `virtualisation.libvirtd.enable` that gates qemu-bridge-helper -
  # nothing here actually sets the latter, so the helper is available.
  microvm.vms.mikro = {
    flake = self;
  };
}
