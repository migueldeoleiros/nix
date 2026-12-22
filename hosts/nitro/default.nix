{ inputs, lib, pkgs, system, vars, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./nvidia.nix
    ../../modules/nixos/profiles/base-desktop.nix
  ] ++
      import ../../modules/nixos/btop ++
  #   import ../../modules/nixos/vm ++
      import ../../modules/nixos/syncthing ++
      import ../../modules/nixos/docker ++
      import ../../modules/nixos/podman ++
      import ../../modules/nixos/flatpak ++
      import ../../modules/nixos/gnupg ++
      import ../../modules/nixos/kdeconnect ++
      import ../../modules/nixos/games ++
      import ../../modules/nixos/packet ++
      import ../../modules/nixos/netbird;

  services.gnome.gnome-keyring.enable = true;
  services.netbird.enable = true;

  services.udev.packages = [
    (pkgs.writeTextFile {
      name = "keychron-nape-pro-udev-rules";
      destination = "/lib/udev/rules.d/70-keychron-nape-pro.rules";
      text = ''
        # Keychron Launcher opens USB interface 02 through WebHID.
        # For another device, use `udevadm info -q property -n /dev/hidrawN` and add a match for its vendor, product, and interface IDs.
        SUBSYSTEM=="hidraw", SUBSYSTEMS=="usb", ATTRS{bInterfaceNumber}=="02", IMPORT{builtin}="usb_id"
        SUBSYSTEM=="hidraw", KERNEL=="hidraw*", ENV{ID_VENDOR_ID}=="3434", ENV{ID_MODEL_ID}=="0440", ENV{ID_USB_INTERFACE_NUM}=="02", TAG+="uaccess"
      '';
    })
  ];

  services.openiscsi = {
    enable = true;
    name = "iqn.2026-12.md.miguel:nitro";
  };

  environment.systemPackages = [
    (pkgs.writeShellApplication {
      name = "connect-asus-disc";
      runtimeInputs = [ pkgs.openiscsi pkgs.systemd ];
      text = ''
        portal=192.168.1.137:3260
        target=iqn.2026-12.md.miguel:asus-laptop:optical
        shopt -s nullglob

        optical_devices() {
          local session block
          for session in /sys/class/iscsi_session/session*; do
            [[ $(<"$session/targetname") == "$target" ]] || continue
            for block in "$session"/device/target*/*/block/sr*; do
              printf '%s\n' "''${block##*/}"
            done
          done
        }

        mapfile -t drives < <(optical_devices)
        if (( ''${#drives[@]} == 0 )); then
          sudo iscsiadm -m node -T "$target" -p "$portal" --op new
          sudo iscsiadm -m node -T "$target" -p "$portal" --login
          udevadm settle --timeout=10
          mapfile -t drives < <(optical_devices)
        fi

        if (( ''${#drives[@]} != 1 )); then
          echo "Expected exactly one ASUS optical drive." >&2
          exit 1
        fi

        drive="''${drives[0]}"
        limit="/sys/block/$drive/queue/max_sectors_kb"
        if [[ $(<"$limit") != 64 ]]; then
          printf '64\n' | sudo tee "$limit" >/dev/null
          [[ $(<"$limit") == 64 ]]
          sudo udevadm trigger --action=change "/sys/class/block/$drive"
        fi
        printf 'ASUS optical drive connected as /dev/%s\n' "$drive"
      '';
    })
  ];

  # SSH with password login (phone has no key yet). Switch to key-only once it does.
  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = true;
      KbdInteractiveAuthentication = false;
      AllowUsers = [ vars.user ];
      X11Forwarding = false;
    };
  };

  system.stateVersion = "25.11";
}
