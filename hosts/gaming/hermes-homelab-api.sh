# hermes-homelab-api: authenticated API calls to Jellyfin, Immich, Pinchflat and
# Pi-hole for Hermes. The Nix wrapper (hermes-agent.nix) sets PIHOLE_URL first.
#
# Why a wrapper instead of raw curl: each service wants its own auth header
# (Jellyfin 12.4 rejects X-Emby-Token and ?api_key=), Pi-hole needs a
# login/logout session, and the base URLs are fixed here, so a key can never be
# sent to a host the model (or a prompt injection) picked. Output is capped to
# protect Hermes's context window.
limit=8000

usage() {
  cat <<'EOF'
hermes-homelab-api: authenticated calls to the home network's service APIs

  hermes-homelab-api <service> <METHOD> <path> [json-body] [--write] [--jq <filter>]

  services:  jellyfin | immich | pinchflat | pihole
  METHOD:    GET by default; POST, PUT, PATCH and DELETE change things and need --write
  path:      starts with /, e.g. /System/Info or /api/stats/summary
  --jq:      jq filter applied to the response before output (use it on big responses)

  hermes-homelab-api jellyfin GET /System/Info --jq '.Version'
  hermes-homelab-api pihole GET /api/dns/blocking
EOF
}

write=0
jqf=""
args=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --write) write=1; shift ;;
    --jq)
      [ "$#" -ge 2 ] || { usage >&2; exit 2; }
      jqf="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) args+=("$1"); shift ;;
  esac
done
[ "${#args[@]}" -ge 3 ] || { usage >&2; exit 2; }

service="${args[0]}"
method="${args[1]^^}"
path="${args[2]}"
body="${args[3]:-}"

case "$method" in
  GET) ;;
  POST|PUT|PATCH|DELETE)
    [ "$write" -eq 1 ] || {
      echo "error: $method changes things on $service. Re-run with --write only if the user asked for this exact change." >&2
      exit 2
    } ;;
  *) echo "error: unsupported method $method" >&2; exit 2 ;;
esac
case "$path" in
  /*) ;;
  *) echo "error: path must start with /" >&2; exit 2 ;;
esac

tmp=$(mktemp)
sid=""
base=""
# shellcheck disable=SC2329 # called by the EXIT trap below
cleanup() {
  # A Pi-hole login holds one of its few API seats until it expires.
  if [ -n "$sid" ]; then
    curl -sS --max-time 10 -X DELETE -H "sid: $sid" "$base/api/auth" >/dev/null 2>&1 || true
  fi
  rm -f "$tmp"
}
trap 'cleanup' EXIT

headers=()
auth=()
case "$service" in
  jellyfin)
    : "${JELLYFIN_API_KEY:?JELLYFIN_API_KEY is not set: tell the user, who adds it to secrets/hermes.yaml}"
    base=http://127.0.0.1:8096
    headers=(-H "Authorization: MediaBrowser Token=\"$JELLYFIN_API_KEY\"")
    ;;
  immich)
    : "${IMMICH_API_KEY:?IMMICH_API_KEY is not set: tell the user, who adds it to secrets/hermes.yaml}"
    base=http://127.0.0.1:2283
    headers=(-H "x-api-key: $IMMICH_API_KEY")
    ;;
  pinchflat)
    base=http://127.0.0.1:8945
    # No auth is configured today. If the user enables Basic Auth, they add
    # PINCHFLAT_BASIC_AUTH=user:password to secrets/hermes.yaml.
    if [ -n "${PINCHFLAT_BASIC_AUTH:-}" ]; then auth=(-u "$PINCHFLAT_BASIC_AUTH"); fi
    ;;
  pihole)
    : "${PIHOLE_PASSWORD:?PIHOLE_PASSWORD is not set: tell the user, who adds it to secrets/hermes.yaml}"
    base="$PIHOLE_URL"
    login=$(jq -n --arg p "$PIHOLE_PASSWORD" '{password: $p}' \
      | curl -sS --max-time 15 -X POST -H 'Content-Type: application/json' -d @- "$base/api/auth") \
      || { echo "error: pihole unreachable at $base" >&2; exit 1; }
    sid=$(jq -r '.session.sid // empty' <<<"$login")
    [ -n "$sid" ] || {
      echo "error: pihole login failed: $(jq -r '.session.message // .error.message // "unknown"' <<<"$login")" >&2
      exit 1
    }
    headers=(-H "sid: $sid")
    ;;
  *)
    echo "error: unknown service '$service' (jellyfin, immich, pinchflat, pihole)" >&2
    exit 2 ;;
esac

curl_args=(-sS --max-time 30 -o "$tmp" -w '%{http_code}' -X "$method" "${headers[@]}" "${auth[@]}")
if [ -n "$body" ]; then
  curl_args+=(-H 'Content-Type: application/json' --data-binary "$body")
fi
code=$(curl "${curl_args[@]}" "$base$path") \
  || { echo "error: $service unreachable at $base" >&2; exit 1; }

out=$(cat "$tmp")
if [ -n "$jqf" ]; then
  if filtered=$(jq -r "$jqf" "$tmp" 2>&1); then
    out=$filtered
  else
    echo "warning: --jq failed, showing the raw response: $filtered" >&2
  fi
fi
if [ "${#out}" -gt "$limit" ]; then
  printf '%s\n[output truncated at %s chars: narrow it with --jq]\n' "${out:0:$limit}" "$limit"
else
  printf '%s\n' "$out"
fi
echo "[http $code]"
case "$code" in 2*|3*) exit 0 ;; *) exit 1 ;; esac
