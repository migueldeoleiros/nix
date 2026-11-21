{ pkgs, ... }:

{
  # Helpers only. boot.supportedFilesystems.nfs would also enable rpcbind/daemons;
  # add that only when real mounts are configured.
  system.fsPackages = [ pkgs.nfs-utils ];
}
