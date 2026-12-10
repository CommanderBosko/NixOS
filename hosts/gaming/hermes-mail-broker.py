"""Mail broker for Hermes's sandbox container: it reads mail, moves it to Trash,
files data-broker mail into the user's own folders and sends data-broker letters.

Runs on the host as bosko, once per connection (systemd socket activation,
Accept=yes; see hermes-mail.nix). The container holds no mail credential: it
sends one JSON line (a himalaya argument list) to the socket, and this checks
it against a short allowlist, runs himalaya with the
account's real config (the Bridge password comes from the GNOME keyring, here
and nowhere else) and sends back one JSON line {"code", "out", "err"}.

Allowed: mailbox list, envelope list, envelope search, message read,
protected-senders (answered from the list below, not by himalaya), message
delete, mailbox create and message move (below), and two verbs of its own, send
and send-status (below). Anything else, including message send, reply, forward,
flag changes, copy, attachment download, any other folder change,
--config/--account/--backend and every protocol-specific subcommand, is refused.

send PATH... (1 to MAX_LETTERS) is the one way mail leaves this broker, and it
is kept to the letters the fuck_data_brokers tool writes into its outbox. Each
PATH is a container path, CONTAINER_OUTBOX/NAME.eml, read on the host from
OUTBOX without following a link, once, and what was checked is what is sent
(himalaya reads it from stdin). A letter is refused unless it has: exactly one
From, a bare address equal to the one in $HERMES_MAIL_SEND_FROM (a sops
secret); exactly one To, a bare address that is in the tool's brokers.json or
more_brokers.json under $HERMES_MAIL_BROKER_DATA; no Cc, Bcc, Reply-To, Sender
or Resent-* header; no attachment; and a req-XXXXXXXX reference in its subject
or body. One bad letter refuses the whole call. A letter whose exact bytes were
already sent is refused. At most 10 letters in any rolling 24 hours for the
first week after the first send, then HERMES_MAIL_SEND_DAILY_CAP (default 25,
never above 50); every attempt counts, delivered or not. The ledger of
attempts (HERMES_MAIL_SEND_STATE) is outside the directory the container
mounts, so it cannot be edited from there. Every attempt is journaled and
answered line by line; send-status prints the ledger's tail and the count.
The recipient list lives in the sandbox's own workspace, so a model that can
write there can change it: the cap, the fixed From, the one-recipient rule and
the req- reference are what bound a misuse, not the list.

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

`mailbox create Folders/NAME` and `message move -m MAILBOX -t Folders/NAME ID...`
are for filing data-broker correspondence. Both only touch the user's own folders:
NAME must start with "Folders/" (case-sensitive, no empty, "." or ".." parts), so
a role folder (Inbox, Sent, Trash, Spam, Drafts, Archive, All Mail) and the
Labels/ folders can neither be created nor moved into. himalaya's shared layer
has no mailbox create, so the broker runs `imap create NAME` for it; creating a
folder that exists is whatever the server answers. At most FOLDER_CAP folders are
created in any rolling 24 hours (every attempt counts, in folders.jsonl beside the
send ledger; exit 5 over it). A move takes at most MAX_FILE
ids from one mailbox (not All Mail, which Bridge will not move out of), reads each
message first and refuses the whole call, nothing moved, unless every message has
the one address in $HERMES_MAIL_SEND_FROM in its From or To header, as delivered,
case-insensitive: the letters it sent (their Sent copies) and the replies to
them, never anyone's personal mail. The protected-address check applies as well.
Nothing is deleted: a moved message is in the other folder, in the same account.
The journal gets one line per folder created and per message moved.

Protected addresses (the "senders" in the names): one per line in a sops secret
whose path is in $HERMES_MAIL_PROTECTED_SENDERS. Mail from or to them must never
be deleted, trashed or swept up in a bulk clean: a message is protected when a
listed address is in its From or To header, as delivered, case-insensitive,
never a display name. guard() runs on every request that gets past build() and is
keyed on the himalaya command that will run (the move, for a message delete), so
any delete or move added later is checked without any more wiring.

Exit codes, for the agent on the other side of the socket:
  2  not permitted: not an allowed command, or a malformed one (no -m, too many
     ids, a Trash or All Mail mailbox, a folder outside Folders/, a message that
     is not data-broker mail); nothing to do with the list
  3  protected: the request touches protected mail (or is a bulk clean); do not
     delete it, tell the user
  4  could not check: the list is missing or empty, or a message could not be
     read to see who it involves; the request is refused and nothing changed,
     so tell the user (the system needs attention, the mail is not necessarily
     protected)
  5  over a daily limit (letters sent, or folders created): nothing was sent or
     made; wait, or tell the user
"""
import contextlib
import email
import email.errors
import email.header
import email.utils
import fcntl
import hashlib
import json
import os
import re
import stat
import subprocess
import sys
import time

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
# The two folder verbs: file mail into, or make, one of the user's own folders.
# himalaya's shared layer has no mailbox create, so that one runs `imap create`.
FILING = ("message", "move")
CREATING = ("mailbox", "create")
CREATED = ("imap", "create")
FOLDERS = "Folders/"
MAX_FILE = 25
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


def user_folder(value):
    """True for Folders/NAME[/NAME...], the user's own folders and nothing else."""
    if not mailbox(value) or not value.startswith(FOLDERS):
        return False
    return all(part and part.strip() == part and part not in (".", "..")
               for part in value[len(FOLDERS):].split("/"))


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


def build_move(rest):
    """The himalaya move argument list for `message move -m MAILBOX -t Folders/NAME ID...`."""
    source = destination = None
    ids = []
    i = 0
    while i < len(rest):
        token = rest[i]
        if token in ("-m", "--mailbox", "-t", "--to"):
            if i + 1 >= len(rest) or not mailbox(rest[i + 1]):
                raise ValueError("bad value for " + token)
            if token in ("-m", "--mailbox"):
                if source is not None:
                    raise ValueError("mailbox given twice")
                source = rest[i + 1]
            else:
                if destination is not None:
                    raise ValueError("destination given twice")
                destination = rest[i + 1]
            i += 2
        elif token.startswith("-"):
            raise ValueError("option not allowed: " + token)
        else:
            if not ID.fullmatch(token):
                raise ValueError("bad message id")
            ids.append(token)
            i += 1
    if source is None:
        raise ValueError("message move needs -m MAILBOX: ids belong to one mailbox")
    if destination is None or not user_folder(destination):
        raise ValueError("message move needs -t Folders/NAME: mail can only be filed "
                         "into one of the user's own folders (message delete is the "
                         "way to Trash; Inbox, Sent, Archive and the other role "
                         "folders and the Labels/ folders are not available)")
    if source.lower().rsplit("/", 1)[-1] in VIRTUAL:
        raise ValueError("All Mail is a view over the other folders and Proton "
                         "Bridge will not move mail out of it; list the message "
                         "in the folder it lives in (Inbox, Archive, Sent, a "
                         "Folders/ one) and move it from there")
    ids = list(dict.fromkeys(ids))
    if not 1 <= len(ids) <= MAX_FILE:
        raise ValueError("wrong number of arguments: 1 to %d message ids per call"
                         % MAX_FILE)
    return ["message", "move", "-f", source, "-t", destination] + ids


def build_create(rest):
    """The himalaya argument list for `mailbox create Folders/NAME`."""
    if len(rest) != 1 or not user_folder(rest[0]):
        raise ValueError("mailbox create takes exactly one name, Folders/NAME: only "
                         "the user's own folders can be created (no role folder, no "
                         "Labels/, no empty, . or .. part)")
    return list(CREATED) + [rest[0]]


# The write commands, each with its own parser. A command table passed to build()
# wins over these, so a test can put a raw command in front of guard().
WRITES = {TRASHING: build_trash, FILING: build_move, CREATING: build_create}


def build(args, commands=COMMANDS):
    """Return the himalaya argument list for an allowed request, else raise."""
    if len(args) < 2:
        raise ValueError("not a command")
    key = (args[0], args[1])
    if key not in commands:
        if key in WRITES:
            return WRITES[key](args[2:])
        raise ValueError("only read-only commands, message delete (to Trash), "
                         "mailbox create and message move (into your own "
                         "Folders/) are available here: mailbox list, envelope "
                         "list, envelope search, message read, message delete, "
                         "message move, mailbox create, protected-senders, send, "
                         "send-status")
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

    Returns an audit line for each message a delete, a move to Trash or a move into
    a Folders/ folder would touch. A move into Folders/ is also refused unless every
    message is from or to the one address this broker sends as (data-broker mail).
    """
    if key in BULK:
        raise Protected("bulk folder cleaning is not available while "
                        "addresses are protected")
    if key == CREATED:
        return [argv[2]]
    if key not in BY_MESSAGE:
        return []
    mailbox_name, destination, positional = targets(argv)
    filing = False
    if key == FILING:
        if destination is None:
            raise ValueError("wrong number of arguments")
        filing = user_folder(destination)
        if not filing and destination.lower().rsplit("/", 1)[-1] not in TRASH:
            return []
    protected = load_protected(PROTECTED_FILE)
    sender = load_sender() if filing else None
    audit = []
    for message_id in positional:
        message = read_message(run, mailbox_name, message_id)
        found = message_addresses(message, message_id)
        for role, address in found:
            if address in protected:
                raise Protected("message %s is %s %s, a protected address"
                                % (message_id, role, address))
        if filing and sender not in {address for _, address in found}:
            raise ValueError("message %s is not from or to the data-broker "
                             "address, so it is not data-broker mail and is "
                             "not filed; nothing was moved" % message_id)
        audit.append(describe(mailbox_name, message_id, message))
    return audit


class OverCap(Exception):
    """A send would go past the daily limit, so none of it is sent."""


# Sending: see the docstring. Every setting comes from the unit's environment.
# Making folders is capped too: a rolling 24 hours, in its own ledger and lock next
# to the letters' (outside the container mount), so a runaway can clutter the
# mailbox with at most FOLDER_CAP empty folders a day.
LEDGER = "ledger.jsonl"
FOLDER_LEDGER = "folders.jsonl"
FOLDER_LOCK = "folders.lock"
FOLDER_CAP = 2
SEND = "send"
SEND_STATUS = "send-status"
MAX_LETTERS = 10
MAX_LETTER = 65536
SEND_BUDGET = 45   # seconds into a call after which no new letter is started
SEND_TIMEOUT = 30  # seconds one himalaya send may take
DAY = 86400
FIRST_WEEK = 7 * DAY
FIRST_WEEK_CAP = 10
CAP_CEILING = 50
BARRED = ("Cc", "Bcc", "Reply-To", "Sender", "Resent-From", "Resent-To",
          "Resent-Cc", "Resent-Bcc")
LETTER = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,100}\.eml")
ADDRESS = re.compile(r"[A-Za-z0-9._%+'-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+")
REFERENCE = re.compile(r"req-[0-9a-f]{8}")
try:
    STEADY_CAP = int(os.environ.get("HERMES_MAIL_SEND_DAILY_CAP", "25"))
except ValueError:
    STEADY_CAP = 25
SEND_FROM_FILE = os.environ.get("HERMES_MAIL_SEND_FROM", "")
WORKSPACE = os.environ.get("HERMES_MAIL_WORKSPACE", "")
OUTBOX = os.environ.get("HERMES_MAIL_OUTBOX", "")
CONTAINER_OUTBOX = os.environ.get("HERMES_MAIL_CONTAINER_OUTBOX",
                                  "/workspace/FDB_HOME/outbox")
BROKER_DATA = os.environ.get("HERMES_MAIL_BROKER_DATA", "")
SEND_STATE = os.environ.get("HERMES_MAIL_SEND_STATE", "")
clock = time.time


def load_sender():
    """The one address letters may be sent from, lowercased; CannotCheck if unusable."""
    try:
        with open(SEND_FROM_FILE, encoding="utf-8") as handle:
            lines = [line.strip().lower() for line in handle]
    except (OSError, ValueError) as exc:
        raise CannotCheck("the sending-address file is unreadable (%s)"
                          % (getattr(exc, "strerror", None) or "bad encoding"))
    found = [line for line in lines if line and not line.startswith("#")]
    if len(found) != 1 or not ADDRESS.fullmatch(found[0]):
        raise CannotCheck("the sending-address file must hold exactly one address")
    return found[0]


def load_recipients():
    """Every broker address in the tool's two lists, lowercased; CannotCheck if none."""
    found = set()
    if not BROKER_DATA:
        raise CannotCheck("no broker list is configured")
    try:
        for name in ("brokers.json", "more_brokers.json"):
            with open(os.path.join(BROKER_DATA, name), encoding="utf-8") as handle:
                entries = json.load(handle).get("brokers", [])
            if isinstance(entries, dict):
                entries = entries.values()
            for entry in entries:
                address = entry.get("email") if isinstance(entry, dict) else None
                if isinstance(address, str) and ADDRESS.fullmatch(address.strip()):
                    found.add(address.strip().lower())
    except (OSError, ValueError, AttributeError) as exc:
        raise CannotCheck("the broker list is unreadable (%s)"
                          % (getattr(exc, "strerror", None) or "bad data"))
    if not found:
        raise CannotCheck("the broker list holds no addresses")
    return frozenset(found)


def read_letter(name):
    """The bytes of one outbox file, read once and never through a link."""
    if not WORKSPACE or not OUTBOX or not SEND_STATE:
        raise CannotCheck("sending is not configured")
    root = os.path.realpath(WORKSPACE)
    folder = os.path.realpath(OUTBOX)
    if not folder.startswith(root + os.sep):
        raise CannotCheck("the outbox is not inside the workspace")
    try:
        fd = os.open(os.path.join(folder, name),
                     os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError as exc:
        raise ValueError("cannot read %s (%s)" % (name, exc.strerror or "error"))
    with os.fdopen(fd, "rb") as handle:
        if not stat.S_ISREG(os.fstat(handle.fileno()).st_mode):
            raise ValueError("%s is not a regular file" % name)
        raw = handle.read(MAX_LETTER + 1)
    if len(raw) > MAX_LETTER:
        raise ValueError("%s is larger than %d bytes" % (name, MAX_LETTER))
    return raw


def one_address(message, header, name):
    """The bare address in a header that must hold that and nothing else."""
    values = message.get_all(header, [])
    if len(values) != 1:
        raise ValueError("%s needs exactly one %s header" % (name, header))
    value = " ".join(str(values[0]).split())
    if not ADDRESS.fullmatch(value):
        raise ValueError("%s: the %s header must be one plain address, with no "
                         "name or brackets" % (name, header))
    return value.lower()


def check_letter(arg, sender, recipients):
    """The checked letter for one container path; ValueError says what is wrong."""
    directory, _, name = arg.rpartition("/")
    if directory != CONTAINER_OUTBOX.rstrip("/") or not LETTER.fullmatch(name):
        raise ValueError("send takes files named %s/NAME.eml and nothing else"
                         % CONTAINER_OUTBOX.rstrip("/"))
    raw = read_letter(name)
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        raise ValueError("%s is not UTF-8 text" % name)
    message = email.message_from_string(text)
    for header in BARRED:
        if message.get_all(header):
            raise ValueError("%s has a %s header; a letter has one From, one To "
                             "and nothing else addressed" % (name, header))
    if one_address(message, "From", name) != sender:
        raise ValueError("%s is not from the address this broker sends as" % name)
    recipient = one_address(message, "To", name)
    if recipient not in recipients:
        raise ValueError("%s: %s is not in the data-broker list" % (name, recipient))
    if (message.is_multipart() or message.get_content_maintype() != "text"
            or message.get("Content-Disposition")):
        raise ValueError("%s has an attachment or is not plain text" % name)
    subject = header_text(message, "Subject")
    reference = REFERENCE.search(subject + "\n" + str(message.get_payload()))
    if reference is None:
        raise ValueError("%s has no req- reference in its subject or body" % name)
    return {"name": name, "to": recipient, "ref": reference.group(0),
            "sha": hashlib.sha256(raw).hexdigest(), "text": text}


def read_ledger(name=LEDGER):
    """A ledger (one JSON object per line); CannotCheck if it cannot be read."""
    if not SEND_STATE:
        raise CannotCheck("no send ledger is configured")
    found = []
    try:
        with open(os.path.join(SEND_STATE, name), encoding="utf-8") as handle:
            for line in handle:
                try:
                    entry = json.loads(line)
                except ValueError:
                    continue
                if isinstance(entry, dict) and isinstance(entry.get("ts"), int):
                    found.append(entry)
    except FileNotFoundError:
        return []
    except (OSError, ValueError) as exc:
        raise CannotCheck("the send ledger is unreadable (%s)"
                          % (getattr(exc, "strerror", None) or "bad encoding"))
    return found


def write_ledger(entry, name=LEDGER):
    """Append one entry and force it to disk before anything depends on it."""
    fd = os.open(os.path.join(SEND_STATE, name),
                 os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
    with os.fdopen(fd, "a", encoding="utf-8") as handle:
        handle.write(json.dumps(entry, sort_keys=True) + "\n")
        handle.flush()
        os.fsync(handle.fileno())


@contextlib.contextmanager
def send_lock(name="lock", what="send"):
    """One send (or folder creation) at a time, so two calls cannot both pass the cap."""
    os.makedirs(SEND_STATE, mode=0o700, exist_ok=True)
    fd = os.open(os.path.join(SEND_STATE, name), os.O_WRONLY | os.O_CREAT, 0o600)
    try:
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            raise ValueError("another %s is running; try again in a minute" % what)
        yield
    finally:
        os.close(fd)


def daily_cap(started, now):
    """Letters per rolling 24 hours: FIRST_WEEK_CAP for a week after the first send."""
    if now - started < FIRST_WEEK:
        return FIRST_WEEK_CAP
    return max(1, min(STEADY_CAP, CAP_CEILING))


def used_today(entries, now):
    return sum(1 for entry in entries
               if entry.get("what") == "attempt" and entry["ts"] > now - DAY)


def reserve_folder(folder):
    """Count one folder creation against the daily cap before it is attempted.

    Every attempt counts, made or not, like a letter. OverCap when the cap is
    used up; CannotCheck when the ledger cannot be read or is not configured.
    """
    if not SEND_STATE:
        raise CannotCheck("no send ledger is configured")
    try:
        with send_lock(FOLDER_LOCK, "folder creation"):
            entries = read_ledger(FOLDER_LEDGER)
            now = int(clock())
            used = used_today(entries, now)
            if used >= FOLDER_CAP:
                raise OverCap("%d of %d folders created in the last 24 hours; no "
                              "folder was created" % (used, FOLDER_CAP))
            write_ledger({"name": folder, "ts": now, "what": "attempt"}, FOLDER_LEDGER)
    except OSError as exc:
        raise CannotCheck("the folder ledger cannot be used (%s)"
                          % (exc.strerror or "error"))


def stamp(seconds):
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(seconds))


def send(args, run):
    """Send the checked letters named by args; return (code, out, err)."""
    names = list(dict.fromkeys(args))
    if not 1 <= len(names) <= MAX_LETTERS:
        raise ValueError("send takes 1 to %d letters, each %s/NAME.eml"
                         % (MAX_LETTERS, CONTAINER_OUTBOX.rstrip("/")))
    sender = load_sender()
    recipients = load_recipients()
    letters = [check_letter(name, sender, recipients) for name in names]
    if len({letter["sha"] for letter in letters}) != len(letters):
        raise ValueError("two of these letters are the same message")
    started = int(clock())
    out, err, code = [], "", 0
    with send_lock():
        entries = read_ledger()
        now = int(clock())
        done = {entry.get("sha") for entry in entries if entry.get("what") == "sent"}
        for letter in letters:
            if letter["sha"] in done:
                raise ValueError("%s was already sent" % letter["name"])
        limit = daily_cap(min([entry["ts"] for entry in entries] or [now]), now)
        used = used_today(entries, now)
        if used + len(letters) > limit:
            raise OverCap("%d of %d letters used in the last 24 hours and %d more "
                          "asked for; nothing was sent" % (used, limit, len(letters)))
        for index, letter in enumerate(letters):
            if clock() - started > SEND_BUDGET:
                err = "time budget used up: not attempted: " + ", ".join(
                    item["name"] for item in letters[index:]) + "\n"
                code = 1
                break
            record = {"name": letter["name"], "to": letter["to"],
                      "ref": letter["ref"], "sha": letter["sha"]}
            write_ledger(dict(record, ts=int(clock()), what="attempt"))
            try:
                result, _, problem = run(["message", "send", "--no-save"], letter["text"])
            except subprocess.TimeoutExpired:
                result, problem = 124, "himalaya timed out"
            except OSError as exc:
                result, problem = 127, "cannot run himalaya: " + str(exc)
            outcome = "sent" if result == 0 else "failed"
            write_ledger(dict(record, ts=int(clock()), what=outcome, code=result))
            line = "%s: %s | to: %s | ref: %s" % (
                outcome, clean(letter["name"], 64), letter["to"], letter["ref"])
            print("hermes-mail: send " + line, file=sys.stderr)
            if result == 0:
                out.append(line + "\n")
                continue
            code = 1
            reason = clean(problem.strip().splitlines()[-1] if problem.strip() else "")
            err = ("%s (%s), so this letter may or may not have been delivered; "
                   "not attempted: %s\n" % (
                       line, reason or "no reason given",
                       ", ".join(item["name"] for item in letters[index + 1:]) or "none"))
            break
        used = used_today(read_ledger(), int(clock()))
    out.append("%d of %d letters used in the last 24 hours\n" % (used, limit))
    return code, "".join(out), err


def send_status():
    """The ledger's tail and the count against the limit, for the agent to read."""
    entries = read_ledger()
    now = int(clock())
    limit = daily_cap(min([entry["ts"] for entry in entries] or [now]), now)
    lines = ["%d of %d letters used in the last 24 hours\n" % (used_today(entries, now), limit)]
    if not entries:
        lines.append("nothing has been sent yet\n")
    for entry in entries[-20:]:
        lines.append("%s %s | %s | to: %s | ref: %s\n" % (
            stamp(entry["ts"]), clean(entry.get("what", "?"), 12),
            clean(entry.get("name", "?"), 64), clean(entry.get("to", "?"), 80),
            clean(entry.get("ref", "?"), 20)))
    return 0, "".join(lines), ""


def run_himalaya(argv, input_text=None):
    """Run himalaya; return (code, out, err). input_text goes to its stdin."""
    done = subprocess.run(
        ["himalaya"] + argv, capture_output=True, encoding="utf-8",
        errors="replace", input=input_text,
        stdin=None if input_text is not None else subprocess.DEVNULL,
        timeout=TIMEOUT if input_text is None else SEND_TIMEOUT)
    return done.returncode, done.stdout, done.stderr


def unsure(lines, done):
    """The tail of a failed write's error: what it was meant to do."""
    if not lines:
        return "\n"
    if done == "created":
        return ", so this folder may or may not have been created:\n" + lines
    return ", so these messages may or may not have moved %s:\n" % done + lines


def journal_tag(argv):
    """What a checked write did, for the journal and the reply: "created" for a
    folder, "to Trash" or "to Folders/NAME" for a move."""
    return "created" if tuple(argv[:2]) == CREATED else "to " + str(targets(argv)[1])


def handle(args, run, commands=COMMANDS):
    """Answer one request: return (code, out, err)."""
    if args == ["protected-senders"]:
        try:
            found = sorted(load_protected(PROTECTED_FILE))
        except CannotCheck as exc:
            return 4, "", "cannot list: " + str(exc) + "\n"
        return 0, "".join(address + "\n" for address in found), ""
    if args[:1] in ([SEND], [SEND_STATUS]):
        try:
            if args[0] == SEND:
                return send(args[1:], run)
            if len(args) > 1:
                raise ValueError("send-status takes no arguments")
            return send_status()
        except OverCap as exc:
            return 5, "", "refused: daily limit: %s\n" % exc
        except CannotCheck as exc:
            return 4, "", ("refused: %s, so nothing was sent. Tell the user; the "
                           "letters are not necessarily wrong\n" % exc)
        except ValueError as exc:
            return 2, "", "refused: " + str(exc) + "\n"
    try:
        argv = build(args, commands)
        audit = guard((argv[0], argv[1]), argv, run)
        if tuple(argv[:2]) == CREATED:
            reserve_folder(argv[2])
    except OverCap as exc:
        return 5, "", "refused: daily limit: %s\n" % exc
    except Protected as exc:
        return 3, "", ("refused: %s; mail from or to protected addresses is "
                       "never deleted\n" % exc)
    except CannotCheck as exc:
        return 4, "", ("refused: %s, so nothing was changed. Tell the user; this "
                       "is not necessarily protected mail\n" % exc)
    except ValueError as exc:
        return 2, "", "refused: " + str(exc) + "\n"
    shown = "mailbox create" if tuple(argv[:2]) == CREATED else " ".join(argv[:2])
    done = journal_tag(argv) if audit else ""
    print("hermes-mail: " + shown, file=sys.stderr)
    for line in audit:
        print("hermes-mail: %s: %s" % (done, line), file=sys.stderr)
    lines = "".join(line + "\n" for line in audit)
    try:
        code, out, err = run(argv)
    except subprocess.TimeoutExpired:
        return 124, "", "himalaya timed out" + unsure(lines, done)
    except OSError as exc:
        return 127, "", "cannot run himalaya: " + str(exc) + "\n"
    if audit:
        print("hermes-mail: %s exit %d" % (shown, code), file=sys.stderr)
        if code == 0:
            out = ("created:\n" if done == "created" else "moved %s:\n" % done) + lines + out
        else:
            err = unsure(lines, done) + err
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
