"""Tests for hermes-mail-broker.py.

Run: python3 hosts/gaming/hermes-mail-broker.test.py

The broker is read-only in production, so the delete/move cases give it a
command table with write commands added (WRITE_COMMANDS) and a fake himalaya
(FakeMail) holding a few messages. Addresses here are fixtures, not real ones.
"""
import contextlib
import importlib.util
import io
import pathlib
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True  # keep __pycache__ out of the repo tree
HERE = pathlib.Path(__file__).resolve().parent
SPEC = importlib.util.spec_from_file_location("broker", HERE / "hermes-mail-broker.py")
assert SPEC is not None and SPEC.loader is not None
broker = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(broker)

PROTECTED = ["ann@example.test", "bob@example.test", "cy@example.test", "di@example.test"]
WRITING = {"valued": {"-m": broker.mailbox}, "switches": set()}
WRITE_COMMANDS = dict(broker.COMMANDS)
WRITE_COMMANDS[("message", "delete")] = (WRITING, 1, 20)
WRITE_COMMANDS[("message", "move")] = (WRITING, 2, 21)
WRITE_COMMANDS[("folder", "expunge")] = (WRITING, 0, 0)


class FakeMail:
    """A stand-in for himalaya: messages maps (mailbox, id) to a From header,
    or to a (From, To) pair."""

    def __init__(self, messages):
        self.messages = dict(messages)
        self.fail_reads = False

    def __call__(self, argv):
        key = (argv[0], argv[1])
        mailbox_name, positional = broker.targets(argv)
        if key == ("message", "read"):
            if self.fail_reads or (mailbox_name, positional[0]) not in self.messages:
                return 1, "", "no such message\n"
            sender = self.messages[(mailbox_name, positional[0])]
            if isinstance(sender, tuple):
                sender, to = sender
            else:
                to = "someone@example.test"
            return 0, "From: %s\nTo: %s\nSubject: hi\n\nbody\n" % (sender, to), ""
        if key == ("message", "delete"):
            for message_id in positional:
                self.messages.pop((mailbox_name, message_id), None)
        if key == ("message", "move"):
            for message_id in positional[1:]:
                self.messages.pop((mailbox_name, message_id), None)
        if key == ("folder", "expunge"):
            self.messages.clear()
        return 0, "ok\n", ""


class BrokerTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.list_path = pathlib.Path(folder.name) / "protected"
        self.list_path.write_text("# family\n" + "\n".join(PROTECTED).upper() + "\n\n")
        setattr(broker, "PROTECTED_FILE", str(self.list_path))

    def ask(self, args, mail, commands=WRITE_COMMANDS):
        with contextlib.redirect_stderr(io.StringIO()):
            return broker.handle(args, mail, commands)

    def test_list_parsing(self):
        self.assertEqual(broker.load_protected(str(self.list_path)), frozenset(PROTECTED))

    def test_missing_or_empty_list_fails_closed(self):
        self.list_path.write_text("# nothing\n\n")
        with self.assertRaises(broker.CannotCheck):
            broker.load_protected(str(self.list_path))
        setattr(broker, "PROTECTED_FILE", str(self.list_path) + ".gone")
        mail = FakeMail({("INBOX", "1"): "someone@example.test"})
        code, _, err = self.ask(["message", "delete", "1"], mail)
        self.assertEqual(code, 4)
        self.assertIn("unreadable", err)
        self.assertIn(("INBOX", "1"), mail.messages)

    def test_every_protected_sender_is_refused_and_kept(self):
        for address in PROTECTED:
            mail = FakeMail({("INBOX", "7"): "Some Name <%s>" % address.title()})
            code, _, err = self.ask(["message", "delete", "7"], mail)
            self.assertEqual(code, 3, address)
            self.assertIn(address, err)
            self.assertIn(("INBOX", "7"), mail.messages)

    def test_mail_to_a_protected_address_is_refused_and_kept(self):
        for address in PROTECTED:
            to = "Deals <deals@example.test>, Family <%s>" % address.upper()
            mail = FakeMail({("INBOX", "7"): ("me@example.test", to)})
            code, _, err = self.ask(["message", "delete", "7"], mail)
            self.assertEqual(code, 3, address)
            self.assertIn(address, err)
            self.assertIn("addressed to", err)
            self.assertIn(("INBOX", "7"), mail.messages)

    def test_to_display_name_is_not_the_recipient(self):
        spoof = FakeMail({("INBOX", "1"): (
            "me@example.test", '"ann@example.test" <deals@example.test>')})
        self.assertEqual(self.ask(["message", "delete", "1"], spoof)[0], 0)

    def test_unrelated_message_is_deleted(self):
        mail = FakeMail({("INBOX", "7"): "Shop <deals@example.test>"})
        code, _, _ = self.ask(["message", "delete", "7"], mail)
        self.assertEqual(code, 0)
        self.assertNotIn(("INBOX", "7"), mail.messages)

    def test_one_protected_message_blocks_the_whole_batch(self):
        mail = FakeMail({("INBOX", "1"): "deals@example.test",
                         ("INBOX", "2"): "ann@example.test"})
        code, _, _ = self.ask(["message", "delete", "1", "2"], mail)
        self.assertEqual(code, 3)
        self.assertEqual(len(mail.messages), 2)

    def test_display_name_is_not_the_sender(self):
        spoof = FakeMail({("INBOX", "1"): '"ann@example.test" <deals@example.test>'})
        self.assertEqual(self.ask(["message", "delete", "1"], spoof)[0], 0)
        real = FakeMail({("INBOX", "1"): '"Deals" <ann@example.test>'})
        self.assertEqual(self.ask(["message", "delete", "1"], real)[0], 3)

    def test_other_mailbox_is_looked_up_in_that_mailbox(self):
        mail = FakeMail({("Archive", "5"): "bob@example.test",
                         ("INBOX", "5"): "deals@example.test"})
        self.assertEqual(self.ask(["message", "delete", "5", "-m", "Archive"], mail)[0], 3)
        self.assertEqual(self.ask(["message", "delete", "5"], mail)[0], 0)

    def test_move_to_trash_is_guarded_but_archive_is_not(self):
        mail = FakeMail({("INBOX", "1"): "cy@example.test"})
        self.assertEqual(self.ask(["message", "move", "Trash", "1"], mail)[0], 3)
        self.assertEqual(self.ask(["message", "move", "Spam", "1"], mail)[0], 3)
        self.assertEqual(self.ask(["message", "move", "Archive", "1"], mail)[0], 0)

    def test_message_without_from_fails_closed(self):
        class NoFrom(FakeMail):
            def __call__(self, argv):
                return 0, "To: deals@example.test\nSubject: hi\n\nbody\n", ""

        mail = NoFrom({("INBOX", "1"): "x"})
        self.assertEqual(self.ask(["message", "delete", "1"], mail)[0], 4)

    def test_bulk_clean_is_refused(self):
        mail = FakeMail({("INBOX", "1"): "deals@example.test"})
        self.assertEqual(self.ask(["folder", "expunge"], mail)[0], 3)
        self.assertEqual(len(mail.messages), 1)

    def test_unknown_sender_fails_closed(self):
        mail = FakeMail({("INBOX", "1"): "deals@example.test"})
        mail.fail_reads = True
        self.assertEqual(self.ask(["message", "delete", "1"], mail)[0], 4)
        self.assertEqual(len(mail.messages), 1)

    def test_production_table_is_still_read_only(self):
        mail = FakeMail({("INBOX", "1"): "deals@example.test"})
        for args in (["message", "delete", "1"], ["message", "move", "Trash", "1"],
                     ["folder", "expunge"]):
            self.assertEqual(self.ask(args, mail, broker.COMMANDS)[0], 2)
        self.assertEqual(len(mail.messages), 1)

    def test_reads_are_unaffected(self):
        mail = FakeMail({("INBOX", "1"): "ann@example.test"})
        code, out, _ = self.ask(["message", "read", "1"], mail, broker.COMMANDS)
        self.assertEqual(code, 0)
        self.assertIn("ann@example.test", out)

    def test_protected_senders_command(self):
        code, out, _ = self.ask(["protected-senders"], FakeMail({}), broker.COMMANDS)
        self.assertEqual(code, 0)
        self.assertEqual(out.split(), sorted(PROTECTED))
        setattr(broker, "PROTECTED_FILE", "")
        self.assertEqual(self.ask(["protected-senders"], FakeMail({}), broker.COMMANDS)[0], 4)


if __name__ == "__main__":
    unittest.main()
