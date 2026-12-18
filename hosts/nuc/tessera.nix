# Tessera on the NUC: a NixOS translation of the repo's docs/deployment.md
# (Caddy §Phase 5, units/*.service + override.conf, the Cloudflare tunnel).
# The checkout itself is not managed here — it lives at /srv/tessera/tessera
# (the 850 PRO) and is cloned and built by hand. Until it exists the units
# below just fail and restart.
#
# Imported alongside ./secrets.nix, since it names sops secrets.
# nix-ld, which pixi/conda envs and npm-native binaries need (generic-Linux
# ELFs), is already on via modules/common.nix.

{ config, pkgs, ... }:
let
  home = "/srv/tessera";
  repo = "${home}/tessera";
  envFile = config.sops.secrets.tessera_env.path;
  path = with pkgs; [ pixi nodejs_22 docker bash coreutils git gawk gnused gnugrep findutils procps which ];
in {
  # The same pixi/node the units use, on PATH for interactive shells (cloning,
  # `pixi install`, `npm ci && npm run build` by hand). Taken from the same
  # pkgs, so shell and services stay in lockstep across nixpkgs updates.
  environment.systemPackages = with pkgs; [ pixi nodejs_22 ];

  users.users.tessera = {
    isSystemUser = true; group = "tessera"; extraGroups = [ "docker" ];
    home = home; createHome = true; shell = pkgs.bash;
  };
  users.groups.tessera = {};

  # Where the single-file tessera binary lives (bin/, copied in by hand from
  # the Binary workflow's artifact: it is state, like the checkout) and where
  # it unpacks its embedded Python (pyapp/, via XDG_DATA_HOME — one folder
  # per build, so old ones can be deleted after an upgrade).
  systemd.tmpfiles.rules = [
    "d ${home}/bin   0755 tessera tessera -"
    "d ${home}/pyapp 0755 tessera tessera -"
  ];

  sops.secrets.tessera_env       = { owner = "tessera"; mode = "0400"; };
  sops.secrets.cloudflared_creds = { mode = "0400"; };

  # ── Caddy: translation of deployment.md §Phase 5 (or reference/Caddyfile) ──
  services.caddy = {
    enable = true;
    virtualHosts.":80".extraConfig = ''
      @api_direct path /auth/* /storage/* /projects/linear/* /teams/* /events/* /oauth/* /.well-known/oauth-authorization-server* /.well-known/oauth-protected-resource*
      handle @api_direct {
        reverse_proxy 127.0.0.1:8000 {
          flush_interval -1
        }
      }
      handle_path /api/* {
        reverse_proxy 127.0.0.1:8000 {
          flush_interval -1
        }
      }
      handle /mcp {
        reverse_proxy 127.0.0.1:8100 {
          flush_interval -1
        }
      }
      handle {
        reverse_proxy 127.0.0.1:3001
      }
    '';
  };

  # ── Cloudflare Tunnel: existing UUID, existing DNS route ──
  services.cloudflared = {
    enable = true;
    tunnels."5701d481-18dd-4d94-bd8b-c7999f66f27d" = {
      credentialsFile = config.sops.secrets.cloudflared_creds.path;
      ingress."tesseralabs.co" = "http://127.0.0.1:80";
      default = "http_status:404";
    };
  };

  # ── Tessera: one unit running the single-file binary ──
  # `tessera serve` runs the API (:8000), the prebuilt pages (:3001) and the
  # MCP servers in one process tree, replacing the pixi-run API and the
  # separate tessera-mcp launcher. The binary is copied in by hand to
  # ${home}/bin (see the tmpfiles rules above); the checkout stays the working
  # directory, so .env, outputs/, data/ and installed tesserae are where they
  # were, and the compose files for the Postgres wait are still at hand.
  systemd.services.tessera-api = {
    after = [ "network.target" "docker.service" ]; requires = [ "docker.service" ];
    wantedBy = [ "multi-user.target" ]; inherit path;
    # No PYTHONPATH: pointing it at the checkout's src/ would make the
    # embedded Python import tessera from there instead of from the binary.
    environment = {
      # Without it the binary looks in ./installed_tesserae, and every
      # installed tessera would seem to have vanished.
      TESSERA_INSTALLED_TESSERAE_DIR = "${repo}/src/tessera/installed_tesserae";
      # Where the binary unpacks its Python, outside the tessera user's $HOME.
      XDG_DATA_HOME = "${home}/pyapp";
      XDG_CACHE_HOME = "${home}/pyapp/cache";
    };
    serviceConfig = {
      User = "tessera"; WorkingDirectory = repo; EnvironmentFile = envFile;
      ExecStartPre = "${pkgs.bash}/bin/bash -c 'until docker compose -f docker-compose.dev.yml -f docker-compose.nuc.yml exec -T db pg_isready -U tessera; do sleep 1; done'";
      # Ports come from TESSERA_API_PORT / TESSERA_WEB_PORT (default 8000 and
      # 3001), so Caddy is unchanged. MCP is on unless .env sets
      # TESSERA_SERVE_MCP=0.
      ExecStart = "${home}/bin/tessera serve --migrate";
      TimeoutStopSec = 30;
      Restart = "on-failure"; RestartSec = 5;
    };
  };
}
