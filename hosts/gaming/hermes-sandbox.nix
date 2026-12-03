{ config, lib, pkgs, ... }:

# Hermes's shell, file and execute_code tools run in a rootless podman container
# instead of as bosko on the host (Hermes's built-in "docker" terminal backend; it
# finds podman by itself, HERMES_DOCKER_BINARY just pins it). The container has no
# ~/.ssh, no sops key, no gh login, no keyring or D-Bus, no herdr/kitty sockets and
# none of /run/secrets: only the three homelab credentials Hermes forwards, and
# ~/hermes-work as /workspace. Gaming-only by decision (2026-12-03): the other
# desktops reach Hermes on gaming through herdr, so nothing here is rolled out
# to them. Hermes on laptop and natalie-laptop still runs unsandboxed as bosko.
#
# Still on the host as bosko: the Hermes process itself, its MCP servers (tailscale,
# nixos), plugins and hooks. The container also skips Hermes's command-approval
# checks, so the container is the boundary, not approvals.deny.
#
# What the container does NOT have, on purpose: himalaya and the keyring, so the
# proton-mail skill does not work from here. Mail needs its own answer.
let
  cfg = config.hermesSandbox;
  home = config.users.users.bosko.home;
  podman = config.virtualisation.podman.package;

  # Built from nixpkgs (no Docker Hub pull). The tag is the content hash, so a
  # rebuilt image changes the name Hermes is told to use and it starts a fresh
  # container instead of reusing one from the old image.
  image = pkgs.dockerTools.buildLayeredImage {
    name = "localhost/hermes-sandbox";
    contents = [
      pkgs.dockerTools.fakeNss
      pkgs.dockerTools.binSh
      pkgs.dockerTools.usrBinEnv
      pkgs.dockerTools.caCertificates
    ]
    ++ (with pkgs; [
      bashInteractive
      coreutils
      findutils
      gnugrep
      gnused
      gawk
      diffutils
      gnutar
      gzip
      curl
      jq
      git
      ripgrep
      python3
      # Small diagnostics Hermes reaches for (hostname, ps, which, dig, ...).
      hostname
      procps
      which
      less
      file
      unzip
      dnsutils
    ])
    ++ cfg.packages;
    config.Env = [
      "PATH=/bin"
      "LANG=C.UTF-8"
      "SSL_CERT_FILE=/etc/ssl/certs/ca-bundle.crt"
    ];
  };
  ref = "${image.imageName}:${image.imageTag}";
in
{
  options.hermesSandbox = {
    packages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = "Host wrappers (hermes-homelab-api, hermes-monitor, ...) baked into the sandbox image.";
    };
    image = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = image;
      description = "The sandbox image archive.";
    };
    ref = lib.mkOption {
      type = lib.types.str;
      readOnly = true;
      default = ref;
      description = "name:tag podman knows the sandbox image by.";
    };
  };

  config = {
    # Rootless: bosko stays out of the "podman" group (root-equivalent), and has a
    # subuid range already. Container root maps to bosko on the host.
    virtualisation.podman.enable = true;

    # Hermes's workspace in the container. It was created by hand before.
    systemd.tmpfiles.rules = [ "d ${home}/hermes-work 0755 bosko users -" ];

    home-manager.users.bosko = {
      # Loads the image into bosko's rootless store. Hermes would otherwise try to
      # "podman pull" a local-only name and fail.
      systemd.user.services.hermes-sandbox-image = {
        Unit.Description = "Load the Hermes sandbox image into rootless podman";
        Service = {
          Type = "oneshot";
          RemainAfterExit = true;
          Environment = [ "PATH=/run/wrappers/bin:${lib.makeBinPath [ podman pkgs.coreutils ]}" ];
          ExecStart = pkgs.writeShellScript "load-hermes-sandbox" ''
            podman image exists "${ref}" || podman load -i ${image}
          '';
        };
        Install.WantedBy = [ "default.target" ];
      };

      services.hermes-agent = {
        environment.HERMES_DOCKER_BINARY = "${podman}/bin/podman";
        settings.terminal = {
          backend = "docker";
          docker_image = ref;
          # Only these reach the container (the default is none); anything listed
          # is readable by whatever runs in there.
          docker_forward_env = [
            "JELLYFIN_API_KEY"
            "IMMICH_API_KEY"
            "PIHOLE_PASSWORD"
          ];
          # Host network so the loopback services (Jellyfin, Immich, Pinchflat,
          # Prometheus) are reachable. Narrowing this is a follow-up.
          docker_extra_args = [
            "--network"
            "host"
          ];
          docker_volumes = [ "${home}/hermes-work:/workspace" ];
          # A clean container per session: nothing carries over between runs.
          container_persistent = false;
          # Hermes asks for a per-container disk quota; rootless podman has none.
          container_disk = 0;
          cwd = "/workspace";
        };
      };
    };
  };
}
