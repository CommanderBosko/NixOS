"""Read-only mail broker for Hermes's sandbox container.

Runs on the host as bosko, once per connection (systemd socket activation,
Accept=yes; see hermes-mail.nix). The container holds no mail credential: it
sends one JSON line (a himalaya argument list) to the socket, and this checks
it against a short allowlist of read-only commands, runs himalaya with the
account's real config (the Bridge password comes from the GNOME keyring, here
and nowhere else) and sends back one JSON line {"code", "out", "err"}.

Allowed: mailbox list, envelope list, envelope search, message read, and
protected-senders (answered from the list below, not by himalaya). Anything
else, including send, flag changes, --config/--account/--backend and every
protocol-specific subcommand, is refused.

Protected senders: addresses (one per line, a sops secret whose path is in
$HERMES_MAIL_PROTECTED_SENDERS) whose mail must never be deleted, trashed or
swept up in a bulk clean. Nothing here can delete today, but guard() runs on
every request that gets past build() and is keyed on the himalaya command, so
a delete or move added to COMMANDS later is checked without any more wiring.
It fails closed: an unreadable list, or a message whose sender can't be looked
up, refuses the request. Matching is on the address in the From header as
delivered (case-insensitive), never on a display name.
"""
import email
import email.utils
import json
import os
import re
import subprocess
import sys

MAX_REQUEST = 8192
MAX_OUTPUT = 60000
TIMEOUT = 60

PROTECTED_FILE = os.environ.get("HERMES_MAIL_PROTECTED_SENDERS", "")

NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9 _./-]{0,63}")
ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.:-]{0,63}")
NUMBER = re.compile(r"[0-9]{1,4}")

# himalaya commands that remove mail. None is in COMMANDS today; guard() is what
# makes adding one safe. A move only counts when it lands in one of TRASH.
BY_MESSAGE = {("message", "delete"), ("message", "move")}
BULK = {("folder", "expunge"), ("folder", "purge"), ("folder", "delete")}
TRASH = {"trash", "spam", "junk", "deleted", "deleted items"}


class Protected(Exception):
    """A request would delete or trash mail from a protected sender."""

    def __init__(self, address, message_id):
        super().__init__("message %s is from %s, a protected sender"
                         % (message_id, address))


def page(value):
    return NUMBER.fullmatch(value) is not None and 1 <= int(value) <= 1000


def page_size(value):
    return NUMBER.fullmatch(value) is not None and 1 <= int(value) <= 100


def mailbox(value):
    return NAME.fullmatch(value) is not None


LISTING = {
    "valued": {
        "-m": mailbox, "--mailbox": mailbox,
        "-p": page, "--page": page,
        "-s": page_size, "--page-size": page_size,
    },
    "switches": {"-r", "--recipient", "--has-attachment", "--json"},
}
READING = {
    "valued": {"-m": mailbox, "--mailbox": mailbox},
    "switches": {"--raw", "--json"},
}
PLAIN = {"valued": {}, "switches": {"--json"}}

COMMANDS = {
    ("mailbox", "list"): (PLAIN, 0, 0),
    ("envelope", "list"): (LISTING, 0, 0),
    ("envelope", "search"): (LISTING, 0, 40),
    ("message", "read"): (READING, 1, 1),
}


def build(args, commands=COMMANDS):
    """Return the himalaya argument list for an allowed request, else raise."""
    if len(args) < 2:
        raise ValueError("not a command")
    key = (args[0], args[1])
    if key not in commands:
        raise ValueError("only read-only commands are available here: "
                         "mailbox list, envelope list, envelope search, "
                         "message read, protected-senders")
    spec, low, high = commands[key]
    out = list(key)
    positional = []
    rest = args[2:]
    i = 0
    while i < len(rest):
        token = rest[i]
        if token.startswith("-"):
            if token in spec["switches"]:
                out.append(token)
                i += 1
            elif token in spec["valued"]:
                if i + 1 >= len(rest) or not spec["valued"][token](rest[i + 1]):
                    raise ValueError("bad value for " + token)
                out += [token, rest[i + 1]]
                i += 2
            else:
                raise ValueError("option not allowed: " + token)
        else:
            if len(token) > 200 or re.search(r"[\x00-\x1f]", token):
                raise ValueError("bad argument")
            if key == ("message", "read") and not ID.fullmatch(token):
                raise ValueError("bad message id")
            positional.append(token)
            i += 1
    if not low <= len(positional) <= high:
        raise ValueError("wrong number of arguments")
    return out + positional


def load_protected(path):
    """The protected addresses, lowercased; ValueError if there is no usable list."""
    try:
        with open(path, encoding="utf-8") as handle:
            lines = [line.strip().lower() for line in handle]
    except OSError as exc:
        raise ValueError("protected-sender list unreadable: %s" % exc.strerror)
    found = frozenset(line for line in lines if line and not line.startswith("#"))
    if not found:
        raise ValueError("protected-sender list is empty")
    return found


def sender_addresses(run, mailbox_name, message_id):
    """The addresses in a message's From header, lowercased."""
    try:
        code, out, _ = run(["message", "read", message_id, "-m", mailbox_name, "--raw"])
    except (OSError, subprocess.TimeoutExpired):
        code, out = 1, ""
    if code != 0:
        raise ValueError("cannot check who message %s is from, so it is left alone"
                         % message_id)
    headers = email.message_from_string(out).get_all("From", [])
    pairs = email.utils.getaddresses([str(header) for header in headers])
    found = {address.strip().lower() for _, address in pairs if address.strip()}
    if not found:
        raise ValueError("message %s has no From address, so it is left alone"
                         % message_id)
    return found


def targets(argv):
    """The mailbox and the positional arguments of a built request."""
    mailbox_name = "INBOX"
    positional = []
    rest = argv[2:]
    i = 0
    while i < len(rest):
        if rest[i] in ("-m", "--mailbox") and i + 1 < len(rest):
            mailbox_name = rest[i + 1]
            i += 2
        elif rest[i].startswith("-"):
            i += 1
        else:
            positional.append(rest[i])
            i += 1
    return mailbox_name, positional


def guard(key, argv, run):
    """Raise unless argv, an allowed request, leaves protected senders' mail alone."""
    if key in BULK:
        raise ValueError("bulk folder cleaning is not available while "
                         "senders are protected")
    if key not in BY_MESSAGE:
        return
    mailbox_name, positional = targets(argv)
    if key == ("message", "move"):
        if not positional:
            raise ValueError("wrong number of arguments")
        destination = positional[0].lower().rsplit("/", 1)[-1]
        if destination not in TRASH:
            return
        positional = positional[1:]
    protected = load_protected(PROTECTED_FILE)
    for message_id in positional:
        for address in sender_addresses(run, mailbox_name, message_id):
            if address in protected:
                raise Protected(address, message_id)


def run_himalaya(argv):
    """Run himalaya; return (code, out, err)."""
    done = subprocess.run(
        ["himalaya"] + argv, capture_output=True, encoding="utf-8",
        errors="replace", stdin=subprocess.DEVNULL, timeout=TIMEOUT)
    return done.returncode, done.stdout, done.stderr


def handle(args, run, commands=COMMANDS):
    """Answer one request: return (code, out, err)."""
    if args == ["protected-senders"]:
        try:
            found = sorted(load_protected(PROTECTED_FILE))
        except ValueError as exc:
            return 1, "", str(exc) + "\n"
        return 0, "".join(address + "\n" for address in found), ""
    try:
        argv = build(args, commands)
        guard((argv[0], argv[1]), argv, run)
    except Protected as exc:
        return 3, "", ("refused: %s; mail from protected senders is never deleted\n"
                       % exc)
    except ValueError as exc:
        return 2, "", "refused: " + str(exc) + "\n"
    print("hermes-mail: " + " ".join(argv[:2]), file=sys.stderr)
    try:
        code, out, err = run(argv)
    except subprocess.TimeoutExpired:
        return 124, "", "himalaya timed out\n"
    except OSError as exc:
        return 127, "", "cannot run himalaya: " + str(exc) + "\n"
    if len(out) > MAX_OUTPUT:
        out = out[:MAX_OUTPUT] + "\n[output cut at %d characters]\n" % MAX_OUTPUT
    return code, out, err[:MAX_OUTPUT]


def reply(code, out="", err=""):
    sys.stdout.write(json.dumps({"code": code, "out": out, "err": err}) + "\n")
    sys.stdout.flush()


def main():
    line = sys.stdin.buffer.readline(MAX_REQUEST + 1)
    if len(line) > MAX_REQUEST or not line.endswith(b"\n"):
        reply(2, err="request too large or incomplete\n")
        return
    try:
        args = json.loads(line)
        if not isinstance(args, list) or not all(isinstance(a, str) for a in args):
            raise ValueError("not a list of strings")
    except ValueError as exc:
        reply(2, err="refused: " + str(exc) + "\n")
        return
    reply(*handle(args, run_himalaya))


if __name__ == "__main__":
    main()
