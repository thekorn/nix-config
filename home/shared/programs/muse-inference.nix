{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.custom.museInference;

  # safetensors' tests need torch, which the binary cache lacks for this
  # Python, so building transformers would compile torch from source.
  python = pkgs.python3.override {
    self = python;
    packageOverrides = _: prev: {
      safetensors = prev.safetensors.overridePythonAttrs {doCheck = false;};
    };
  };
  python3Packages = python.pkgs;

  # Meta's local engine for Muse Glimmer. Not in nixpkgs; the macOS wheel
  # bundles its Metal worker, which links only system frameworks.
  package = python3Packages.buildPythonApplication rec {
    pname = "muse-inference";
    version = "0.1.0rc7";
    format = "wheel";
    src = pkgs.fetchurl {
      url = "https://files.pythonhosted.org/packages/55/7b/f59b7ad2859e022845149d600e2ab2131e65e8292e9ef20e37c68a86b27a/muse_inference-${version}-py3-none-macosx_26_0_arm64.whl";
      hash = "sha256-vxah6bt536iQzT5qNzLHl0+ZrWD0vS7kTkxXqHEnHsU=";
    };
    # Only AutoTokenizer is used, which nixpkgs' newer transformers keeps.
    pythonRelaxDeps = ["transformers"];
    # The server runs in a child `python -m muse_inference.launch`, which
    # doesn't see the deps the wrapper script adds itself, so export them.
    makeWrapperArgs = [
      "--prefix"
      "PYTHONPATH"
      ":"
      "${placeholder "out"}/${python.sitePackages}:${python3Packages.makePythonPath dependencies}"
    ];
    dependencies = with python3Packages; [
      fastapi
      uvicorn
      pydantic
      transformers
      jinja2
      jsonschema
      regex
      huggingface-hub
      httpx
      platformdirs
      pyyaml
    ];
    meta = {
      description = "Run Meta's Muse models locally";
      homepage = "https://github.com/meta-models/muse-inference";
      license = lib.licenses.asl20;
      mainProgram = "muse-inference";
      platforms = ["aarch64-darwin"];
    };
  };
in {
  options.custom.museInference.enable = lib.mkEnableOption "muse-inference";

  config = lib.mkIf cfg.enable {
    home.packages = [package];
  };
}
