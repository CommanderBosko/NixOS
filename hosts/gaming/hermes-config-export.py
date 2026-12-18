"""Copy Hermes's live config.yaml for the sandbox, with secret-looking values blanked.

Usage: hermes-config-export SOURCE DEST

The sandbox mounts DEST's directory read-only (hermes-sandbox-visibility.nix), so
Hermes can read its own settings. The mount is a directory and DEST is replaced
by rename, so a rewrite of the copy never leaves the mount pointing at a dead file.

Line-based on purpose: no YAML parser, nothing to fail on a syntax it doesn't know,
and the output keeps the source's layout and comments. Two rules, both fail-closed
(an over-redacted value costs a question, a leaked one costs a credential):

  * a "key: value" line whose key looks like a credential (token, secret, password,
    api key, authorization, bearer, credential, private key) keeps the key and loses
    the value, unless the value is null, a boolean, a number or an empty list/map;
  * a KEY=value pair whose name looks like a credential (inside a command string,
    say) keeps the name and loses the value.

Names of environment variables (docker_forward_env) are not values and stay.
"""

import os
import re
import sys
import tempfile
import time

CREDENTIAL = (
    r"(?:token|secret|passw|api[_-]?key|authorization|bearer|credential|private[_-]?key)"
)
# "  - key: value" or "  key: value"; group 3 is the value.
KEY_VALUE = re.compile(r"^(\s*(?:-\s+)?)([^\s:#][^:#]*?)(\s*:\s+)(\S.*)$")
# A value that carries no secret: null, a boolean, a number, an empty collection.
HARMLESS = re.compile(r"^(?:null|~|true|false|-?\d+(?:\.\d+)?|\[\]|\{\})\s*(?:#.*)?$", re.I)
ENV_PAIR = re.compile(r"\b([A-Za-z0-9_]*" + CREDENTIAL + r"[A-Za-z0-9_]*)=([^\s'\"]+)", re.I)

REDACTED = "<redacted>"


def redact_line(line: str) -> str:
    match = KEY_VALUE.match(line)
    if match:
        indent, key, sep, value = match.groups()
        if re.search(CREDENTIAL, key, re.I) and not HARMLESS.match(value.strip().strip("'\"")):
            line = f"{indent}{key}{sep}{REDACTED}"
    return ENV_PAIR.sub(lambda m: f"{m.group(1)}={REDACTED}", line)


def redact(text: str) -> str:
    return "\n".join(redact_line(line) for line in text.split("\n"))


def export(source: str, dest: str) -> int:
    try:
        with open(source, encoding="utf-8") as handle:
            text = handle.read()
    except FileNotFoundError:
        print(f"hermes-config-export: {source} does not exist yet, nothing to copy", file=sys.stderr)
        return 0
    stamp = time.strftime("%Y-%m-%dT%H:%MZ", time.gmtime())
    header = (
        f"# Read-only copy of Hermes's live config.yaml, refreshed {stamp}.\n"
        f"# Values that look like credentials are replaced with {REDACTED}.\n"
        "# Edits here change nothing: the host owns the real file.\n"
    )
    directory = os.path.dirname(dest)
    fd, tmp = tempfile.mkstemp(dir=directory, prefix=".config-export-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(header + redact(text))
        os.chmod(tmp, 0o644)
        os.replace(tmp, dest)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise
    return 0


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print("usage: hermes-config-export SOURCE DEST", file=sys.stderr)
        return 2
    return export(argv[1], argv[2])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
