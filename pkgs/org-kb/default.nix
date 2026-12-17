{ python3Packages }:

python3Packages.buildPythonApplication {
  pname = "org-kb";
  version = "0.1.0";
  pyproject = true;
  src = ./.;

  build-system = [ python3Packages.setuptools ];
  dependencies = with python3Packages; [ fastapi uvicorn httpx mcp ];

  doCheck = false;
  pythonImportsCheck = [ "org_kb" ];
}
