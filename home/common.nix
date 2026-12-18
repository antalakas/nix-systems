# User configuration shared by every host: the CLI toolchain, git identity,
# shell, the Claude Code sandbox and the Codex CLI. Nothing here may depend on
# a graphical session — desktop apps and Wayland config belong in
# home/desktop.nix.
#
# `home.stateVersion` is deliberately absent: it records when a host was first
# installed, so each host sets its own.

{ config, pkgs, lib, inputs, ... }:

{
  imports = [ ../neovim.nix ];

  home.username = "andreas";
  home.homeDirectory = "/home/andreas";

  programs.home-manager.enable = true;

  # Wrapper scripts (claude-sandbox and friends) live here.
  home.sessionVariables = {
    PATH = "$HOME/.local/bin:$PATH";
  };

  home.packages = with pkgs; [
    # CLI essentials
    ripgrep
    fd
    eza # modern ls
    bat # modern cat
    fzf # fuzzy finder
    lazygit # git TUI
    lazydocker # docker TUI
    gh # GitHub CLI
    plocate
    glow # terminal markdown renderer
    zip
    unzip

    # Kubernetes utilities (global, version-agnostic)
    kubectl
    kubectx # includes kubens
    k9s
    stern # multi-pod log tailing

    # Cloud & secrets
    awscli2 # needed by kubeconfig `aws eks get-token`
    aws-vault
    sops
    age
    # Derives a host's age key from its SSH host key — the bootstrap step in
    # docs/forge-install.md §7. Installed rather than `nix run nixpkgs#`-ed
    # because it is wanted during an install and a reinstall, which are exactly
    # the moments a flake-registry fetch is least welcome.
    ssh-to-age

    # Data wrangling
    yq-go # jq for YAML

    # Python dev
    pixi

    # Go dev. delve provides `dlv`, the debug adapter Zed drives for Go
    # (debugger: start / F4). Keep these two from drifting apart: delve
    # refuses to attach when it is older than the Go release, so taking both
    # from this one nixpkgs pin is what keeps the debugger working.
    go
    delve

    # Node.js (npm, npx)
    nodejs_22

    # Google's Colab CLI (`colab`): Colab runtimes from the terminal, and from
    # agents. Not in nixpkgs, so built here — see the package for bumping.
    (callPackage ../pkgs/google-colab-cli/package.nix { })

    # HP 48-style RPN calculator (the rpn48 flake input)
    inputs.rpn48.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  # OpenAI's Codex CLI, on the host rather than in the Claude sandbox: it is
  # wanted as a second agent on the laptop and on forge, at the shell, the way
  # `claude` is when the sandbox is not the point. nixpkgs' build is what
  # this installs — the npm package would mean an `npm install -g` outside
  # nix on every host, and a version nothing in this repo records.
  #
  # No `settings` on purpose. With any at all, home-manager owns
  # ~/.codex/config.toml as a store symlink, and codex writes to that file
  # itself — a directory trusted at the first prompt, the model picked in
  # /model — so the write fails or the choice is lost on the next `nrs`.
  # Left unset, the module installs the package and nothing else, and codex
  # keeps its own config. What the store must not hold anyway is
  # ~/.codex/auth.json, the login: `codex login` on a host with a browser,
  # `codex login --device-auth` on forge — see docs/forge-install.md §8.
  programs.codex.enable = true;

  programs.direnv = {
    enable = true;
    nix-direnv.enable = true; # faster cached nix shells
  };

  programs.git = {
    enable = true;
    signing.format = "openpgp";
    settings = {
      user.name = "antalakas";
      user.email = "antalakas@gmail.com";
      init.defaultBranch = "main";
      pull.rebase = true;
      push.autoSetupRemote = true;
      url."git@github.com:".insteadOf = "https://github.com/";
    };
  };

  # Long-running work belongs in tmux: on a machine reached only over SSH, a
  # dropped connection otherwise takes the build with it.
  programs.tmux = {
    enable = true;
    mouse = true;
    historyLimit = 50000;
    escapeTime = 10; # the default 500ms is felt as lag by vim
    keyMode = "vi";
    clock24 = true;
    terminal = "tmux-256color";
    extraConfig = ''
      # Truecolor passthrough, so colorschemes match a local terminal.
      set -ga terminal-overrides ",*256col*:Tc"
      set -g renumber-windows on
      set -g set-clipboard on
    '';
  };

  programs.zsh = {
    enable = true;
    history = {
      size = 10000;
      save = 10000;
      path = "${config.home.homeDirectory}/.zsh_history";
      ignoreDups = true;
      share = true;
    };

    oh-my-zsh = {
      enable = true;
      plugins = [ "git" "sudo" "history" "fzf" "kubectl" "aws" ];
    };

    initContent = ''
      # Powerlevel10k
      source ${pkgs.zsh-powerlevel10k}/share/zsh-powerlevel10k/powerlevel10k.zsh-theme
      [[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

      # Aliases
      # --icons=auto, not a bare --icons: the flag takes an OPTIONAL value, so
      # `ls somefile` has eza consume the filename as that value and fail with
      # "invalid value 'somefile' for '--icons [<WHEN>]'". Pinning the value
      # frees the positional argument. `auto` keeps the current behaviour —
      # icons when stdout is a terminal, none when piped.
      alias ls='eza --icons=auto'
      alias ll='eza -la --icons=auto'
      alias cat='bat'
      alias lg='lazygit'
      alias ld='lazydocker'

      # Kubernetes aliases
      alias k='kubectl'
      alias kctx='kubectx'
      alias kns='kubens'

      # Local secrets (not tracked by git)
      [[ -f ~/.zshrc.secrets ]] && source ~/.zshrc.secrets
    '';
  };

  xdg.configFile = {
    # aws-vault configuration
    "aws-vault/config".text = ''
      # Default session duration
      duration=8h
    '';
  };

  home.file = {
    # Powerlevel10k prompt, so both hosts look the same. Generated by the p10k
    # wizard rather than written by hand — do not edit it in place, re-run
    # `p10k configure` and copy the result back over this file.
    #
    # The wizard itself is disabled system-wide (modules/common.nix): it cannot
    # complete against a home-manager-owned ~/.zshrc, and without this file a
    # fresh host would hit it on every login. The `source ~/.p10k.zsh` above
    # picks this up.
    #
    # Nerd Font glyphs throughout (nerdfont-v3 + powerline), so it renders
    # correctly in a terminal that has the font and badly on a bare TTY. That
    # is a property of the console, not something to fix here.
    ".p10k.zsh".source = ../dotfiles/p10k.zsh;

    # Claude Code sandbox. Identical on every host: it needs Docker to run at
    # all, and what else it borrows from the host — the Docker socket, the Nix
    # store and daemon — the launcher discovers at start and does without when
    # absent. The machine-specific parts (GitHub PATs, profile logins) live
    # outside the nix store — see docs/forge-install.md.
    ".config/claude-code/Dockerfile".source = ../dotfiles/claude-code/Dockerfile;
    ".local/bin/claude-sandbox" = {
      source = ../dotfiles/claude-code/claude-sandbox;
      executable = true;
    };

    # Reference mounts. Machine-specific until its entries became relative to
    # $CLAUDE_REFS_ROOT; now the list of repos is shared and only the root is
    # per-host, so a new machine gets every /ref mount from the rebuild rather
    # than from retyping eighteen absolute paths.
    ".config/claude-code/refs.conf".source = ../dotfiles/claude-code/refs.conf;
  };
}
