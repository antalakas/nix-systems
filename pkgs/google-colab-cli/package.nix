# Google's Colab CLI (`colab`): provisions Colab runtimes and runs code on
# them from the terminal. Upstream ships it only on PyPI, and two of its
# dependencies — jupyter-kernel-client (pinned ==0.9.0 upstream) and its own
# dependency jupyter-mimetypes — are not in nixpkgs either, so all three are
# built here from their published wheels. Everything else comes from nixpkgs.
#
# To bump: take the new wheel's sha256 from
# https://pypi.org/pypi/google-colab-cli/json and check `requires_dist` for a
# new jupyter-kernel-client pin.

{ lib, python3Packages }:

let
  py = python3Packages;

  wheel =
    { pname, version, hash }:
    py.fetchPypi {
      inherit pname version hash;
      format = "wheel";
      dist = "py3";
      python = "py3";
    };

  jupyter-mimetypes = py.buildPythonPackage rec {
    pname = "jupyter_mimetypes";
    version = "0.3.0";
    format = "wheel";
    src = wheel {
      inherit pname version;
      hash = "sha256-KlvkZTCmRsOhvniaIPz/8ecsYywbHKXTamTwQ12dKvE=";
    };
    dependencies = with py; [
      ipython
      typing-extensions
    ];
    pythonImportsCheck = [ "jupyter_mimetypes" ];
  };

  jupyter-kernel-client = py.buildPythonPackage rec {
    pname = "jupyter_kernel_client";
    version = "0.9.0";
    format = "wheel";
    src = wheel {
      inherit pname version;
      hash = "sha256-d6y48vc42XYl1r0B7ozyHE1ZeQt7pGQQhxLbOHBBbyA=";
    };
    dependencies = with py; [
      jupyter-client
      jupyter-core
      jupyter-mimetypes
      requests
      traitlets
      typing-extensions
      websocket-client
    ];
    pythonImportsCheck = [ "jupyter_kernel_client" ];
  };
in
py.buildPythonApplication rec {
  pname = "google_colab_cli";
  version = "0.8.1";
  format = "wheel";

  src = wheel {
    inherit pname version;
    hash = "sha256-6ny4pqLsM6wCOU3HvorNEcofMUROH6UpgT6CmKHQsp4=";
  };

  dependencies = with py; [
    click
    filelock
    google-auth
    google-auth-oauthlib
    html2text
    jupyter-kernel-client
    keyring
    nbformat
    packaging
    prompt-toolkit
    pydantic
    pygments
    requests
    rich
    typer
    typing-extensions
    websocket-client
  ];

  # `colab update` would try to pip/uv-install over the nix store; bump the
  # version above instead.

  meta = {
    description = "Command-line interface for Google Colab";
    homepage = "https://github.com/googlecolab/google-colab-cli";
    license = lib.licenses.asl20;
    mainProgram = "colab";
  };
}
