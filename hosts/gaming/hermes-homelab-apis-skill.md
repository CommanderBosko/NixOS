---
name: homelab-apis
description: "Call the APIs of the user's home services: Jellyfin (media library), Immich (photos), Pinchflat (YouTube archiver) and Pi-hole (DNS, ad blocking). Use for questions about or changes to what is in the media library, photos, downloads, DNS queries or blocking."
version: 1.0.0
author: managed by the user's NixOS config (hosts/gaming/hermes-agent.nix)
platforms: [linux]
metadata:
  hermes:
    tags: [Homelab, Jellyfin, Immich, Pinchflat, Pi-hole, API]
prerequisites:
  commands: [hermes-homelab-api]
---

# Homelab service APIs

One command reaches all four services and adds the right credentials itself:

```bash
hermes-homelab-api <service> <METHOD> <path> [json-body] [--write] [--jq '<filter>']
```

- Services: `jellyfin`, `immich`, `pinchflat`, `pihole`. The URLs are fixed in the command.
- Reads (`GET`) just run. `POST`, `PUT`, `PATCH` and `DELETE` change things and are refused unless you add `--write`.
- Output is capped at 8000 characters. On a big response, add `--jq` to cut it down first, for example `--jq '[.[].Name]'`.
- The last line is `[http <code>]`. A 4xx or 5xx exits non-zero.

## Rules

- Use only this command. Never call these services with raw `curl`, never print or look up a credential (env vars, `.env`, `secrets/`, `~/.ssh`, sops), and never SSH to a host to get around an error.
- If the command says a variable is **not set**, or a service answers **401 or 403**, stop and tell the user which credential is missing or too narrow. Don't hunt for another way in.
- Read first. Use `--write` only when the user asked for that exact change, and say what you are about to change before you do it. Ask first for anything that deletes or is hard to undo.
- Don't save library contents, IDs or tokens to memory. They go stale and may be private.

## Jellyfin (media server, v12.4)

The key is a server-wide admin key, so be careful with writes.

```bash
hermes-homelab-api jellyfin GET /System/Info --jq '.ServerName + " " + .Version'
hermes-homelab-api jellyfin GET /Library/VirtualFolders --jq '[.[].Name]'     # libraries
hermes-homelab-api jellyfin GET /Sessions --jq 'length'                        # active playback sessions
hermes-homelab-api jellyfin GET /ScheduledTasks --jq '[.[] | {Name, State}]'
hermes-homelab-api jellyfin GET '/Items?Recursive=true&SearchTerm=matrix&IncludeItemTypes=Movie,Series&Limit=10' --jq '[.Items[] | {Name, Id, Type}]'
hermes-homelab-api jellyfin POST /Library/Refresh --write                      # rescan all libraries
```

- Jellyfin 12.4 sometimes shows unwatched items as watched (upstream bug 17877). Don't treat a "watched" flag as proof the user watched something.

## Pinchflat (YouTube archiver)

No credential is needed today. The API spec is public: `hermes-homelab-api pinchflat GET /api/spec --jq '.paths | keys'`.

```bash
hermes-homelab-api pinchflat GET /api/stats                                    # sources, media items, bytes on disk
hermes-homelab-api pinchflat GET /api/tasks --jq 'length'                      # running and queued jobs
hermes-homelab-api pinchflat GET /api/media/recent_downloads
hermes-homelab-api pinchflat GET '/api/search?q=<text>'
hermes-homelab-api pinchflat POST /api/sources/<id>/actions/index --write      # re-check a channel for new videos
```

## Immich (photos)

Needs `IMMICH_API_KEY`. The key's permissions are set by the user in Immich, so a 403 means it is too narrow.

```bash
hermes-homelab-api immich GET /api/server/about                                # version and build
hermes-homelab-api immich GET /api/users/me --jq '{name, email}'
hermes-homelab-api immich GET /api/server/statistics                           # photo and video counts (needs an admin-scoped key)
hermes-homelab-api immich GET /api/albums --jq '[.[] | {albumName, assetCount}]'
hermes-homelab-api immich POST /api/search/smart '{"query":"beach sunset"}' --write   # search is a POST but read-only
```

## Pi-hole (DNS and ad blocking)

Needs `PIHOLE_PASSWORD`. The command logs in and out for you; never call `/api/auth` yourself.

```bash
hermes-homelab-api pihole GET /api/info/version
hermes-homelab-api pihole GET /api/stats/summary                               # queries today, % blocked, gravity size
hermes-homelab-api pihole GET /api/dns/blocking                                # is blocking on?
hermes-homelab-api pihole GET '/api/queries?length=20'                         # recent DNS queries
hermes-homelab-api pihole GET /api/lists --jq '[.lists[] | {address, enabled}]'
hermes-homelab-api pihole POST /api/dns/blocking '{"blocking":false,"timer":300}' --write   # pause blocking for 5 minutes
```

- Pi-hole's permanent lists, groups and clients are declared in the user's NixOS config. Anything you add through the API is an extra that is not in the repo. Suggest permanent changes as text for the user to make.
- Pausing blocking is a real change: use a short `timer`, and say when it ends.
- This Pi-hole is the whole household's DNS. Never disable it indefinitely and never change its upstream settings.
