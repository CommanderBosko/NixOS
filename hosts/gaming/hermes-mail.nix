{ config, lib, pkgs, ... }:

# Mail for Hermes's sandbox (hosts/gaming/hermes-sandbox.nix) without giving the
# container a mail credential. Proton Bridge's password stays in the GNOME keyring
# on the host; a broker on the host runs himalaya for the container, but only for
# a short allowlist of commands (hermes-mail-broker.py), over a unix socket mounted
# into the container. The image's "himalaya" is a small client for that socket
# (hermes-mail-client.py), so the proton-mail skill reads like the real CLI.
#
# What it can do: read mail, and move messages to Trash (`message delete`, which
# the broker turns into a move, so nothing is ever deleted for good). What this
# deliberately cannot do: send, reply, forward, flag, copy, download attachments,
# change folders or empty Trash. A prompt injection in an email can read mail and
# at worst trash some of it, recoverably and never from the protected senders; it
# cannot send any. Hermes drafts the reply text in chat and the user sends it
# themselves, and the proton-mail skill has it show the set and wait for the
# user's go-ahead before it trashes anything.
#
# Protected senders: a sops secret (secrets/hosts/gaming.yaml, one address per
# line, never in the public repo) lists family addresses whose mail, from or to
# them, must never be deleted. The broker serves it to Hermes
# (`himalaya protected-senders`) and enforces it in guard(): a trash of any message
# from or to them is refused, the whole batch (exit 3; exit 4 when it could not
# check; see the broker's docstring). To change the list: `sops-secret.sh edit` on that
# file (see the add-secret skill), then rebuild gaming.
let
  home = config.users.users.bosko.home;
  runDir = "${home}/.local/state/hermes-mail";
  # Replaces writePython3's default ignore list, so the line-break rules stay off.
  ignore = [
    "E501"
    "W503"
    "W504"
  ];
  broker = pkgs.writers.writePython3Bin "hermes-mail-broker" {
    flakeIgnore = ignore;
  } (builtins.readFile ./hermes-mail-broker.py);
  client = pkgs.writers.writePython3Bin "himalaya" {
    flakeIgnore = ignore;
  } (builtins.readFile ./hermes-mail-client.py);
  protectedSenders = config.sops.secrets."hermes-mail-protected-senders".path;
in
{
  sops.secrets."hermes-mail-protected-senders" = {
    sopsFile = ../../secrets/hosts/gaming.yaml;
    # The broker runs as bosko; the container never sees /run/secrets.
    owner = "bosko";
  };

  hermesSandbox.packages = [ client ];
  hermesSandbox.volumes = [ "${runDir}:/run/hermes-mail" ];

  home-manager.users.bosko.systemd.user = {
    sockets.hermes-mail = {
      Unit.Description = "Mail broker socket for Hermes's sandbox";
      Socket = {
        ListenStream = "${runDir}/mail.sock";
        Accept = true;
        DirectoryMode = "0700";
        SocketMode = "0600";
        MaxConnections = 4;
      };
      Install.WantedBy = [ "sockets.target" ];
    };

    # One instance per connection (Accept=true). himalaya finds the Bridge
    # password through secret-tool and the session's D-Bus keyring.
    services."hermes-mail@" = {
      Unit.Description = "Mail broker for Hermes's sandbox (reads, moves to Trash)";
      Service = {
        ExecStart = "${broker}/bin/hermes-mail-broker";
        StandardInput = "socket";
        StandardOutput = "socket";
        # Not the default: StandardError inherits StandardOutput, so the broker's log
        # line would land in the socket ahead of its JSON reply.
        StandardError = "journal";
        Environment = [
          "PATH=${lib.makeBinPath [ pkgs.himalaya pkgs.libsecret ]}"
          "HERMES_MAIL_PROTECTED_SENDERS=${protectedSenders}"
        ];
        NoNewPrivileges = true;
        PrivateTmp = true;
        RuntimeMaxSec = 90;
      };
    };
  };
}
