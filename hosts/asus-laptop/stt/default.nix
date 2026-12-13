# Local STT for OpenClaw voice notes: transcribe.cpp + parakeet-ultra.
# `model` selects the quant (q8_0 | q5_k_m | q4_k_m).
{ pkgs, model ? "q8_0" }:
let
  transcribe = pkgs.callPackage ./transcribe-cpp.nix { };
  models = pkgs.callPackage ./models.nix { };
  openclaw-stt = pkgs.callPackage ./openclaw-stt.nix {
    inherit transcribe;
    modelFile = models.${model};
  };
in { inherit transcribe models openclaw-stt; }
