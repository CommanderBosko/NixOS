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

Protected addresses (the "senders" in the names): one per line in a sops secret
whose path is in $HERMES_MAIL_PROTECTED_SENDERS. Mail from or to them must never
be deleted, trashed or swept up in a bulk clean: a message is protected when a
listed address is in its From or To header, as delivered, case-insensitive,
never a display name. Nothing here can delete today, but guard() runs on every
request that gets past build() and is keyed on the himalaya command, so a
delete or move added to COMMANDS later is checked without any more wiring.

Exit codes, for the agent on the other side of the socket:
  2  not permitted: not a read-only command (nothing to do with the list)
  3  protected: the request touches protected mail (or is a bulk clean); do not
     delete it, tell the user
  4  could not check: the list is missing or empty, or a message could not be
     read to see who it involves; the request is refused and nothing changed,
     so tell the user (the system needs attention, the mail is not necessarily
     protected)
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
# The headers that decide whether a message is protected, and how to say so.
HEADERS = (("From", "sent by"), ("To", "addressed to"))


class Protected(Exception):
    """A request would delete or trash mail from or to a protected address."""


class CannotCheck(Exception):
    """A request that could delete mail could not be checked, so it is refused."""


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
    """The protected addresses, lowercased; CannotCheck if there is no usable list."""
    try:
        with open(path, encoding="utf-8") as handle:
            lines = [line.strip().lower() for line in handle]
    except (OSError, ValueError) as exc:
        raise CannotCheck("the protected-address list is unreadable (%s)"
                          % (getattr(exc, "strerror", None) or "bad encoding"))
    found = frozenset(line for line in lines if line and not line.startswith("#"))
    if not found:
        raise CannotCheck("the protected-address list is empty")
    return found


def message_addresses(run, mailbox_name, message_id):
    """A message's (role, address) pairs from its From and To headers, lowercased."""
    try:
        code, out, _ = run(["message", "read", message_id, "-m", mailbox_name, "--raw"])
    except (OSError, subprocess.TimeoutExpired):
        code, out = 1, ""
    if code != 0:
        raise CannotCheck("cannot read message %s to see who it involves" % message_id)
    message = email.message_from_string(out)
    found = []
    for header, role in HEADERS:
        values = [str(value) for value in message.get_all(header, [])]
        for _, address in email.utils.getaddresses(values):
            if address.strip():
                found.append((role, address.strip().lower()))
    if not any(role == HEADERS[0][1] for role, _ in found):
        raise CannotCheck("message %s has no From address to check" % message_id)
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
        raise Protected("bulk folder cleaning is not available while "
                        "addresses are protected")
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
        for role, address in message_addresses(run, mailbox_name, message_id):
            if address in protected:
                raise Protected("message %s is %s %s, a protected address"
                                % (message_id, role, address))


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
        except CannotCheck as exc:
            return 4, "", "cannot list: " + str(exc) + "\n"
        return 0, "".join(address + "\n" for address in found), ""
    try:
        argv = build(args, commands)
        guard((argv[0], argv[1]), argv, run)
    except Protected as exc:
        return 3, "", ("refused: %s; mail from or to protected addresses is "
                       "never deleted\n" % exc)
    except CannotCheck as exc:
        return 4, "", ("refused: %s, so nothing was changed. Tell the user; this "
                       "is not necessarily protected mail\n" % exc)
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
