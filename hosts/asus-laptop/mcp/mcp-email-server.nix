# mcp-email-server 1.14.0 from the pinned PyPI wheel. It needs the mcp 1.x API
# (nixpkgs ships mcp 2.x), so mcp 1.30.0 is pinned from its PyPI wheel too.
# Remaining dependencies come from nixpkgs. No runtime download.
{ python3Packages, fetchurl }:
let
  py = python3Packages;
  mcp1 = py.buildPythonPackage {
    pname = "mcp";
    version = "1.30.0";
    format = "wheel";
    src = fetchurl {
      url = "https://files.pythonhosted.org/packages/f5/f4/e58bc33317c92a0203664daaf00bf6f41166cc0149e5d6870a03f7cd004a/mcp-1.30.0-py3-none-any.whl";
      hash = "sha256-Zm7bUAlQPhBHydYDRqdW+UsmHwXMJiXyPUHHKP/EhNA=";
    };
    dependencies = with py; [
      anyio httpx httpx-sse jsonschema pydantic pydantic-settings pyjwt cryptography
      python-multipart sse-starlette starlette typing-extensions typing-inspection
      uvicorn python-dotenv typer rich
    ];
    doCheck = false;
  };
in
py.buildPythonApplication {
  pname = "mcp-email-server";
  version = "1.14.0";
  format = "wheel";
  src = fetchurl {
    url = "https://files.pythonhosted.org/packages/53/b4/a8d2c5a30b5032358ddcec850a26e23ac8487ed61fa5b0421fcc311c9356/mcp_email_server-1.14.0-py3-none-any.whl";
    hash = "sha256-6Q24K7YgrSTTMVCUSvMG5AG9Dm6ge6K5Xukt01neNUs=";
  };
  dependencies = (with py; [
    aioimaplib aiosmtplib anyio beautifulsoup4 click filelock jinja2 keyring
    loguru pydantic pydantic-settings tomli-w typer uvicorn starlette
  ]) ++ [ mcp1 ];
  pythonRelaxDeps = true;
  pythonRemoveDeps = [ "pywin32" "tzdata" ];
  doCheck = false;
  meta.mainProgram = "mcp-email-server";
}
