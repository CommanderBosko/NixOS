# Wanted (Wine/Lutris) self-update loop

Not a hung game: the Wanted app restarts every ~1.5 s trying to update itself. Seen on 2026-12-06, 12-08 and 12-22; expect it again on a new Wanted release.

**Never delete the `msi*.tmp` files first.** They hold the new exe. Wine has queued a delete-old, rename-tmp pair that `wineboot` runs at the next launch: with the tmp files gone it deletes the exe and has nothing to put back (happened 2026-12-08).

## Recognise it

- The tray icon appears and disappears.
- `app.log` repeats `starting version=X` → `a newer app is out` → `installing update` → `quit`, never reaching the new version.
- One ~15 MB `msi*.tmp` per pass piles up (254 files / 3.8 GB in about 6 minutes on 12-08).

Paths, under `~/Games/wanted/drive_c/users/steamuser/AppData/Local/`:

- log: `WantedDeadOrDead/app.log`
- exe and tmp files: `Programs/WantedDeadOrDead/`
- downloaded installers: `WantedDeadOrDead/updates/`

## Cause

The installer writes the new exe to `msiXXXX.tmp` but can't rename it over `WantedDeadOrDead.exe` while older instances (they linger after logging "quit" under Wine) still have it mapped. The MSI log still says "Return value 1", so the app retries forever.

## Fix

1. Stop the loop: quit Wanted in Lutris, then end what is left of its process tree **by PID**. Not `pkill -f` (it can match your own shell), and leave Battle.net and Curator running.
   ```bash
   subtree() { echo "$1"; for c in $(ps -o pid= --ppid "$1"); do subtree "$c"; done; }
   root=$(ps -eo pid,args | awk '/[l]utris-wrapper Wanted/{print $1; exit}')
   [ -n "$root" ] && kill -TERM $(subtree "$root")
   sleep 8
   ps -eo pid,args | grep -E '[W]antedDeadOrDead|[w]ineserver|[l]utris-wrapper'
   ```
   Kill leftover `WantedDeadOrDead.exe` PIDs and this prefix's `wineserver`. Check which prefix a `wineserver` serves (`tr '\0' '\n' < /proc/<pid>/environ | grep WINEPREFIX`) before ending it.
2. Ask the user to press Play on Wanted in Lutris. Wine applies the queued renames on start and consumes the tmp files.
3. Verify before touching anything else. From the `Local/` directory above, this prints the loop lines since the last start (want `0`):
   ```bash
   tac WantedDeadOrDead/app.log | awk '{print} /msg=starting/{exit}' | grep -c 'installing update'
   ```
   Also check that the last `starting version` line shows the new version.
4. Only then remove any `msi*.tmp` still left.

## If the exe is already missing or stale

Extract it from the downloaded installer into an empty directory, then copy `LocalApp/Programs/WantedDeadOrDead/WantedDeadOrDead.exe` from there into `Programs/WantedDeadOrDead/`:

```bash
nix shell nixpkgs#msitools -c msiextract -C <empty-dir> <path-to>/WantedDeadOrDead-<version>.msi
```
