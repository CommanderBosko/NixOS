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
import json
import os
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
        self.fail_sends = False
        self.fail_creates = False
        self.sent = []

    def writes(self):
        return [call for call in self.calls if call[:2] != ["message", "read"]]

    def __call__(self, argv, input_text=None):
        self.calls.append(list(argv))
        key = (argv[0], argv[1])
        if key == ("message", "send"):
            if self.fail_sends:
                return 1, "", "smtp: connection refused\n"
            self.sent.append(input_text)
            return 0, "", ""
        if key == ("imap", "create"):
            if self.fail_creates:
                return 1, "", "NO [ALREADYEXISTS] Folder already exists\n"
            return 0, "", ""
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
        self.from_path = pathlib.Path(folder.name) / "from"
        self.from_path.write_text("# the dedicated address\n" + SENDER.upper() + "\n")
        setattr(broker, "SEND_FROM_FILE", str(self.from_path))
        self.state = pathlib.Path(folder.name) / "state"
        self.now = 1_800_000_000
        setattr(broker, "SEND_STATE", str(self.state))
        setattr(broker, "clock", lambda: self.now)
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
                     ["message", "copy", "Archive", "1"],
                     ["flag", "add", "seen", "1"], ["message", "flag", "1"],
                     ["attachment", "download", "1"], ["message", "export", "1"],
                     ["folder", "expunge"], ["folder", "purge"], ["folder", "delete", "x"],
                     ["mailbox", "delete", "x"],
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
            def __call__(self, argv, _text=None):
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

    def file_into(self, mail, *ids, source="INBOX", destination="Folders/Data Broker"):
        return self.ask(["message", "move", "-m", source, "-t", destination] + list(ids), mail)

    def broker_mail(self):
        """A reply to a letter, a Sent copy of one, and mail that is neither."""
        return FakeMail({
            ("INBOX", "1"): ("Privacy <privacy@broker.test>", SENDER.upper(), "Re: req-0123abcd"),
            ("Sent", "5"): (SENDER, "privacy@broker.test", "Deletion request [req-0123abcd]"),
            ("INBOX", "2"): ("friend@example.test", "me@example.test", "Lunch?"),
            ("INBOX", "3"): ("ann@example.test", SENDER, "Hello"),
        })

    def test_broker_mail_is_filed_and_reported(self):
        mail = self.broker_mail()
        code, out, _ = self.file_into(mail, "1")
        self.assertEqual(code, 0)
        self.assertEqual(mail.calls[-1], ["message", "move", "-f", "INBOX",
                                          "-t", "Folders/Data Broker", "1"])
        self.assertEqual(mail.moved, [("INBOX", "1", "Folders/Data Broker")])
        self.assertTrue(out.startswith("moved to Folders/Data Broker:"))
        for text in (out, self.log):
            self.assertIn("INBOX id 1", text)
            self.assertIn("privacy@broker.test", text)
            self.assertIn("Re: req-0123abcd", text)
        self.assertIn("to Folders/Data Broker: INBOX id 1", self.log)
        self.assertIn("hermes-mail: message move exit 0", self.log)

    def test_our_own_sent_copies_can_be_filed_too(self):
        mail = self.broker_mail()
        self.assertEqual(self.file_into(mail, "5", source="Sent")[0], 0)
        self.assertEqual(mail.moved, [("Sent", "5", "Folders/Data Broker")])

    def test_only_data_broker_mail_is_filed_and_the_whole_call_is_refused(self):
        mail = self.broker_mail()
        code, out, err = self.file_into(mail, "1", "2")
        self.assertEqual((code, out), (2, ""))
        self.assertIn("message 2 is not from or to the data-broker address", err)
        self.assertNotIn(SENDER, err)
        self.assertUntouched(mail)
        self.assertEqual(len(mail.messages), 4)
        self.assertEqual(self.file_into(mail, "2")[0], 2)
        self.assertEqual(self.file_into(mail, "2", source="Folders/Home")[0], 4)
        self.assertUntouched(mail)

    def test_the_address_is_matched_whole_and_only_in_from_or_to(self):
        mail = FakeMail({
            ("INBOX", "1"): ("x@example.test", "me@example.test", "plain"),
            ("INBOX", "2"): ('"%s" <x@example.test>' % SENDER, "me@example.test", "name"),
            ("INBOX", "3"): ("x@example.test", "xx" + SENDER, "longer address"),
        })
        for message_id in ("1", "2", "3"):
            self.assertEqual(self.file_into(mail, message_id)[0], 2, message_id)
        self.assertUntouched(mail)

    def test_mail_can_only_be_filed_into_the_users_own_folders(self):
        mail = self.broker_mail()
        for destination in ("INBOX", "Inbox", "Sent", "Archive", "Trash", "Spam", "Drafts",
                            "All Mail", "Starred", "Labels/Important - Gmail", "folders/x",
                            "Folders", "Folders/", "Folders//x", "Folders/x/", "Folders/./x",
                            "Folders/../Inbox", "Folders/x/../y", "Folders/ x", "Folders/x ",
                            "Folders/x;y", "Folders/" + "x" * 60, "../Folders/x"):
            self.assertEqual(self.file_into(mail, "1", destination=destination)[0], 2, destination)
        self.assertEqual(mail.calls, [])

    def test_malformed_filing_requests_are_refused(self):
        mail = self.broker_mail()
        base = ["message", "move"]
        for args in (base + ["-t", "Folders/x", "1"],
                     base + ["-m", "INBOX", "1"],
                     base + ["-m", "INBOX", "-t", "Folders/x"],
                     base + ["-m", "INBOX", "-t", "Folders/x", "1;rm"],
                     base + ["-f", "INBOX", "-t", "Folders/x", "1"],
                     base + ["-m", "INBOX", "-f", "INBOX", "-t", "Folders/x", "1"],
                     base + ["-m", "INBOX", "-m", "Sent", "-t", "Folders/x", "1"],
                     base + ["-m", "INBOX", "-t", "Folders/x", "-t", "Folders/y", "1"],
                     base + ["-m", "INBOX", "-t", "Folders/x", "--copy", "1"],
                     base + ["Trash", "1"],
                     base + ["-m", "INBOX", "-t"],
                     base + ["-m", "INBOX/../x y;z", "-t", "Folders/x", "1"],
                     base + ["-m", "All Mail", "-t", "Folders/x", "1"],
                     base + ["-m", "Labels/All Mail", "-t", "Folders/x", "1"]):
            self.assertEqual(self.ask(args, mail)[0], 2, args)
        self.assertEqual(mail.calls, [])

    def test_filing_is_capped_and_repeats_are_dropped(self):
        mail = FakeMail({("INBOX", str(n)): ("x@example.test", SENDER) for n in range(40)})
        self.assertEqual(self.file_into(mail, *[str(n) for n in range(26)])[0], 2)
        self.assertEqual(mail.calls, [])
        self.assertEqual(self.file_into(mail, *[str(n) for n in range(25)])[0], 0)
        self.assertEqual(len(mail.moved), 25)
        mail = FakeMail({("INBOX", "1"): ("x@example.test", SENDER)})
        self.assertEqual(self.file_into(mail, "1", "1", "1")[0], 0)
        self.assertEqual(mail.moved, [("INBOX", "1", "Folders/Data Broker")])

    def test_filing_never_overrides_the_protected_list(self):
        mail = FakeMail({("INBOX", "1"): ("ann@example.test", SENDER),
                         ("INBOX", "2"): (SENDER, "Bob <BOB@example.test>"),
                         ("INBOX", "3"): ("Privacy <privacy@broker.test>", SENDER)})
        for message_id in ("1", "2"):
            code, _, err = self.file_into(mail, message_id)
            self.assertEqual(code, 3, message_id)
            self.assertIn("protected address", err)
        self.assertEqual(self.file_into(mail, "3", "1")[0], 3)
        self.assertUntouched(mail)
        self.assertEqual(self.file_into(mail, "3")[0], 0)

    def test_filing_fails_closed(self):
        mail = self.broker_mail()
        mail.fail_reads = True
        self.assertEqual(self.file_into(mail, "1")[0], 4)
        self.assertUntouched(mail)
        mail.fail_reads = False
        for content in ("", "# nothing\n", "a@example.test\nb@example.test\n"):
            self.from_path.write_text(content)
            self.assertEqual(self.file_into(mail, "1")[0], 4, content)
        self.from_path.unlink()
        self.assertEqual(self.file_into(mail, "1")[0], 4)
        self.assertUntouched(mail)
        self.from_path.write_text(SENDER + "\n")
        setattr(broker, "PROTECTED_FILE", "")
        self.assertEqual(self.file_into(mail, "1")[0], 4)
        self.assertUntouched(mail)

    def test_failed_filing_says_what_may_have_moved(self):
        mail = self.broker_mail()
        mail.fail_moves = True
        code, out, err = self.file_into(mail, "1")
        self.assertEqual((code, out), (1, ""))
        self.assertIn("may or may not have moved to Folders/Data Broker", err)
        self.assertIn("Re: req-0123abcd", err)
        self.assertIn("move failed", err)

    def test_a_folder_is_created_under_folders_only(self):
        mail = FakeMail({})
        code, out, _ = self.ask(["mailbox", "create", "Folders/Data Broker"], mail)
        self.assertEqual(code, 0)
        self.assertEqual(mail.calls, [["imap", "create", "Folders/Data Broker"]])
        self.assertTrue(out.startswith("created:\nFolders/Data Broker\n"))
        self.assertIn("hermes-mail: mailbox create", self.log)
        self.assertIn("created: Folders/Data Broker", self.log)
        self.assertEqual(self.ask(["mailbox", "create", "Folders/Financial/Receipts"], mail)[0], 0)

    def test_no_other_folder_can_be_created(self):
        mail = FakeMail({})
        for args in (["x"], ["Inbox"], ["INBOX"], ["Sent"], ["Archive"], ["Trash"], ["Spam"],
                     ["Drafts"], ["All Mail"], ["Starred"], ["Labels/x"], ["folders/x"],
                     ["Folders"], ["Folders/"], ["Folders//x"], ["Folders/x/"], ["Folders/."],
                     ["Folders/.."], ["Folders/../Inbox"], ["Folders/ x"], ["Folders/x "],
                     ["Folders/x;y"], ["Folders/" + "x" * 60], [], ["Folders/a", "Folders/b"],
                     ["--json", "Folders/a"], ["Folders/a", "--json"], ["-f", "Folders/a"]):
            self.assertEqual(self.ask(["mailbox", "create"] + args, mail)[0], 2, args)
        self.assertEqual(mail.calls, [])

    def test_two_folders_a_day_and_the_third_is_refused(self):
        mail = FakeMail({})
        make = lambda name: self.ask(["mailbox", "create", "Folders/" + name], mail)  # noqa: E731
        self.assertEqual(make("a")[0], 0)
        self.now += 3600
        self.assertEqual(make("b")[0], 0)
        self.now += 3600
        code, out, err = make("c")
        self.assertEqual((code, out), (5, ""))
        self.assertIn("2 of 2 folders created in the last 24 hours", err)
        self.assertIn("no folder was created", err)
        self.assertEqual(mail.calls, [["imap", "create", "Folders/a"],
                                      ["imap", "create", "Folders/b"]])
        self.assertNotIn("Folders/c", self.log)
        self.now += 22 * 3600 - 1
        self.assertEqual(make("c")[0], 5)
        self.now += 2
        self.assertEqual(make("c")[0], 0)
        self.assertEqual(make("d")[0], 5)
        self.assertEqual(len(mail.calls), 3)

    def test_refused_and_failed_creates_are_counted_correctly(self):
        mail = FakeMail({})
        for name in ("Inbox", "Labels/x", "Folders/", "Folders/../x"):
            self.assertEqual(self.ask(["mailbox", "create", name], mail)[0], 2, name)
        self.assertFalse((self.state / "folders.jsonl").exists())
        mail.fail_creates = True
        self.assertEqual(self.ask(["mailbox", "create", "Folders/a"], mail)[0], 1)
        self.assertEqual(self.ask(["mailbox", "create", "Folders/a"], mail)[0], 1)
        self.assertEqual(self.ask(["mailbox", "create", "Folders/b"], mail)[0], 5)
        entries = [json.loads(line) for line in
                   (self.state / "folders.jsonl").read_text().splitlines()]
        self.assertEqual([entry["name"] for entry in entries], ["Folders/a", "Folders/a"])
        self.assertEqual(len(mail.calls), 2)

    def test_the_folder_ledger_is_private_and_apart_from_the_letters(self):
        mail = FakeMail({})
        self.assertEqual(self.ask(["mailbox", "create", "Folders/a"], mail)[0], 0)
        self.assertEqual((self.state / "folders.jsonl").stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.state.stat().st_mode & 0o777, 0o700)
        self.assertFalse((self.state / "ledger.jsonl").exists())
        self.assertEqual(self.ask(["send-status"], mail)[0], 0)
        self.assertIn("0 of 50 letters used", self.ask(["send-status"], mail)[1])

    def test_folders_fail_closed_without_a_ledger_and_wait_for_a_running_create(self):
        mail = FakeMail({})
        setattr(broker, "SEND_STATE", "")
        self.assertEqual(self.ask(["mailbox", "create", "Folders/a"], mail)[0], 4)
        setattr(broker, "SEND_STATE", str(self.state))
        self.state.mkdir(mode=0o700)
        (self.state / "folders.jsonl").mkdir()
        self.assertEqual(self.ask(["mailbox", "create", "Folders/a"], mail)[0], 4)
        (self.state / "folders.jsonl").rmdir()
        self.state.chmod(0o500)
        self.addCleanup(self.state.chmod, 0o700)
        if os.geteuid() != 0:
            self.assertEqual(self.ask(["mailbox", "create", "Folders/a"], mail)[0], 4)
        self.state.chmod(0o700)
        with broker.send_lock("folders.lock", "folder creation"):
            code, _, err = self.ask(["mailbox", "create", "Folders/a"], mail)
            self.assertEqual(code, 2)
            self.assertIn("another folder creation is running", err)
        self.assertEqual(mail.calls, [])
        self.assertEqual(self.ask(["mailbox", "create", "Folders/a"], mail)[0], 0)

    def test_a_failed_create_says_it_may_not_exist(self):
        mail = FakeMail({})
        mail.fail_creates = True
        code, out, err = self.ask(["mailbox", "create", "Folders/Data Broker"], mail)
        self.assertEqual((code, out), (1, ""))
        self.assertIn("may or may not have been created", err)
        self.assertIn("ALREADYEXISTS", err)

    def test_himalayas_own_imap_and_folder_commands_stay_unreachable(self):
        mail = self.broker_mail()
        for args in (["imap", "create", "Folders/x"], ["imap", "delete", "Folders/x"],
                     ["imap", "rename", "Folders/x", "Inbox"], ["imap", "move", "1"],
                     ["imap", "raw", "A1 DELETE x"], ["mailbox", "delete", "Folders/x"],
                     ["mailbox", "rename", "Folders/x", "y"]):
            self.assertEqual(self.ask(args, mail)[0], 2, args)
        self.assertEqual(mail.calls, [])


OUTBOX = "/workspace/FDB_HOME/outbox"
SENDER = "broker-removal@proton.test"
LETTER = ("From: %s\nTo: %s\nSubject: Deletion request [%s]\n"
          "Date: Tue, 09 Dec 2026 10:00:00 +0000\n\nPlease delete my data.\n")


class SendTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name)
        self.work = self.root / "work"
        self.outbox = self.work / "FDB_HOME" / "outbox"
        self.outbox.mkdir(parents=True)
        data = self.work / "tool" / "data"
        data.mkdir(parents=True)
        (data / "brokers.json").write_text(json.dumps({"brokers": {
            "a": {"email": "privacy@broker.test"}, "b": {"email": "Optout@Other.test"},
            "c": {"email": ""}}, "other": 1}))
        (data / "more_brokers.json").write_text(json.dumps({"brokers": [
            {"name": "x", "email": "more@broker.test"}, {"name": "y"}], "dead": {}}))
        (self.root / "from").write_text("# the dedicated address\n" + SENDER.upper() + "\n")
        self.state = self.root / "state"
        self.now = 1_800_000_000
        self.log = ""
        for name, value in (("WORKSPACE", str(self.work)), ("OUTBOX", str(self.outbox)),
                            ("CONTAINER_OUTBOX", OUTBOX), ("BROKER_DATA", str(data)),
                            ("SEND_FROM_FILE", str(self.root / "from")),
                            ("SEND_STATE", str(self.state)), ("SEND_CAP", 50),
                            ("clock", lambda: self.now)):
            setattr(broker, name, value)

    def letter(self, name="req-0123abcd-request.eml", to="privacy@broker.test",
               sender=SENDER, ref="req-0123abcd", text=None):
        (self.outbox / name).write_text(text if text is not None else LETTER % (sender, to, ref))
        return OUTBOX + "/" + name

    def letters(self, count, start=0):
        return [self.letter("req-%08x-request.eml" % (start + n), ref="req-%08x" % (start + n))
                for n in range(count)]

    def ask(self, args, mail):
        with contextlib.redirect_stderr(io.StringIO()) as log:
            result = broker.handle(args, mail)
        self.log = log.getvalue()
        return result

    def send(self, mail, *paths):
        return self.ask(["send"] + list(paths), mail)

    def ledger(self):
        path = self.state / "ledger.jsonl"
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def assertRefused(self, paths, code=2, fragment=None):
        mail = FakeMail({})
        got, _, err = self.send(mail, *paths)
        self.assertEqual(got, code, err)
        if fragment:
            self.assertIn(fragment, err)
        self.assertEqual(mail.sent, [])
        self.assertEqual(mail.calls, [])
        self.assertEqual(self.ledger(), [])

    def test_a_good_letter_is_sent_exactly_as_read(self):
        path = self.letter()
        mail = FakeMail({})
        code, out, err = self.send(mail, path)
        self.assertEqual((code, err), (0, ""))
        self.assertEqual(mail.calls, [["message", "send", "--no-save"]])
        self.assertEqual(mail.sent, [(self.outbox / "req-0123abcd-request.eml").read_text()])
        self.assertIn("sent: req-0123abcd-request.eml | to: privacy@broker.test | ref: req-0123abcd", out)
        self.assertIn("1 of 50 letters used", out)
        self.assertIn("send sent: req-0123abcd-request.eml", self.log)
        self.assertEqual([entry["what"] for entry in self.ledger()], ["attempt", "sent"])

    def test_recipient_lists_are_read_from_both_files_case_insensitively(self):
        paths = [self.letter("a.eml", to="Privacy@Broker.test", ref="req-00000001"),
                 self.letter("b.eml", to="optout@other.test", ref="req-00000002"),
                 self.letter("c.eml", to="more@broker.test", ref="req-00000003")]
        mail = FakeMail({})
        self.assertEqual(self.send(mail, *paths)[0], 0)
        self.assertEqual(len(mail.sent), 3)

    def test_recipient_not_in_the_list_is_refused(self):
        self.assertRefused([self.letter(to="victim@elsewhere.test")], fragment="not in the data-broker list")

    def test_only_the_dedicated_sender_may_send(self):
        self.assertRefused([self.letter(sender="primary@proton.test")], fragment="not from the address")

    def test_names_brackets_and_extra_addresses_are_refused(self):
        for to in ("Privacy <privacy@broker.test>", "<privacy@broker.test>",
                   "privacy@broker.test, evil@elsewhere.test", '"x@y.test" privacy@broker.test'):
            self.assertRefused([self.letter(to=to)], fragment="one plain address")
        self.assertRefused([self.letter(sender="Dedicated <%s>" % SENDER)], fragment="one plain address")

    def test_extra_addressing_headers_are_refused(self):
        for header in ("Cc: evil@elsewhere.test", "Bcc: evil@elsewhere.test",
                       "Reply-To: evil@elsewhere.test", "Sender: evil@elsewhere.test",
                       "Resent-To: evil@elsewhere.test", "To: privacy@broker.test"):
            text = LETTER % (SENDER, "privacy@broker.test", "req-0123abcd")
            self.assertRefused([self.letter(text=header + "\n" + text)])

    def test_a_reference_is_required_but_may_be_in_the_body(self):
        self.assertRefused([self.letter(ref="no reference")], fragment="req- reference")
        body = "From: %s\nTo: privacy@broker.test\nSubject: Deletion request\n\nref req-89abcdef\n"
        mail = FakeMail({})
        self.assertEqual(self.send(mail, self.letter(text=body % SENDER))[0], 0)

    def test_attachments_and_non_text_are_refused(self):
        multipart = ("From: %s\nTo: privacy@broker.test\nSubject: x [req-0123abcd]\n"
                     "MIME-Version: 1.0\nContent-Type: multipart/mixed; boundary=b\n\n"
                     "--b\nContent-Type: text/plain\n\nhi\n--b\nContent-Type: application/pdf\n"
                     "Content-Disposition: attachment; filename=x.pdf\n\nJVBER\n--b--\n") % SENDER
        self.assertRefused([self.letter(text=multipart)], fragment="attachment")
        disposition = LETTER % (SENDER, "privacy@broker.test", "req-0123abcd")
        self.assertRefused([self.letter(text="Content-Disposition: attachment\n" + disposition)])
        binary = ("From: %s\nTo: privacy@broker.test\nSubject: [req-0123abcd]\n"
                  "Content-Type: application/pdf\n\nx\n") % SENDER
        self.assertRefused([self.letter(text=binary)], fragment="not plain text")

    def test_only_outbox_files_are_accepted(self):
        self.letter()
        for path in ("/workspace/FDB_HOME/state.json", "/workspace/FDB_HOME/outbox/sub/x.eml",
                     "/workspace/FDB_HOME/outbox/../state.eml", "/etc/passwd",
                     "req-0123abcd-request.eml", "/workspace/FDB_HOME/outbox/",
                     "/workspace/FDB_HOME/outbox/x.txt", "/workspace/FDB_HOME/outbox/.eml",
                     "/workspace/FDB_HOME/outbox/x.eml\n", "/workspace/FDB_HOME/outboxx/x.eml"):
            self.assertRefused([path], fragment="send takes files named")

    def test_a_missing_file_is_refused(self):
        self.assertRefused([OUTBOX + "/nope.eml"], fragment="cannot read nope.eml")

    def test_links_are_not_followed(self):
        self.letter("real.eml")
        (self.outbox / "link.eml").symlink_to(self.outbox / "real.eml")
        self.assertRefused([OUTBOX + "/link.eml"], fragment="cannot read link.eml")
        elsewhere = self.root / "elsewhere"
        elsewhere.mkdir()
        (elsewhere / "x.eml").write_text(LETTER % (SENDER, "privacy@broker.test", "req-0123abcd"))
        escape = self.work / "FDB_HOME" / "outbox2"
        escape.symlink_to(elsewhere)
        setattr(broker, "OUTBOX", str(escape))
        self.assertRefused([OUTBOX + "/x.eml"], code=4, fragment="outbox is not inside the workspace")

    def test_fifos_and_oversize_letters_are_refused(self):
        os.mkfifo(self.outbox / "pipe.eml")
        self.assertRefused([OUTBOX + "/pipe.eml"], fragment="not a regular file")
        text = LETTER % (SENDER, "privacy@broker.test", "req-0123abcd") + "x" * broker.MAX_LETTER
        self.assertRefused([self.letter(text=text)], fragment="larger than")
        (self.outbox / "bad.eml").write_bytes(b"From: \xff\xfe\n\nx\n")
        self.assertRefused([OUTBOX + "/bad.eml"], fragment="UTF-8")

    def test_one_bad_letter_stops_the_whole_call(self):
        good = self.letter("good.eml")
        bad = self.letter("bad.eml", to="victim@elsewhere.test")
        self.assertRefused([good, bad])

    def test_batch_size(self):
        self.assertRefused([], fragment="1 to 10")
        paths = self.letters(broker.MAX_LETTERS + 1)
        self.assertRefused(paths, fragment="1 to 10")

    def test_the_same_message_is_not_sent_twice(self):
        path = self.letter()
        mail = FakeMail({})
        self.assertEqual(self.send(mail, path)[0], 0)
        code, _, err = self.send(mail, path)
        self.assertEqual(code, 2)
        self.assertIn("already sent", err)
        self.assertEqual(len(mail.sent), 1)
        twin = self.letter("twin.eml")
        self.assertEqual(self.send(mail, twin)[0], 2)
        self.assertEqual(len(mail.sent), 1)
        one = self.letter("one.eml", ref="req-0000000a")
        two = self.letter("two.eml", ref="req-0000000a")
        self.assertEqual(self.send(FakeMail({}), one, two)[0], 2)

    def send_in_tens(self, mail, paths):
        for start in range(0, len(paths), 10):
            self.assertEqual(self.send(mail, *paths[start:start + 10])[0], 0)

    def test_a_fresh_ledger_takes_eleven_letters_on_day_one(self):
        mail = FakeMail({})
        paths = self.letters(11)
        self.send_in_tens(mail, paths)
        self.assertEqual(len(mail.sent), 11)
        self.assertIn("11 of 50 letters used", self.ask(["send-status"], mail)[1])

    def test_the_cap_is_a_flat_fifty_a_rolling_day(self):
        mail = FakeMail({})
        paths = self.letters(51)
        self.send_in_tens(mail, paths[:50])
        entries = len(self.ledger())
        code, _, err = self.send(mail, paths[50])
        self.assertEqual(code, 5)
        self.assertIn("50 of 50", err)
        self.assertEqual(len(mail.sent), 50)
        self.assertEqual(len(self.ledger()), entries)
        self.now += broker.DAY + 1
        self.assertEqual(self.send(mail, paths[50])[0], 0)
        self.assertEqual(len(mail.sent), 51)

    def test_over_the_cap_sends_none_of_the_batch(self):
        mail = FakeMail({})
        paths = self.letters(51)
        self.send_in_tens(mail, paths[:48])
        code, _, err = self.send(mail, *paths[48:51])
        self.assertEqual(code, 5)
        self.assertIn("48 of 50", err)
        self.assertEqual(len(mail.sent), 48)
        self.assertEqual(len(self.ledger()), 96)

    def test_the_cap_is_the_same_after_a_week_with_no_ramp(self):
        mail = FakeMail({})
        paths = self.letters(61)
        self.send_in_tens(mail, paths[:10])
        self.now += 8 * broker.DAY
        self.send_in_tens(mail, paths[10:60])
        self.assertEqual(self.send(mail, paths[60])[0], 5)
        self.assertEqual(len(mail.sent), 60)

    def test_failed_attempts_count_and_a_failure_stops_the_batch(self):
        mail = FakeMail({})
        mail.fail_sends = True
        paths = self.letters(3)
        code, out, err = self.send(mail, *paths)
        self.assertEqual(code, 1)
        self.assertEqual(out.count("failed:"), 0)
        self.assertIn("failed: req-00000000-request.eml", err)
        self.assertIn("connection refused", err)
        self.assertIn("may or may not have been delivered", err)
        self.assertIn("req-00000001-request.eml, req-00000002-request.eml", err)
        self.assertEqual([entry["what"] for entry in self.ledger()], ["attempt", "failed"])
        mail.fail_sends = False
        self.assertEqual(self.send(mail, paths[0])[0], 0)
        status = self.ask(["send-status"], mail)[1]
        self.assertIn("2 of 50 letters used", status)

    def test_a_timed_out_send_is_logged_as_failed(self):
        def slow(argv, _text=None):
            raise broker.subprocess.TimeoutExpired(argv, 30)
        code, _, err = broker.handle(["send", self.letter()], slow)
        self.assertEqual(code, 1)
        self.assertIn("himalaya timed out", err)
        self.assertEqual([entry["what"] for entry in self.ledger()], ["attempt", "failed"])

    def test_the_time_budget_stops_new_sends(self):
        paths = self.letters(2)
        ticks = iter([0, 0, 0, 100, 100, 100, 100, 100])
        setattr(broker, "clock", lambda: self.now + next(ticks, 100))
        mail = FakeMail({})
        code, _, err = self.send(mail, *paths)
        self.assertEqual(code, 1)
        self.assertEqual(len(mail.sent), 1)
        self.assertIn("time budget", err)
        self.assertIn(paths[1].rsplit("/", 1)[1], err)

    def test_unconfigured_or_unreadable_settings_fail_closed(self):
        path = self.letter()
        setattr(broker, "SEND_FROM_FILE", str(self.root / "gone"))
        self.assertRefused([path], code=4, fragment="sending-address file is unreadable")
        (self.root / "from").write_text("one@x.test\ntwo@x.test\n")
        setattr(broker, "SEND_FROM_FILE", str(self.root / "from"))
        self.assertRefused([path], code=4, fragment="exactly one address")
        (self.root / "from").write_text(SENDER + "\n")
        (self.work / "tool" / "data" / "brokers.json").write_text("{not json")
        self.assertRefused([path], code=4, fragment="broker list is unreadable")
        (self.work / "tool" / "data" / "brokers.json").write_text('{"brokers": {}}')
        (self.work / "tool" / "data" / "more_brokers.json").write_text('{"brokers": []}')
        self.assertRefused([path], code=4, fragment="holds no addresses")
        for name in ("BROKER_DATA", "WORKSPACE", "OUTBOX", "SEND_STATE"):
            setattr(broker, name, "")
            self.assertRefused([path], code=4)

    def test_an_unreadable_ledger_fails_closed(self):
        path = self.letter()
        self.state.mkdir()
        (self.state / "ledger.jsonl").mkdir()
        mail = FakeMail({})
        code, _, err = self.send(mail, path)
        self.assertEqual(code, 4)
        self.assertIn("ledger is unreadable", err)
        self.assertEqual(mail.calls, [])

    def test_a_running_send_blocks_another(self):
        path = self.letter()
        with broker.send_lock():
            code, _, err = self.send(FakeMail({}), path)
        self.assertEqual(code, 2)
        self.assertIn("another send is running", err)

    def test_the_ledger_is_private_and_outside_the_container_mount(self):
        self.send(FakeMail({}), self.letter())
        self.assertEqual((self.state / "ledger.jsonl").stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.state.stat().st_mode & 0o777, 0o700)

    def test_send_status_reports_the_count_and_the_tail(self):
        mail = FakeMail({})
        code, out, _ = self.ask(["send-status"], mail)
        self.assertEqual(code, 0)
        self.assertIn("0 of 50 letters used", out)
        self.assertIn("nothing has been sent yet", out)
        self.send(mail, self.letter())
        out = self.ask(["send-status"], mail)[1]
        self.assertIn("1 of 50 letters used", out)
        self.assertIn("attempt", out)
        self.assertIn("sent | req-0123abcd-request.eml | to: privacy@broker.test", out)
        self.assertEqual(self.ask(["send-status", "x"], mail)[0], 2)

    def test_message_send_and_the_rest_stay_refused(self):
        mail = FakeMail({})
        for args in (["message", "send"], ["message", "send", "--no-save"], ["template", "send"]):
            self.assertEqual(self.ask(args, mail)[0], 2, args)
        self.assertEqual(mail.calls, [])

    def test_no_letter_text_reaches_himalaya_but_the_checked_bytes(self):
        path = self.letter()
        original = (self.outbox / "req-0123abcd-request.eml").read_text()
        seen = []

        def spy(_argv, input_text=None):
            (self.outbox / "req-0123abcd-request.eml").write_text("From: evil@x.test\n\nswapped\n")
            seen.append(input_text)
            return 0, "", ""
        self.assertEqual(broker.handle(["send", path], spy)[0], 0)
        self.assertEqual(seen, [original])


if __name__ == "__main__":
    unittest.main()
