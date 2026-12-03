#!/usr/bin/env bash
# add-tailnet-clients.sh - add the Pi-hole's live device-class clients to the encrypted client list.
#
# hosts/pi-hole/clients.nix applies the clients in the pihole-clients secret
# (secrets/hosts/pi-hole.yaml). The device-class clients (phones, TVs, ...) were
# created through the API, so they live only in the running Pi-hole. This reads
# them from the live API, adds the ones that sit in exactly one group besides
# Default and are not in the secret yet, and writes the merged list back with
# sops-secret.sh. Names are personal: only counts are printed.
#
# Run it yourself in a normal terminal (it decrypts and re-encrypts a secret, which
# the agent must not do):
#   bash hosts/pi-hole/add-tailnet-clients.sh
# Testable core, no sops or network:
#   add-tailnet-clients.sh merge CURRENT.json LIVE_CLIENTS.json LIVE_GROUPS.json OUT.json
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"

die() { echo "add-tailnet-clients: $*" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || die "jq is required"

# merge CURRENT LIVE_CLIENTS LIVE_GROUPS OUT: CURRENT is the decrypted array of
# {name, mac, group}; the live files are the API's /api/clients and /api/groups.
merge() {
  local cur="$1" live="$2" grp="$3" out="$4" before after
  jq -e 'type == "array"' "$cur" >/dev/null 2>&1 || die "the current client list is not a JSON array"
  (umask 077; jq -n --slurpfile cur "$cur" --slurpfile live "$live" --slurpfile grp "$grp" '
    ($cur[0]) as $have
    | ($have | map(.mac | ascii_downcase)) as $macs
    | ($grp[0].groups | map({key: (.id | tostring), value: .name}) | from_entries) as $names
    | $have + [
        $live[0].clients[]
        | (.groups - [0]) as $g
        | select(($g | length) == 1
            and ((.comment // "") != "")
            and (((.client | ascii_downcase) | IN($macs[])) | not))
        | {name: .comment, mac: .client, group: $names[($g[0] | tostring)]}
      ]' >"$out") || die "merge failed"
  before="$(jq length "$cur")"; after="$(jq length "$out")"
  echo "kept $before existing clients, added $((after - before)), $after in total"
}

if [[ "${1:-}" == merge ]]; then
  [[ $# == 5 ]] || die "usage: merge CURRENT LIVE_CLIENTS LIVE_GROUPS OUT"
  merge "$2" "$3" "$4" "$5"
  exit $?
fi

SECRET="$REPO/secrets/hosts/pi-hole.yaml"
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"
tmp="$(umask 077; mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

nix shell nixpkgs#sops --command sops -d --extract '["pihole-clients"]' "$SECRET" >"$tmp/cur.json" || die "cannot decrypt pihole-clients"
api="$REPO/.claude/skills/pihole-api/scripts/pihole-api.sh"
bash "$api" GET /api/clients >"$tmp/clients.json" || die "cannot read the live clients"
bash "$api" GET /api/groups >"$tmp/groups.json" || die "cannot read the live groups"
jq -e '.clients | type == "array"' "$tmp/clients.json" >/dev/null 2>&1 || die "the live clients response is not valid"

summary="$(merge "$tmp/cur.json" "$tmp/clients.json" "$tmp/groups.json" "$tmp/new.json")" || exit 1
echo "$summary"
if [[ "$(jq length "$tmp/new.json")" == "$(jq length "$tmp/cur.json")" ]]; then
  echo "nothing to add"
  exit 0
fi
bash "$REPO/.claude/skills/add-secret/scripts/sops-secret.sh" set "$SECRET" pihole-clients "$tmp/new.json" || die "sops set failed"
bash "$REPO/.claude/skills/add-secret/scripts/verify-secret.sh" "$SECRET" --key '["pihole-clients"]' --expect "$tmp/new.json"
