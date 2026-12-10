"""Tests for hermes-mail-broker.py.

Run: python3 hosts/gaming/hermes-mail-broker.test.py

The broker runs against a fake himalaya (FakeMail) holding a few messages, with
its production command table. GUARD_COMMANDS adds a raw move and a bulk clean to
that table only to prove guard() still stops them if one is ever allowed.
Addresses here are fixtures, not real ones.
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
RAW = "From: %s\nTo: %s\nSubject: %s\nDate: Tue, 09 Dec 2026 10:00:00 +0000\n\nbody\n"
MOVING = {"valued": {"-f": broker.mailbox, "-t": broker.mailbox}, "switches": set()}
GUARD_COMMANDS = dict(broker.COMMANDS)
GUARD_COMMANDS[("message", "move")] = (MOVING, 1, 26)
GUARD_COMMANDS[("folder", "expunge")] = (MOVING, 0, 0)


class FakeMail:
    """A stand-in for himalaya. messages maps (mailbox, id) to a From header, or
    to a (From, To) or (From, To, Subject) tuple; moved lists what went to Trash."""

    def __init__(self, messages):
        self.messages = dict(messages)
        self.moved = []
        self.calls = []
        self.fail_reads = False
        self.fail_moves = False

    def writes(self):
        return [call for call in self.calls if call[:2] != ["message", "read"]]

    def __call__(self, argv):
        self.calls.append(list(argv))
        key = (argv[0], argv[1])
        mailbox_name, destination, positional = broker.targets(argv)
        if key == ("message", "read"):
            if self.fail_reads or (mailbox_name, positional[0]) not in self.messages:
                return 1, "", "no such message\n"
            held = self.messages[(mailbox_name, positional[0])]
            if not isinstance(held, tuple):
                held = (held,)
            sender = held[0]
            to = held[1] if len(held) > 1 else "someone@example.test"
            subject = held[2] if len(held) > 2 else "hi"
            return 0, RAW % (sender, to, subject), ""
        if key == ("message", "move"):
            if self.fail_moves:
                return 1, "", "move failed\n"
            for message_id in positional:
                self.messages.pop((mailbox_name, message_id), None)
                self.moved.append((mailbox_name, message_id, destination))
            return 0, "", ""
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
        self.log = ""

    def ask(self, args, mail, commands=broker.COMMANDS):
        with contextlib.redirect_stderr(io.StringIO()) as log:
            result = broker.handle(args, mail, commands)
        self.log = log.getvalue()
        return result

    def delete(self, mail, *ids, folder="INBOX"):
        return self.ask(["message", "delete", "-m", folder] + list(ids), mail)

    def assertUntouched(self, mail):
        self.assertEqual(mail.moved, [])
        self.assertEqual(mail.writes(), [])

    def test_list_parsing(self):
        self.assertEqual(broker.load_protected(str(self.list_path)), frozenset(PROTECTED))

    def test_delete_moves_to_trash_and_reports_what_moved(self):
        mail = FakeMail({("INBOX", "7"): ("Shop <deals@example.test>", "me@example.test", "Big sale")})
        code, out, _ = self.delete(mail, "7")
        self.assertEqual(code, 0)
        self.assertEqual(mail.moved, [("INBOX", "7", "Trash")])
        self.assertEqual(mail.calls[-1], ["message", "move", "-f", "INBOX", "-t", "Trash", "7"])
        self.assertTrue(out.startswith("moved to Trash:"))
        for text in (out, self.log):
            self.assertIn("INBOX id 7", text)
            self.assertIn("deals@example.test", text)
            self.assertIn("Big sale", text)
            self.assertIn("Tue, 09 Dec 2026", text)

    def test_himalayas_own_delete_is_never_run(self):
        mail = FakeMail({("INBOX", "1"): "deals@example.test", ("Spam", "2"): "x@example.test"})
        self.delete(mail, "1")
        self.delete(mail, "2", folder="Spam")
        self.ask(["message", "delete", "7"], mail)
        self.assertNotIn(["message", "delete"], [call[:2] for call in mail.calls])

    def test_batch_of_ordinary_messages_moves_together(self):
        mail = FakeMail({("INBOX", "1"): "a@example.test", ("INBOX", "2"): "b@example.test"})
        self.assertEqual(self.delete(mail, "1", "2", "1")[0], 0)
        self.assertEqual(mail.moved, [("INBOX", "1", "Trash"), ("INBOX", "2", "Trash")])
        self.assertEqual(mail.calls[-1], ["message", "move", "-f", "INBOX", "-t", "Trash", "1", "2"])

    def test_every_protected_sender_is_refused_and_kept(self):
        for address in PROTECTED:
            mail = FakeMail({("INBOX", "7"): "Some Name <%s>" % address.title()})
            code, _, err = self.delete(mail, "7")
            self.assertEqual(code, 3, address)
            self.assertIn(address, err)
            self.assertIn(("INBOX", "7"), mail.messages)
            self.assertUntouched(mail)

    def test_mail_to_a_protected_address_is_refused_and_kept(self):
        for address in PROTECTED:
            to = "Deals <deals@example.test>, Family <%s>" % address.upper()
            mail = FakeMail({("INBOX", "7"): ("me@example.test", to)})
            code, _, err = self.delete(mail, "7")
            self.assertEqual(code, 3, address)
            self.assertIn(address, err)
            self.assertIn("addressed to", err)
            self.assertIn(("INBOX", "7"), mail.messages)
            self.assertUntouched(mail)

    def test_display_name_is_not_the_address(self):
        spoof = FakeMail({("INBOX", "1"): '"ann@example.test" <deals@example.test>'})
        self.assertEqual(self.delete(spoof, "1")[0], 0)
        spoof_to = FakeMail({("INBOX", "1"): (
            "me@example.test", '"ann@example.test" <deals@example.test>')})
        self.assertEqual(self.delete(spoof_to, "1")[0], 0)
        real = FakeMail({("INBOX", "1"): '"Deals" <ann@example.test>'})
        self.assertEqual(self.delete(real, "1")[0], 3)

    def test_one_protected_message_blocks_the_whole_batch(self):
        mail = FakeMail({("INBOX", "1"): "deals@example.test",
                         ("INBOX", "2"): "ann@example.test",
                         ("INBOX", "3"): "more@example.test"})
        code, _, _ = self.delete(mail, "1", "2", "3")
        self.assertEqual(code, 3)
        self.assertUntouched(mail)
        self.assertEqual(len(mail.messages), 3)

    def test_delete_without_a_mailbox_is_refused(self):
        mail = FakeMail({("INBOX", "7"): "deals@example.test"})
        code, _, err = self.ask(["message", "delete", "7"], mail)
        self.assertEqual(code, 2)
        self.assertIn("-m", err)
        self.assertEqual(mail.calls, [])

    def test_batch_cap(self):
        ids = [str(n) for n in range(1, broker.MAX_TRASH + 2)]
        mail = FakeMail({("INBOX", i): "a@example.test" for i in ids})
        code, _, err = self.delete(mail, *ids)
        self.assertEqual(code, 2)
        self.assertIn(str(broker.MAX_TRASH), err)
        self.assertEqual(mail.calls, [])
        self.assertEqual(self.delete(mail, *ids[:broker.MAX_TRASH])[0], 0)
        self.assertEqual(len(mail.moved), broker.MAX_TRASH)
        self.assertEqual(self.delete(mail)[0], 2)

    def test_trash_itself_is_refused(self):
        mail = FakeMail({("Trash", "1"): "deals@example.test"})
        for name in ("Trash", "trash", "Deleted Items", "Folders/Trash"):
            code, _, err = self.delete(mail, "1", folder=name)
            self.assertEqual(code, 2, name)
            self.assertIn("already in Trash", err)
        self.assertEqual(mail.calls, [])

    def test_all_mail_is_refused_before_anything_is_read(self):
        mail = FakeMail({("All Mail", "1"): "deals@example.test"})
        for name in ("All Mail", "all mail", "Folders/All Mail"):
            code, _, err = self.delete(mail, "1", folder=name)
            self.assertEqual(code, 2, name)
            self.assertIn("All Mail", err)
            self.assertIn("folder it lives in", err)
        self.assertEqual(mail.calls, [])

    def test_a_mailbox_named_after_an_address_is_usable(self):
        name = "Labels/user@example.test"
        mail = FakeMail({(name, "3"): "deals@example.test", (name, "4"): "ann@example.test"})
        code = self.ask(["envelope", "list", "-m", name], mail)[0]
        self.assertEqual(code, 0)
        self.assertEqual(mail.calls[-1], ["envelope", "list", "-m", name])
        self.assertEqual(self.delete(mail, "3", folder=name)[0], 0)
        self.assertEqual(mail.moved, [(name, "3", "Trash")])
        self.assertEqual(self.delete(mail, "4", folder=name)[0], 3)
        for bad in ("@user", "-user@example.test", "user@example.test;x"):
            self.assertEqual(self.ask(["envelope", "list", "-m", bad], mail)[0], 2, bad)

    def test_label_folders_are_checked_like_any_other_folder(self):
        folder = "Labels/Important - Gmail"
        mail = FakeMail({(folder, "5"): "ann@example.test", (folder, "6"): "deals@example.test"})
        code, _, err = self.delete(mail, "6", "5", folder=folder)
        self.assertEqual(code, 3)
        self.assertIn("ann@example.test", err)
        self.assertUntouched(mail)
        self.assertEqual(self.delete(mail, "6", folder=folder)[0], 0)
        self.assertEqual(mail.moved, [(folder, "6", "Trash")])

    def test_malformed_delete_requests_are_refused(self):
        mail = FakeMail({("INBOX", "1"): "deals@example.test"})
        for args in (["message", "delete", "-m", "INBOX", "1;rm"],
                     ["message", "delete", "-m", "INBOX", "--permanent", "1"],
                     ["message", "delete", "-m", "INBOX", "-t", "Archive", "1"],
                     ["message", "delete", "-f", "INBOX", "1"],
                     ["message", "delete", "-m", "INBOX", "-m", "Sent", "1"],
                     ["message", "delete", "-m", "INBOX/../x y;z", "1"],
                     ["message", "delete", "-m"]):
            self.assertEqual(self.ask(args, mail)[0], 2, args)
        self.assertEqual(mail.calls, [])

    def test_everything_else_is_still_refused(self):
        mail = FakeMail({("INBOX", "1"): "deals@example.test"})
        for args in (["message", "send"], ["message", "reply", "1"], ["message", "forward", "1"],
                     ["message", "move", "-f", "INBOX", "-t", "Trash", "1"],
                     ["message", "move", "Trash", "1"], ["message", "copy", "Archive", "1"],
                     ["flag", "add", "seen", "1"], ["message", "flag", "1"],
                     ["attachment", "download", "1"], ["message", "export", "1"],
                     ["folder", "expunge"], ["folder", "purge"], ["folder", "delete", "x"],
                     ["mailbox", "create", "x"], ["mailbox", "delete", "x"],
                     ["mailbox", "expunge", "INBOX"], ["mailbox", "purge", "Trash"]):
            code, _, err = self.ask(args, mail)
            self.assertEqual(code, 2, args)
            self.assertIn("only read-only commands", err)
        self.assertEqual(mail.calls, [])

    def test_other_mailbox_is_looked_up_in_that_mailbox(self):
        mail = FakeMail({("Archive", "5"): "bob@example.test",
                         ("INBOX", "5"): "deals@example.test"})
        self.assertEqual(self.delete(mail, "5", folder="Archive")[0], 3)
        self.assertEqual(self.delete(mail, "5")[0], 0)
        self.assertEqual(mail.moved, [("INBOX", "5", "Trash")])

    def test_missing_or_empty_list_fails_closed(self):
        mail = FakeMail({("INBOX", "1"): "someone@example.test"})
        self.list_path.write_text("# nothing\n\n")
        with self.assertRaises(broker.CannotCheck):
            broker.load_protected(str(self.list_path))
        self.assertEqual(self.delete(mail, "1")[0], 4)
        setattr(broker, "PROTECTED_FILE", str(self.list_path) + ".gone")
        code, _, err = self.delete(mail, "1")
        self.assertEqual(code, 4)
        self.assertIn("unreadable", err)
        self.assertUntouched(mail)

    def test_unreadable_message_fails_closed(self):
        mail = FakeMail({("INBOX", "1"): "deals@example.test"})
        mail.fail_reads = True
        self.assertEqual(self.delete(mail, "1")[0], 4)
        self.assertUntouched(mail)
        self.assertEqual(len(mail.messages), 1)

    def test_unreadable_message_error_names_the_mailbox_and_id(self):
        folder = "Labels/Important - Gmail"
        mail = FakeMail({(folder, "5"): "deals@example.test"})
        code, _, err = self.delete(mail, "59", folder=folder)
        self.assertEqual(code, 4)
        self.assertIn("message 59 in " + folder, err)
        self.assertIn("nothing was changed", err)
        self.assertUntouched(mail)
        self.assertEqual(len(mail.messages), 1)

    def test_message_without_from_fails_closed(self):
        class NoFrom(FakeMail):
            def __call__(self, argv):
                self.calls.append(list(argv))
                return 0, "To: deals@example.test\nSubject: hi\n\nbody\n", ""

        mail = NoFrom({})
        self.assertEqual(self.delete(mail, "1")[0], 4)
        self.assertUntouched(mail)

    def test_failed_move_says_what_may_have_moved(self):
        mail = FakeMail({("INBOX", "1"): ("Shop <deals@example.test>", "me@example.test", "Big sale")})
        mail.fail_moves = True
        code, out, err = self.delete(mail, "1")
        self.assertEqual(code, 1)
        self.assertEqual(out, "")
        self.assertIn("may or may not have moved", err)
        self.assertIn("Big sale", err)
        self.assertIn("move failed", err)

    def test_audit_lines_are_one_clean_line_each(self):
        folded = "line one\n forged: protected-looking line\x07" + "x" * 300
        mail = FakeMail({("INBOX", "1"): ("a@example.test", "me@example.test", folded),
                         ("INBOX", "2"): ("a@example.test", "me@example.test",
                                          "=?utf-8?q?caf=C3=A9?= sale")})
        code, out, _ = self.delete(mail, "1", "2")
        self.assertEqual(code, 0)
        lines = out.splitlines()
        self.assertEqual(len(lines), 3)
        self.assertIn("line one forged: protected-looking line", lines[1])
        self.assertTrue(lines[1].endswith("..."))
        self.assertLess(len(lines[1]), 300)
        self.assertIn("caf" + chr(233) + " sale", lines[2])
        self.assertEqual(len([x for x in self.log.splitlines() if "to Trash" in x]), 2)

    def test_guard_still_stops_a_raw_move_or_bulk_clean(self):
        mail = FakeMail({("INBOX", "1"): "cy@example.test"})
        for destination in ("Trash", "Spam", "Folders/Trash"):
            code, _, err = self.ask(["message", "move", "-f", "INBOX", "-t", destination, "1"],
                                    mail, GUARD_COMMANDS)
            self.assertEqual(code, 3, destination)
            self.assertIn("cy@example.test", err)
        self.assertEqual(self.ask(["folder", "expunge"], mail, GUARD_COMMANDS)[0], 3)
        self.assertEqual(mail.moved, [])
        self.assertEqual(len(mail.messages), 1)
        code, _, _ = self.ask(["message", "move", "-f", "INBOX", "-t", "Archive", "1"],
                              mail, GUARD_COMMANDS)
        self.assertEqual(code, 0)
        self.assertEqual(mail.moved, [("INBOX", "1", "Archive")])

    def test_reads_are_unaffected(self):
        mail = FakeMail({("INBOX", "1"): "ann@example.test"})
        code, out, _ = self.ask(["message", "read", "1"], mail)
        self.assertEqual(code, 0)
        self.assertIn("ann@example.test", out)

    def test_protected_senders_command(self):
        code, out, _ = self.ask(["protected-senders"], FakeMail({}))
        self.assertEqual(code, 0)
        self.assertEqual(out.split(), sorted(PROTECTED))
        setattr(broker, "PROTECTED_FILE", "")
        self.assertEqual(self.ask(["protected-senders"], FakeMail({}))[0], 4)


if __name__ == "__main__":
    unittest.main()
