{ config, lib, pkgs, ... }:

# Mail for Hermes's sandbox (hosts/gaming/hermes-sandbox.nix) without giving the
# container a mail credential. Proton Bridge's password stays in the GNOME keyring
# on the host; a broker on the host runs himalaya for the container, but only for
# a short allowlist of commands (hermes-mail-broker.py), over a unix socket mounted
# into the container. The image's "himalaya" is a small client for that socket
# (hermes-mail-client.py), so its commands read like the real CLI.
#
# What it can do: read mail, move messages to Trash (`message delete`, which the
# broker turns into a move, so nothing is ever deleted for good), make a folder
# under Folders/, at most 2 a day, and file mail into one
# (`mailbox create`, `message move`: only the user's own Folders/..., never
# protected mail), and send the data-broker deletion letters the
# fuck_data_brokers tool writes (`send`: one plain From, one To, no attachment, a
# req- reference, capped per day; the broker's docstring has the rules). What this
# deliberately cannot do: send anything else, reply, forward, flag, copy, download
# attachments, create a folder outside Folders/, move mail anywhere but Folders/
# or Trash, or empty Trash. A prompt injection in an email can read mail and at
# worst trash some of it or bury it in a folder, recoverably and never from the
# protected senders. It can also make
# the broker send letters, but only as the dedicated address, one recipient each
# and within the daily cap; the recipient list is a file in the sandbox's own
# workspace, so the cap and the fixed sender bound a misuse, not the list. Hermes
# still drafts replies to ordinary mail in chat for the user to send, and the
# AGENTS.md (hermes-sandbox-AGENTS.md) has it show the set and wait for the user's
# go-ahead before it trashes anything or files mail that is not data-broker mail;
# only that prompt asks, the broker does not check. Data-broker letters and the
# filing of broker mail are the user's standing permission, which AGENTS.md passes
# on: Hermes does both without asking. What bounds sending and folder making is
# this broker, not a prompt: the fixed sender, the recipient rules, the daily
# letter cap and at most 2 new folders a day.
#
# Sending settings (the unit's environment below): the From address is the sops
# secret hermes-mail-send-from, one address (change it with sops-secret.sh edit on
# secrets/hosts/gaming.yaml, see the add-secret skill, then rebuild gaming).
# Letters are read from ~/hermes-work/FDB_HOME/outbox, which the container sees as
# /workspace/FDB_HOME/outbox; recipients come from the tool's data directory in
# ~/hermes-work/fdb-inspect; the ledger of attempts is in
# ~/.local/state/hermes-mail-send, outside the directory the container mounts.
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
  sendFrom = config.sops.secrets."hermes-mail-send-from".path;
  work = "${home}/hermes-work";
in
{
  sops.secrets."hermes-mail-protected-senders" = {
    sopsFile = ../../secrets/hosts/gaming.yaml;
    # The broker runs as bosko; the container never sees /run/secrets.
    owner = "bosko";
  };
  # The one address letters are sent as (one line). Not in the public repo.
  sops.secrets."hermes-mail-send-from" = {
    sopsFile = ../../secrets/hosts/gaming.yaml;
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
      Unit.Description = "Mail broker for Hermes's sandbox (reads, moves to Trash, files mail, sends broker letters)";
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
          "HERMES_MAIL_SEND_FROM=${sendFrom}"
          "HERMES_MAIL_WORKSPACE=${work}"
          "HERMES_MAIL_OUTBOX=${work}/FDB_HOME/outbox"
          "HERMES_MAIL_CONTAINER_OUTBOX=/workspace/FDB_HOME/outbox"
          "HERMES_MAIL_BROKER_DATA=${work}/fdb-inspect/src/fuck_data_brokers/data"
          "HERMES_MAIL_SEND_STATE=${home}/.local/state/hermes-mail-send"
        ];
        NoNewPrivileges = true;
        PrivateTmp = true;
        RuntimeMaxSec = 90;
      };
    };
  };
}
