"""Mail broker for Hermes's sandbox container: it reads mail and moves it to Trash.

Runs on the host as bosko, once per connection (systemd socket activation,
Accept=yes; see hermes-mail.nix). The container holds no mail credential: it
sends one JSON line (a himalaya argument list) to the socket, and this checks
it against a short allowlist, runs himalaya with the
account's real config (the Bridge password comes from the GNOME keyring, here
and nowhere else) and sends back one JSON line {"code", "out", "err"}.

Allowed: mailbox list, envelope list, envelope search, message read,
protected-senders (answered from the list below, not by himalaya) and message
delete. Anything else, including send, reply, forward, flag changes, copy,
attachment download, folder changes, --config/--account/--backend and every
protocol-specific subcommand, is refused.

`message delete -m MAILBOX ID...` is the one write command and it never deletes
for good: it is rewritten to `himalaya message move -f MAILBOX -t Trash ID...`,
so every message stays recoverable in Trash (himalaya's own `message delete`
removes for good once a message is already there, so it is never run). -m is
required (ids belong to one mailbox), at most MAX_TRASH ids go in one call, and a
mailbox that is Trash itself is refused. So is All Mail: it is a view over the
other folders, Proton Bridge answers a move out of it with "operation not
allowed", and its ids are not valid anywhere else, so the message has to be
listed and deleted in the folder it lives in. Each message is read first: the whole
batch is refused if any message is protected, and nothing moves. What moved
(mailbox, id, From, date, subject) goes to the journal and back in the reply.

Protected addresses (the "senders" in the names): one per line in a sops secret
whose path is in $HERMES_MAIL_PROTECTED_SENDERS. Mail from or to them must never
be deleted, trashed or swept up in a bulk clean: a message is protected when a
listed address is in its From or To header, as delivered, case-insensitive,
never a display name. guard() runs on every request that gets past build() and is
keyed on the himalaya command that will run (the move, for a message delete), so
any delete or move added later is checked without any more wiring.

Exit codes, for the agent on the other side of the socket:
  2  not permitted: not an allowed command, or a malformed one (no -m, too many
     ids, a Trash or All Mail mailbox); nothing to do with the list
  3  protected: the request touches protected mail (or is a bulk clean); do not
     delete it, tell the user
  4  could not check: the list is missing or empty, or a message could not be
     read to see who it involves; the request is refused and nothing changed,
     so tell the user (the system needs attention, the mail is not necessarily
     protected)
"""
import email
import email.errors
import email.header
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

# "@" is there because Proton Bridge lists a label named after an address; the
# first character stays a letter or digit so a name is never read as an option.
NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9 _./@-]{0,63}")
ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.:-]{0,63}")
NUMBER = re.compile(r"[0-9]{1,4}")

# The one write command: `message delete` becomes a move to TRASH_FOLDER. Never
# himalaya's own delete, which removes for good from Trash. Ids per call are
# capped so that one call cannot empty a mailbox, and each one is read first, so
# the cap also keeps the check inside the service's RuntimeMaxSec.
TRASHING = ("message", "delete")
TRASH_FOLDER = "Trash"
MAX_TRASH = 25
IN_TRASH = {"trash", "deleted", "deleted items"}
# Proton Bridge's All Mail: listed like a folder, but nothing can be moved out of it.
VIRTUAL = {"all mail"}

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


def build_trash(rest):
    """The himalaya move-to-Trash argument list for `message delete -m MAILBOX ID...`."""
    folder = None
    ids = []
    i = 0
    while i < len(rest):
        token = rest[i]
        if token in ("-m", "--mailbox"):
            if i + 1 >= len(rest) or not mailbox(rest[i + 1]):
                raise ValueError("bad value for " + token)
            if folder is not None:
                raise ValueError("mailbox given twice")
            folder = rest[i + 1]
            i += 2
        elif token.startswith("-"):
            raise ValueError("option not allowed: " + token)
        else:
            if not ID.fullmatch(token):
                raise ValueError("bad message id")
            ids.append(token)
            i += 1
    if folder is None:
        raise ValueError("message delete needs -m MAILBOX: ids belong to one mailbox")
    if folder.lower().rsplit("/", 1)[-1] in IN_TRASH:
        raise ValueError("those messages are already in Trash; nothing here "
                         "deletes mail for good")
    if folder.lower().rsplit("/", 1)[-1] in VIRTUAL:
        raise ValueError("All Mail is a view over the other folders and Proton "
                         "Bridge will not move mail out of it; list the message "
                         "in the folder it lives in (Inbox, Archive, a Folders/ "
                         "one) and delete it there")
    ids = list(dict.fromkeys(ids))
    if not 1 <= len(ids) <= MAX_TRASH:
        raise ValueError("wrong number of arguments: 1 to %d message ids per call"
                         % MAX_TRASH)
    return ["message", "move", "-f", folder, "-t", TRASH_FOLDER] + ids


def build(args, commands=COMMANDS):
    """Return the himalaya argument list for an allowed request, else raise."""
    if len(args) < 2:
        raise ValueError("not a command")
    key = (args[0], args[1])
    if key == TRASHING:
        return build_trash(args[2:])
    if key not in commands:
        raise ValueError("only read-only commands and message delete (to Trash) "
                         "are available here: mailbox list, envelope list, "
                         "envelope search, message read, message delete, "
                         "protected-senders")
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


def read_message(run, mailbox_name, message_id):
    """The parsed message; CannotCheck if it cannot be read."""
    try:
        code, out, _ = run(["message", "read", message_id, "-m", mailbox_name, "--raw"])
    except (OSError, subprocess.TimeoutExpired):
        code, out = 1, ""
    if code != 0:
        raise CannotCheck("cannot read message %s in %s to see who it involves "
                          "(is that id in that mailbox? ids belong to the mailbox "
                          "they were listed in)" % (message_id, clean(mailbox_name, 64)))
    return email.message_from_string(out)


def clean(value, limit=120):
    """One printable line of at most limit characters, whatever the header held."""
    value = " ".join("".join(c if c.isprintable() else " " for c in str(value)).split())
    return value if len(value) <= limit else value[:limit - 1] + "..."


def header_text(message, name):
    """A header decoded from RFC 2047 words, or as delivered when it will not decode."""
    raw = str(message.get(name, ""))
    try:
        return str(email.header.make_header(email.header.decode_header(raw)))
    except (ValueError, LookupError, email.errors.HeaderParseError):
        return raw


def describe(mailbox_name, message_id, message):
    """The audit line for a message that is about to be moved to Trash."""
    return "%s id %s | from: %s | date: %s | subject: %s" % (
        clean(mailbox_name, 64), clean(message_id, 64),
        clean(header_text(message, "From")), clean(message.get("Date", ""), 40),
        clean(header_text(message, "Subject")))


def message_addresses(message, message_id):
    """A message's (role, address) pairs from its From and To headers, lowercased."""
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
    """The mailbox, the destination (a move only) and the message ids of a request.

    himalaya names the mailbox -m (read, delete) or -f (move) and the destination
    -t; the ids are the positional arguments.
    """
    named = {"-m": 0, "--mailbox": 0, "-f": 0, "--from": 0, "-t": 1, "--to": 1}
    found = ["INBOX", None]
    positional = []
    rest = argv[2:]
    i = 0
    while i < len(rest):
        if rest[i] in named and i + 1 < len(rest):
            found[named[rest[i]]] = rest[i + 1]
            i += 2
        elif rest[i].startswith("-"):
            i += 1
        else:
            positional.append(rest[i])
            i += 1
    return found[0], found[1], positional


def guard(key, argv, run):
    """Raise unless argv, an allowed request, leaves protected senders' mail alone.

    Returns an audit line for each message a delete or move to Trash would touch.
    """
    if key in BULK:
        raise Protected("bulk folder cleaning is not available while "
                        "addresses are protected")
    if key not in BY_MESSAGE:
        return []
    mailbox_name, destination, positional = targets(argv)
    if key == ("message", "move"):
        if destination is None:
            raise ValueError("wrong number of arguments")
        if destination.lower().rsplit("/", 1)[-1] not in TRASH:
            return []
    protected = load_protected(PROTECTED_FILE)
    audit = []
    for message_id in positional:
        message = read_message(run, mailbox_name, message_id)
        for role, address in message_addresses(message, message_id):
            if address in protected:
                raise Protected("message %s is %s %s, a protected address"
                                % (message_id, role, address))
        audit.append(describe(mailbox_name, message_id, message))
    return audit


def run_himalaya(argv):
    """Run himalaya; return (code, out, err)."""
    done = subprocess.run(
        ["himalaya"] + argv, capture_output=True, encoding="utf-8",
        errors="replace", stdin=subprocess.DEVNULL, timeout=TIMEOUT)
    return done.returncode, done.stdout, done.stderr


def unsure(lines):
    """The tail of a failed move's error: what it was meant to move."""
    return (", so these messages may or may not have moved to Trash:\n" + lines
            if lines else "\n")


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
        audit = guard((argv[0], argv[1]), argv, run)
    except Protected as exc:
        return 3, "", ("refused: %s; mail from or to protected addresses is "
                       "never deleted\n" % exc)
    except CannotCheck as exc:
        return 4, "", ("refused: %s, so nothing was changed. Tell the user; this "
                       "is not necessarily protected mail\n" % exc)
    except ValueError as exc:
        return 2, "", "refused: " + str(exc) + "\n"
    print("hermes-mail: " + " ".join(argv[:2]), file=sys.stderr)
    for line in audit:
        print("hermes-mail: to Trash: " + line, file=sys.stderr)
    lines = "".join(line + "\n" for line in audit)
    try:
        code, out, err = run(argv)
    except subprocess.TimeoutExpired:
        return 124, "", "himalaya timed out" + unsure(lines)
    except OSError as exc:
        return 127, "", "cannot run himalaya: " + str(exc) + "\n"
    if audit:
        print("hermes-mail: %s exit %d" % (" ".join(argv[:2]), code), file=sys.stderr)
        if code == 0:
            out = "moved to Trash:\n" + lines + out
        else:
            err = unsure(lines) + err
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
