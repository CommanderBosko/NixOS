---
name: pihole-api
description: Authenticate to the pi-hole host's local REST API (session-based auth via the CLI password file, read with one narrow passwordless sudo rule) and run one or more follow-up calls against it. Use when the user says "pi-hole api", "call the pihole api", "add a blocklist to pi-hole", "query pi-hole lists", or "trigger pihole gravity rebuild".
---

# Pi-hole API

Run authenticated calls against the pi-hole host's local REST API (`http://127.0.0.1/api/...` on the pi-hole host; the API is also reachable over Tailscale at the host's tailnet address, which Hermes's `hermes-homelab-api` uses, but this skill's script runs on the host) without hand-rolling the curl/SID dance each time. (Bucket: Utility)

## Arguments

Parse from the user's request — these are the values that actually vary per call:

- **Method + path** (required) — the `/api/...` endpoint and HTTP verb (`GET`/`POST`/`PUT`/`DELETE`), e.g. `GET /api/lists?type=block`.
- **Blocklist URL** — for add/disable/delete calls, the adlist's URL (gets URL-encoded as a path segment for PUT/DELETE, or placed in the JSON body's `address` field for POST).
- **Comment** — free-text label for a newly added list (POST body's `comment` field).
- **Enabled flag** — `true`/`false`, for enabling or disabling an existing list (PUT body's `enabled` field).

If the user's phrasing doesn't map cleanly to one of the common calls below, pass whatever path/method/body the task needs directly to the script (see Step 1).

## How auth works

Pi-hole v6's API is session-based: you POST the CLI password (`/etc/pihole/cli_pw`, readable only by root and the `pihole` user; `hosts/pi-hole/configuration.nix` lets bosko read exactly that file with one passwordless `sudo` rule, nothing else) to `/api/auth` to mint a session ID (SID), then send that SID as a `sid:` header on every subsequent call. `scripts/pihole-api.sh` does this whole dance in one SSH round-trip per invocation — call it fresh each time rather than trying to cache a SID between calls. The script logs its session out on exit.

## Steps

1. **Figure out which call the user wants.** Match their request to one of the common calls below. If it's a call not listed here (a path this skill hasn't seen before), you can still use the script — pass whatever `/api/...` path, method, and JSON body the task needs.

2. **Run the call via the script:**
   ```bash
   bash /home/bosko/NixOS/.claude/skills/pihole-api/scripts/pihole-api.sh <METHOD> <path-with-query> [json-body]
   ```
   The script resolves the `pi-hole` host from `.claude/hosts.json` itself (same convention as `ssh-host`/`journal`/`verify-service` — never hardcode the SSH target here), reads the CLI password via `sudo -n /run/current-system/sw/bin/cat /etc/pihole/cli_pw`, mints a SID against `/api/auth`, makes the requested call, and prints the raw JSON response.

   **The pi-hole host is declarative:** its permanent lists live in `hosts/pi-hole/adlists.nix` and its groups and clients come from sops (`pihole-clients.service`). A list added through the API is an additive extra: it survives restarts (nothing is deleted) but is not in the repo, so change the permanent set in Nix.

   **List block lists (adlists):**
   ```bash
   bash /home/bosko/NixOS/.claude/skills/pihole-api/scripts/pihole-api.sh GET "/api/lists?type=block"
   ```
   Response is `{"lists":[{...,"address":...,"comment":...,"enabled":...,"id":...}, ...]}` — read `.lists[]` for the current adlist set.

   **Add a block list:**
   ```bash
   bash /home/bosko/NixOS/.claude/skills/pihole-api/scripts/pihole-api.sh POST "/api/lists?type=block" '{"address":"<url>","comment":"<text>","groups":[0],"enabled":true}'
   ```
   **Gotcha (hit live, don't repeat it):** `type` is a **query param** (`?type=block`), never a JSON body field — `{"type":"block",...}` in the body fails with `{"error":{"key":"bad_request","message":"Invalid request: Specify type parameter..."}}`.

   **Disable (or otherwise update) a list**, addressed by its URL-encoded address as the path segment:
   ```bash
   bash /home/bosko/NixOS/.claude/skills/pihole-api/scripts/pihole-api.sh PUT "/api/lists/<url-encoded-address>?type=block" '{"enabled":false}'
   ```
   URL-encode the address yourself (e.g. `https://example.com/list.txt` → `https%3A%2F%2Fexample.com%2Flist.txt`) before building the path.

   **Delete a list:**
   ```bash
   bash /home/bosko/NixOS/.claude/skills/pihole-api/scripts/pihole-api.sh DELETE "/api/lists/<url-encoded-address>?type=block"
   ```

   **Trigger a gravity rebuild — a hand-off, not an API call.** The `pihole` CLI wrapper and `systemctl start` both need a sudo password on NixOS, and the one passwordless rule covers only `cli_pw`. Hand the user the single command:
   ```bash
   ssh -t bosko@pi-hole sudo systemctl start pihole-gravity.service
   ```
   Gravity also reruns at every `pihole-ftl` start and weekly (`pihole-gravity.timer`). Check it with `ssh bosko@pi-hole 'systemctl status pihole-gravity --no-pager'`: the log ends with the gravity domain count and `[✓] Done.`; a list URL that fails to download shows up as a warning, so skim the whole log, not just the exit code.

3. **Interpret the response** and report back in plain terms — e.g. "added, list now has N entries", "disabled", "deleted", or the specific `error.message` if the call failed. If a `bad_request`/`401`/`404` comes back, don't guess a fix blind: re-check the path/query-vs-body placement against the gotcha above, or fall back to `GET /api/lists?type=block` to see current state before retrying a PUT/DELETE with the wrong address encoding.

## Scripts

- `.claude/skills/pihole-api/scripts/pihole-api.sh <METHOD> <path-with-query> [json-body]` — resolves the pi-hole host, does the `sudo -n …/cat /etc/pihole/cli_pw` → `POST /api/auth` → SID dance over one SSH connection, runs the requested call with the SID header, and prints the raw response (Step 2). Values are base64-encoded across the SSH boundary so JSON bodies and query strings survive intact instead of being re-tokenized by the remote shell.

## Gotchas

- **Close every session you open.** FTL has a fixed number of API seats (`webserver.api.max_sessions`) and a session lasts 30 minutes, so one that is never logged out holds its seat that long. A full table fails every login, `pihole-clients`' at boot included, with HTTP 429 `api_seats_exceeded`. `pihole-api.sh` logs out on exit; anything that calls `/api/auth` directly must send `DELETE /api/auth` with its `sid:` header. A CLI-password session cannot list sessions (`GET /api/auth/sessions` answers `forbidden`), so a full table cannot be inspected from here: wait for it to drain or restart FTL.
- `type` (`block`/`allow`) belongs in the **query string**, not the JSON body, for every `/api/lists` call — see Step 2.
- Gravity rebuilds are a hand-off (`sudo systemctl start pihole-gravity.service`), not an API call: only `cli_pw` is passwordless on this host.
- List PUT/DELETE addresses must be URL-encoded as the path segment. If a call 404s, double-check the encoding rather than assuming the list doesn't exist — `GET /api/lists?type=block` first to confirm the exact stored `address` string.
