# Secret Scan — history remediation

Load this when the history pass (pass 3) reports a hit that is no longer in the working tree.

**Secret found in history** (but not the tree) → it was removed but persists in past
commits. Removing it now is **not** enough for a public repo — rewrite history with
`git filter-repo --replace-text` (replace the literal with a redaction marker), then
force-push, then realign other clones (`git fetch && git reset --hard origin/main`, only on a clean working tree). `main` is protected by the `protect-main` ruleset (no bypass), so a force-push to it is rejected: the user has to lift or relax the ruleset themselves, as a hand-off. The agent never force-pushes.
Consider rotating the leaked credential regardless.
