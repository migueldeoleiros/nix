# asus-laptop

Headless NixOS server (ASUS X551CA, Celeron 1007U, 8 GB, 1 TB HDD, UEFI). Target:
`.#miguel@asus-laptop`. No Home Manager.

## Manual steps not in Nix

- **Admin password hash:** `/var/lib/nixos-secrets/miguel-password-hash` (root:root 0600, one
  line, yescrypt/sha512). Users are immutable and root is locked, so `passwd` does nothing;
  edit this file and rebuild. Rebuild/boot refuses a missing or invalid hash. Create it
  before `nixos-install`:
  ```sh
  sudo install -d -m 0700 /mnt/var/lib/nixos-secrets
  sudo sh -c 'umask 077; nix --extra-experimental-features "nix-command flakes" shell nixpkgs#mkpasswd -c mkpasswd -m yescrypt > /mnt/var/lib/nixos-secrets/miguel-password-hash'
  ```
- **Wi-Fi:** copy the NetworkManager connection profile (root 0600) to
  `/mnt/etc/NetworkManager/system-connections/`. It is not in Git.
- **Portainer:** register environment `asus-laptop` (Docker Standalone Agent,
  `192.168.1.137:9001`) in the NAS Portainer. Pairing resets on every Agent restart, so
  re-claim it from the NAS after restarts.
- **Disk layout:** GPT, 1 GiB ESP at `/boot`, rest ext4, 4 GiB swapfile (declared in Nix).
  If recreating filesystems, regenerate `hardware-configuration.nix` (UUIDs are specific
  to this disk).
- **Recovery:** locked root cannot log in in emergency mode. Keep a USB installer and a
  tested console password.

## Reinstall

Boot a NixOS minimal installer, partition and mount at `/mnt`, then from the admin machine
copy the working tree (new files must be tracked first):

```sh
git ls-files -z | rsync -a --from0 --files-from=- ./ nixos@<installer-ip>:/tmp/nix-config/
```

On the laptop:

```sh
sudo mkdir -p /mnt/etc/nixos && sudo cp -a /tmp/nix-config/. /mnt/etc/nixos/
sudo nixos-generate-config --root /mnt --show-hardware-config |
  sudo tee /mnt/etc/nixos/hosts/asus-laptop/hardware-configuration.nix >/dev/null
# create the password hash (above), then:
sudo nixos-install --root /mnt --flake '/mnt/etc/nixos#miguel@asus-laptop' --no-root-passwd
```

After first boot: `sudo -k; sudo -v` prompts for the password, `systemctl --failed` is empty,
and SSH works with `keys/miguel.pub`'s private key. mDNS (`asus-laptop.local`) is best effort; use
the DHCP address if it fails. Later rebuilds run on the laptop:
`sudo nixos-rebuild switch --flake '/etc/nixos#miguel@asus-laptop'`.

## Network guards

TCP 9001 (Portainer Agent), 8020 (future Anki), 61208 (Glances) are NAS-only (`.135`) via
dedicated iptables chains, not `allowedTCPPorts`. Media UI ports (7878, 8989, 9696, 8686,
8080, 5030, 8265, 5005) are open to the LAN `/24`; qBittorrent peer port 6881 is open to
all. Docker-published ports must bind `192.168.1.137` only (IPv4); the guards match the
original destination. Check with `iptables -t nat -S DOCKER`. The chains stay DROP-only
when the firewall stops. To remove a module, delete its import and clean its leftover
chains by hand; never flush all rules.
