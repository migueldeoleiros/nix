{ ... }:

# Exports the built-in optical drive (/dev/sr0) to the LAN as an iSCSI pass-through
# LUN (LIO pscsi backstore). Initiators see a real MMC/DVD drive: audio-CD ripping,
# playback and installers work as with a local drive. Only one initiator should
# use it at a time, and the laptop itself cannot use the drive while one is attached.
#
# Access control: LAN /24 only (firewall) plus per-initiator IQN ACLs. No CHAP yet;
# the IQN is not a secret. Add an initiator by appending its IQN below.
let
  iqn = "iqn.2026-12.md.miguel:asus-laptop:optical";
  initiators = [
    "iqn.2026-12.md.miguel:nitro" # set in /etc/iscsi/initiatorname.iscsi on the client
    "iqn.2026-12.md.miguel:test-client"
  ];
in
{
  services.target = {
    enable = true;
    config = {
      fabric_modules = [ ];
      storage_objects = [
        {
          name = "optical";
          plugin = "pscsi";
          dev = "/dev/sr0";
          alua_tpgs = [ ];
          attributes = { };
        }
      ];
      targets = [
        {
          fabric = "iscsi";
          wwn = iqn;
          parameters.cmd_completion_affinity = "-1";
          tpgs = [
            {
              tag = 1;
              enable = true;
              attributes = {
                authentication = 0;
                generate_node_acls = 0;
              };
              luns = [
                {
                  index = 0;
                  storage_object = "/backstores/pscsi/optical";
                  alias = "optical0";
                  alua_tg_pt_gp_name = null;
                }
              ];
              node_acls = map (wwn: {
                node_wwn = wwn;
                mapped_luns = [
                  {
                    index = 0;
                    tpg_lun = 0;
                    write_protect = false;
                  }
                ];
              }) initiators;
              parameters = { };
              portals = [
                {
                  ip_address = "0.0.0.0";
                  port = 3260;
                  iser = false;
                  offload = false;
                }
              ];
            }
          ];
        }
      ];
    };
  };

  # LAN-only; nixos-fw is rebuilt on every firewall start, so this closes with it.
  networking.firewall.extraCommands = ''
    iptables -w -A nixos-fw -p tcp -s 192.168.1.0/24 --dport 3260 -j nixos-fw-accept
  '';
}
