# llama.cpp server for Qwen4-35B-A3B on the RTX 2000 Ada (8 GB VRAM).
#
# The model is a mixture of experts: 35B parameters, about 3B used per token,
# plus 20B of n-gram ("engram") embeddings that are table lookups. The Q4 GGUF
# is ~35 GB, far too big for the GPU. --n-cpu-moe keeps the expert weights in
# system RAM and puts attention and the shared layers on the GPU, which is why
# this runs at a usable speed. Ollama can't set that flag, hence a separate server.
#
# Not started at boot: it holds ~35 GB of RAM and most of the VRAM while up,
# which is in the way of games and Sunshine. Start it when wanted:
#   sudo systemctl start llama-cpp      (stop to free the memory again)
# It speaks the OpenAI API on :8080 (http://localhost:8080/v1) and has a chat
# UI at http://localhost:8080.
#
# The model is not fetched by Nix. Download it once into modelDir:
#   nix shell nixpkgs#python3Packages.huggingface-hub -c \
#     hf download unsloth/Qwen4-35B-A3B-GGUF --include 'UD-Q4_K_M/*' \
#     --local-dir /mnt/endeavouros/llama-cpp/models/Qwen4-35B-A3B
{ config, pkgs, lib, inputs, ... }:

let
  # llama.cpp comes from its own nixpkgs pin (nixpkgs-llama in flake.nix).
  llamaPkgs = import inputs.nixpkgs-llama {
    system = "x86_64-linux";
    config.allowUnfree = true;
  };

  modelDir = "/mnt/endeavouros/llama-cpp/models";
  # A split GGUF is loaded by naming its first shard; llama.cpp finds the rest.
  model = "${modelDir}/Qwen4-35B-A3B/UD-Q4_K_M/Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf";

  # CUDA build (not in the binary cache, so it compiles locally). Only the
  # RTX 2000 Ada's architecture (sm_89) is compiled in, instead of every GPU
  # generation nixpkgs targets, to keep that build short.
  llama-cpp-cuda = (llamaPkgs.llama-cpp.override { cudaSupport = true; }).overrideAttrs (old: {
    cmakeFlags = old.cmakeFlags ++ [ "-DCMAKE_CUDA_ARCHITECTURES=89" ];
  });
in
{
  services.llama-cpp = {
    enable = true;
    package = llama-cpp-cuda;
    # Every key becomes a `--key value` flag to llama-server (true = bare flag).
    settings = {
      inherit model;
      # Every interface, like ollama; the firewall below only opens tailscale0.
      host = "0.0.0.0";
      port = 8080;

      # All layers on the GPU, then all expert weights back to the CPU. To tune:
      # lower n-cpu-moe (40, 30, 20...) while watching nvtop; each expert layer
      # moved to the GPU is faster, until VRAM runs out and loading fails.
      n-gpu-layers = 999;
      n-cpu-moe = 999;
      flash-attn = "on";
      # Prompt batches of 2048 instead of 512. With the experts in RAM,
      # llama.cpp copies them to the GPU to process each prompt batch, so
      # bigger batches mean fewer copies and faster prompt reading. Measured
      # before this: ~250-300 tok/s prompt, ~27 tok/s generation. Costs some
      # VRAM for the compute buffer, which ubatch-size sets: 2048 did not fit
      # next to the 128k context on the 8 GB card (context creation failed).
      batch-size = 2048;
      ubatch-size = 1024;
      # 128k for coding agents (home/pi.nix's contextWindow must match).
      # Qwen 4 uses linear attention for part of its layers, so the KV cache
      # stays small; if it still won't load or forces n-cpu-moe up, try 65536.
      ctx-size = 131072;
      jinja = true;
      # Linear-attention layers can't rewind a cached prompt to an arbitrary
      # point, only to a saved checkpoint. The default spacing of 8192 tokens
      # can make an agent re-read up to 8k tokens of history on a turn; 1024
      # keeps that short at the cost of a few more (small) checkpoints.
      checkpoint-min-step = 1024;

      # Qwen's recommended sampling for thinking mode (from the model card).
      temp = 1.0;
      top-p = 0.95;
      top-k = 20;
      min-p = 0.0;

      # Speculative decoding with the MTP layer built into the quant does not
      # fit on the 8 GB card with this context: the MTP context's own compute
      # buffer needed 945 / 420 / 374 MiB at spec-draft-n-ubatch 1024 / 256 /
      # 128 (mostly context-sized, not batch-sized), against ~760 MiB free
      # before its KV cache. Worth retrying on a bigger GPU:
      # spec-type = "draft-mtp";
      # spec-draft-n-max = 2;
    };
  };

  systemd.services.llama-cpp = {
    # Manual start only (see the top of this file).
    wantedBy = lib.mkForce [ ];
    # The model lives on the EndeavourOS partition.
    unitConfig.RequiresMountsFor = [ modelDir ];
    # The module retries after 5 minutes; a failed load is usually a config
    # mistake (wrong path, too little VRAM), so retry sooner and give up.
    serviceConfig.RestartSec = lib.mkForce 10;
    startLimitBurst = 3;
    # The window must be longer than 3 restarts 10s apart, or the counter
    # resets between them and the unit loops forever.
    startLimitIntervalSec = 120;
  };

  # The service runs as a dynamic user, so the models must be world-readable.
  # Owned by andreas so `hf download` works without sudo.
  systemd.tmpfiles.rules = [
    "d /mnt/endeavouros/llama-cpp 0755 andreas users -"
    "d ${modelDir} 0755 andreas users -"
  ];

  # Same as ollama's 11434: the API is unauthenticated, so tailnet only.
  networking.firewall.interfaces."tailscale0".allowedTCPPorts = [ 8080 ];
}
