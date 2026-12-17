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
# Isolation: the runners share a dedicated system user, github-runner — no
# login, not in wheel or docker — and the module's systemd sandboxing still
# applies (ProtectHome hides /home/andreas, ProtectSystem=strict makes the rest
# read-only). CI runs whatever the checked-out commit says, so keep it that
# way: adding the runner to the docker group would be handing root to every
# workflow file.
#
# Not a DynamicUser, which is the module's default: with workDir set, systemd
# puts a DynamicUser's directories under /var/{lib,cache}/private behind a
# symlink, and the module's own bind mount of workDir then leaves the runner
# unable to write there (setup-work-dirs: "ln: … Permission denied"). A fixed
# user owns a plain directory created by tmpfiles below.
#
# Forge is powered off between sessions (docs/forge-install.md §11). Jobs
# queued while it is down wait for a runner and are failed by GitHub after
# 24 hours, so a push made with forge asleep needs a re-run once it is up.

{ config, lib, pkgs, ... }:

let
  # One runner takes one job at a time. Six matches tessera's six CI jobs, so
  # a push runs them all at once, as GitHub's hosted runners did.
  count = 6;
  indices = lib.range 1 count;

  workDir = i: "/var/cache/github-runner-work/tessera-${toString i}";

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
    # 25% of memory and shared with every system service, and six runners'
    # checkouts, pixi envs and cargo target dirs could fill it. The module
    # empties this directory whenever the service starts, so it is scratch
    # space, not a cache that survives forge's power-offs.
    workDir = workDir i;
    user = "github-runner";
    group = "github-runner";
    serviceOverrides = {
      # Worst case for all six is 60G of forge's 96G, so a runaway job is
      # OOM-killed inside its own unit instead of taking kind or the sandbox.
      # Still above the 8G that GitHub's hosted runners gave these jobs.
      MemoryMax = "10G";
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

  users.users.github-runner = {
    isSystemUser = true;
    group = "github-runner";
  };
  users.groups.github-runner = { };

  systemd.tmpfiles.rules =
    map (i: "d ${workDir i} 0750 github-runner github-runner -") indices;

  services.github-runners = lib.listToAttrs (map
    (i: lib.nameValuePair "tessera-${toString i}" (runner i))
    indices);
}
