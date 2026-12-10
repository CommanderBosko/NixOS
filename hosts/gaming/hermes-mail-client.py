"""himalaya, as seen from Hermes's sandbox container.

Not the real himalaya: it hands its arguments to the host's mail broker (it reads,
moves to Trash, files data-broker mail into Folders/ and sends data-broker
letters; nothing else) over a unix socket (hosts/gaming/hermes-mail.nix) and
prints what comes back. The container has no
mail credential, only this socket.
"""
import json
import socket
import sys

SOCKET = "/run/hermes-mail/mail.sock"


def main():
    args = sys.argv[1:]
    if not args:
        sys.stderr.write(
            "himalaya (read, move to Trash, file broker mail, send broker letters): mailbox list | envelope list "
            "| envelope search QUERY... | message read ID | message delete -m MAILBOX ID... "
            "| mailbox create Folders/NAME | message move -m MAILBOX -t Folders/NAME ID... "
            "| protected-senders | send /workspace/FDB_HOME/outbox/NAME.eml... | send-status  "
            "(options: -m MAILBOX, -p PAGE, -s PAGE_SIZE, --json)\n")
        return 2
    conn = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    conn.settimeout(90)
    try:
        conn.connect(SOCKET)
        conn.sendall((json.dumps(args) + "\n").encode())
        conn.shutdown(socket.SHUT_WR)
        data = b""
        while True:
            chunk = conn.recv(65536)
            if not chunk:
                break
            data += chunk
        # The reply is the last line; anything ahead of it is stray log output.
        lines = data.decode().strip().splitlines()
        if not lines:
            raise ValueError("empty reply")
        answer = json.loads(lines[-1])
    except (OSError, ValueError) as exc:
        sys.stderr.write("mail broker not reachable: %s\n" % exc)
        return 1
    finally:
        conn.close()
    sys.stdout.write(answer["out"])
    sys.stderr.write(answer["err"])
    return answer["code"]


sys.exit(main())
