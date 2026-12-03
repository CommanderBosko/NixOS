"""Read-only mail broker for Hermes's sandbox container.

Runs on the host as bosko, once per connection (systemd socket activation,
Accept=yes; see hermes-mail.nix). The container holds no mail credential: it
sends one JSON line (a himalaya argument list) to the socket, and this checks
it against a short allowlist of read-only commands, runs himalaya with the
account's real config (the Bridge password comes from the GNOME keyring, here
and nowhere else) and sends back one JSON line {"code", "out", "err"}.

Allowed: mailbox list, envelope list, envelope search, message read. Anything
else, including send, flag changes, --config/--account/--backend and every
protocol-specific subcommand, is refused.
"""
import json
import re
import subprocess
import sys

MAX_REQUEST = 8192
MAX_OUTPUT = 60000
TIMEOUT = 60

NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9 _./-]{0,63}")
ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.:-]{0,63}")
NUMBER = re.compile(r"[0-9]{1,4}")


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


def build(args):
    """Return the himalaya argument list for an allowed request, else raise."""
    if len(args) < 2:
        raise ValueError("not a command")
    key = (args[0], args[1])
    if key not in COMMANDS:
        raise ValueError("only read-only commands are available here: "
                         "mailbox list, envelope list, envelope search, message read")
    spec, low, high = COMMANDS[key]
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
        argv = build(args)
    except ValueError as exc:
        reply(2, err="refused: " + str(exc) + "\n")
        return
    print("hermes-mail: " + " ".join(argv[:2]), file=sys.stderr)
    try:
        done = subprocess.run(
            ["himalaya"] + argv, capture_output=True, encoding="utf-8",
            errors="replace", stdin=subprocess.DEVNULL, timeout=TIMEOUT)
    except subprocess.TimeoutExpired:
        reply(124, err="himalaya timed out\n")
        return
    except OSError as exc:
        reply(127, err="cannot run himalaya: " + str(exc) + "\n")
        return
    out = done.stdout
    if len(out) > MAX_OUTPUT:
        out = out[:MAX_OUTPUT] + "\n[output cut at %d characters]\n" % MAX_OUTPUT
    reply(done.returncode, out, done.stderr[:MAX_OUTPUT])


main()
