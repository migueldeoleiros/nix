# @brave/brave-search-mcp-server 2.2.0: prebuilt dist from the npm tarball,
# dependencies pinned by the vendored package-lock.json. No runtime download.
{ buildNpmPackage, fetchurl, lib }:
buildNpmPackage {
  pname = "brave-search-mcp-server";
  version = "2.2.0";
  src = fetchurl {
    url = "https://registry.npmjs.org/@brave/brave-search-mcp-server/-/brave-search-mcp-server-2.2.0.tgz";
    hash = "sha512-1zklLPvVCqQKYN3GsdP4c/EBQ4MrcGHBDv3pFth8naoPEp9AKkJ9ns/2Y+0TUvAkMm73nd1dwXlENJkZZFTjSg==";
  };
  sourceRoot = "package";
  postPatch = "cp ${./brave-package-lock.json} package-lock.json";
  npmDepsHash = "sha256-7fEthokL5O4cD8yLGk93nZi9oPjGKn5DWaT+oxUK/ps=";
  dontNpmBuild = true;
  npmFlags = [ "--ignore-scripts" ];
  meta.mainProgram = "brave-search-mcp-server";
}
