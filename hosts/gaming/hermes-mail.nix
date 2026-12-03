{ config, lib, pkgs, ... }:

# Mail for Hermes's sandbox (hosts/gaming/hermes-sandbox.nix) without giving the
# container a mail credential. Proton Bridge's password stays in the GNOME keyring
# on the host; a broker on the host runs himalaya for the container, but only for
# read-only commands (hermes-mail-broker.py), over a unix socket mounted into the
# container. The image's "himalaya" is a small client for that socket
# (hermes-mail-client.py), so the proton-mail skill reads like the real CLI.
#
# What this deliberately cannot do: send, reply, delete, move or flag. A prompt
# injection in an email can read mail, but it cannot send any. Hermes drafts the
# reply text in chat and the user sends it themselves.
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
in
{
  hermesSandbox.packages = [ client ];
  hermesSandbox.volumes = [ "${runDir}:/run/hermes-mail" ];

  home-manager.users.bosko.systemd.user = {
    sockets.hermes-mail = {
      Unit.Description = "Read-only mail broker socket for Hermes's sandbox";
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
      Unit.Description = "Read-only mail broker for Hermes's sandbox";
      Service = {
        ExecStart = "${broker}/bin/hermes-mail-broker";
        StandardInput = "socket";
        StandardOutput = "socket";
        # Not the default: StandardError inherits StandardOutput, so the broker's log
        # line would land in the socket ahead of its JSON reply.
        StandardError = "journal";
        Environment = [ "PATH=${lib.makeBinPath [ pkgs.himalaya pkgs.libsecret ]}" ];
        NoNewPrivileges = true;
        PrivateTmp = true;
        RuntimeMaxSec = 90;
      };
    };
  };
}
