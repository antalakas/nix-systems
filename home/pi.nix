# Pi (pi-coding-agent), a minimal coding agent, pointed at the local llama.cpp
# server for Qwen4-35B-A3B (hosts/nixos/llama-cpp.nix). Pi suits a local model
# because its system prompt and tool list are short: with the experts in system
# RAM, reading the prompt is the slow part of every turn.
#
# Only models.json is managed here. Pi writes settings.json and auth.json itself
# (the last chosen model, /login), so those stay ordinary files. First run:
# `sudo systemctl start llama-cpp`, then `pi`, then `/model` and pick
# "Qwen4 35B-A3B (local)"; Pi remembers it from then on.
#
# The server only runs on the laptop (nixos). Other hosts use it across the
# tailnet by setting my.pi.llamaUrl; the laptop must be awake with llama-cpp
# started.
{ config, pkgs, lib, ... }:

{
  options.my.pi.llamaUrl = lib.mkOption {
    type = lib.types.str;
    default = "http://localhost:8080/v1";
    description = "OpenAI-compatible base URL of the llama.cpp server Pi uses.";
  };

  config.home.packages = [ pkgs.pi-coding-agent ];

  config.home.file.".pi/agent/models.json".text = builtins.toJSON {
    "$schema" = "https://pi.dev/schemas/models.schema.json";
    providers.local-llama = {
      name = "llama.cpp (laptop)";
      baseUrl = config.my.pi.llamaUrl;
      api = "openai-completions";
      # llama-server runs without --api-key; Pi wants some key to list the model.
      apiKey = "none";
      compat = {
        # Thinking on/off goes to Qwen's chat template as enable_thinking, and
        # preserve_thinking keeps past reasoning in the history, so the server
        # can reuse its prompt cache instead of re-reading the conversation.
        thinkingFormat = "qwen-chat-template";
        maxTokensField = "max_tokens";
      };
      models = [{
        # llama-server serves one model and ignores the ID; this is the label.
        id = "qwen4-35b-a3b";
        name = "Qwen4 35B-A3B (local)";
        reasoning = true;
        # Must match ctx-size in hosts/nixos/llama-cpp.nix.
        contextWindow = 131072;
        maxTokens = 32768;
        # Free: Pi's cost display should read zero.
        cost = { input = 0; output = 0; cacheRead = 0; cacheWrite = 0; };
        # Qwen's recommended sampling (model card): thinking mode by default,
        # its non-thinking values when Pi's thinking level is off.
        samplingParams = { temperature = 1.0; top_p = 0.95; top_k = 20; min_p = 0.0; };
        samplingParamsByThinkingLevel.off = {
          temperature = 0.7; top_p = 0.8; presence_penalty = 1.5;
        };
      }];
    };
  };
}
