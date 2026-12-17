# Self-hosted GitHub Actions runners for tessera, so its CI stops spending the
# free account's included minutes.
#
# These register against the repository, not the TheCloudOpsCompany org, so
# the token only needs rights on that one repo: a fine-grained PAT with the org
# as resource owner, scoped to tessera, with "Administration: Read and write"
# (the permission that covers runner registration). It is not the one-hour
# registration token the GitHub UI shows — the module re-registers on every
# rebuild that changes a runner, and that token would have expired long before.
#
# Imported only alongside secrets.nix, and like every sops secret the key must
# be in secrets/forge.yaml before the rebuild that names it:
#
#   sops secrets/forge.yaml   # add: github_runner_tessera: github_pat_...
#
# Isolation: with `user` left unset, each runner is a systemd DynamicUser —
# no home, not in wheel or docker, cannot read /home/andreas. CI runs whatever
# the checked-out commit says, so keep it that way: adding the runner to the
# docker group would be handing root to every workflow file.
#
# Forge is powered off between sessions (docs/forge-install.md §11). Jobs
# queued while it is down wait for a runner and are failed by GitHub after
# 24 hours, so a push made with forge asleep needs a re-run once it is up.

{ config, lib, pkgs, ... }:

let
  # One runner takes one job at a time. Three lets tessera's six jobs run
  # mostly in parallel; forge has the cores and RAM for it.
  count = 3;

  runner = i: {
    enable = true;
    url = "https://github.com/TheCloudOpsCompany/tessera";
    tokenFile = config.sops.secrets.github_runner_tessera.path;
    name = "forge-tessera-${toString i}";
    extraLabels = [ "tessera-ci" ];
    # Take over a registration of the same name left behind by a reinstall or
    # a wiped state directory, instead of failing to start.
    replace = true;
    # On disk, not the module's default of /run: that is RAM-backed, capped at
    # 25% of memory and shared with every system service, and three runners'
    # checkouts, pixi envs and cargo target dirs could fill it. The module
    # empties this directory whenever the service starts, so it is scratch
    # space, not a cache that survives forge's power-offs.
    workDir = "/var/cache/github-runner/tessera-${toString i}";
    serviceOverrides = {
      # systemd creates it and chowns it to the runner's dynamic user.
      CacheDirectory = [ "github-runner/tessera-${toString i}" ];
      # Worst case for all three is 48G of forge's 96G, so a runaway job is
      # OOM-killed inside its own unit instead of taking kind or the sandbox.
      MemoryMax = "16G";
      # A small share while anything else on forge wants CPU (default weight
      # is 100), but all 24 cores when the box is otherwise idle.
      CPUWeight = 20;
    };
    # The actions/setup-* steps download generic-Linux binaries (Node, Python,
    # the Rust toolchain); nix-ld (modules/common.nix) is what lets them run.
    # These are the tools those binaries and build scripts expect on PATH:
    # rustc links through `cc`, and native crates and wheels want make and
    # pkg-config.
    extraPackages = with pkgs; [
      gcc
      gnumake
      pkg-config
      curl
      unzip
      xz
      zstd
      which
    ];
  };
in
{
  # The runner service reads the token as root before dropping to its dynamic
  # user, so the default 0400 root:root is right.
  sops.secrets.github_runner_tessera = { };

  services.github-runners = lib.listToAttrs (map
    (i: lib.nameValuePair "tessera-${toString i}" (runner i))
    (lib.range 1 count));
}
