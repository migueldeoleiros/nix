# Rootless Podman for the miguel user only, as the OpenClaw sandbox backend.
# Docker stays the container runtime for the existing workloads: no docker
# compat shim, no docker socket emulation, no rootful podman service.
{ vars, ... }:
{
  virtualisation.podman = {
    enable = true;
    dockerCompat = false;
    dockerSocket.enable = false;
    # No bridge networks: the sandbox uses `network none`, so do not touch the
    # host firewall (keeps the media/Anki firewall rules unchanged).
    dns.openFirewall = false;
  };

  # Subordinate uid/gid range for rootless user namespaces.
  users.users.${vars.user}.autoSubUidGidRange = true;
}
