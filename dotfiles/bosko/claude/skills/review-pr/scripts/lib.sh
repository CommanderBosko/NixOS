#!/usr/bin/env bash
# lib.sh - shared helpers for the review-pr scripts. Sourced, never run directly.
# shellcheck shell=bash
#
# Everything a PR author controls (title, body, comments, branch and file names, code) is untrusted
# DATA. These helpers strip control and invisible characters from it, redact anything that looks like a
# credential, and prefix each line with "| " so it can never look like a line the scripts themselves
# print (those start in column 0).

umask 077
command -v iconv >/dev/null 2>&1 || { echo "ERROR: iconv is required (it ships with glibc)"; exit 2; }

RP_MAXCHARS=${RP_MAXCHARS:-24000}      # output budget per window: the Bash tool truncates near 30k
RP_MAXLINE=${RP_MAXLINE:-500}          # a longer line is wrapped onto "| [cont]" rows (nothing is lost)
RP_HARDMAX=${RP_HARDMAX:-10000}        # a line over this is cut, and the cut is recorded as "not fully read"
RP_DEFAULT_COUNT=${RP_DEFAULT_COUNT:-400}

# Characters that are invisible or reorder text, as UTF-8 byte sequences: C1 controls, soft hyphen,
# combining grapheme joiner, Arabic letter mark, Hangul and Mongolian fillers, zero-width and bidi
# controls, invisible operators, braille blank, variation selectors, BOM, interlinear marks, and the
# Unicode "tag" characters that can smuggle hidden ASCII.
RP_INVIS='\xC2[\x80-\x9F\xAD]|\xCD\x8F|\xD8\x9C|\xE1\x85[\x9F\xA0]|\xE1\xA0\x8E|\xE2\x80[\x8B-\x8F\xA8-\xAE]|\xE2\x81[\xA0-\xAF]|\xE2\xA0\x80|\xE3\x85\xA4|\xEF\xB8[\x80-\x8F]|\xEF\xBB\xBF|\xEF\xBE\xA0|\xEF\xBF[\xB9-\xBB]|\xF3\xA0[\x80-\x81][\x80-\xBF]|\xF3\xA0[\x84-\x87][\x80-\xBF]'
RP_UTF8_OK='[\x00-\x7F]|[\xC2-\xDF][\x80-\xBF]|\xE0[\xA0-\xBF][\x80-\xBF]|[\xE1-\xEC\xEE\xEF][\x80-\xBF]{2}|\xED[\x80-\x9F][\x80-\xBF]|\xF0[\x90-\xBF][\x80-\xBF]{2}|[\xF1-\xF3][\x80-\xBF]{3}|\xF4[\x80-\x8F][\x80-\xBF]{2}'

# rp_strip: drop NUL and every byte sequence that is not valid UTF-8 first (so that removing a control
# byte can never glue the pieces of a banned sequence back together), then the invisible characters,
# then the ASCII control characters. Keeps tabs (for TSV files).
rp_strip() {
  tr -d '\000' | iconv -f UTF-8 -t UTF-8 -c 2>/dev/null | LC_ALL=C sed -E \
    -e "s/($RP_INVIS)//g" \
    -e 's/[\x01-\x08\x0B-\x1F\x7F]//g'
}

# rp_clean: rp_strip, and a tab becomes four spaces.
rp_clean() { rp_strip | sed 's/\t/    /g'; }

# rp_capline <n>: cut every line longer than n characters, saying how much was cut.
rp_capline() { awk -v n="$1" '{ if (length($0) > n) $0 = substr($0, 1, n) " [+" (length($0) - n) " chars cut]"; print }'; }

rp_prefix() { sed 's/^/| /'; }

# How many input lines carry control characters, invisible characters or invalid UTF-8 (CR and tab are
# not counted). A line is counted once however many kinds it has.
rp_hidden_lines() {
  local in
  in=$(cat; printf x); in=${in%x}
  {
    printf '%s' "$in" | LC_ALL=C grep -a -n -P "[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]|$RP_INVIS" | cut -d: -f1
    printf '%s' "$in" | LC_ALL=C grep -a -n -v -P "^(?:$RP_UTF8_OK)*$" | cut -d: -f1
  } | sort -un | grep -c . || true
}

# rp_name_lines: file or branch names (PR-authored text), one per input line, as safe "| " lines. Each line
# is judged on its own (a private-key marker in one name cannot swallow the names after it).
rp_name_lines() { rp_clean | LC_ALL=C awk -v mode=stream -v isdiff=0 -v perline=1 "$RP_AWK" | rp_capline 300 | rp_prefix; }

# rp_ci_counts: stdin is gh JSON with statusCheckRollup; prints "<passed> <failed> <pending> <skipped>".
# A neutral conclusion counts as skipped (it is not a pass); an unknown shape counts as pending.
rp_ci_counts() {
  jq -r '
    def cls: if .__typename == "StatusContext"
               then (if .state == "SUCCESS" then "pass" elif (.state == "FAILURE" or .state == "ERROR") then "fail" else "pending" end)
               else (if .status != "COMPLETED" then "pending"
                     elif .conclusion == "SUCCESS" then "pass"
                     elif (.conclusion == "SKIPPED" or .conclusion == "NEUTRAL") then "skipped" else "fail" end) end;
    (.statusCheckRollup // []) | map(cls) as $c
    | [($c | map(select(. == "pass")) | length), ($c | map(select(. == "fail")) | length),
       ($c | map(select(. == "pending")) | length), ($c | map(select(. == "skipped")) | length)] | join(" ")'
}

# rp_ci_word <passed> <failed> <pending> <skipped>: red | pending | green | skipped | none
rp_ci_word() {
  if [ "$2" -gt 0 ]; then echo red
  elif [ "$3" -gt 0 ]; then echo pending
  elif [ "$1" -gt 0 ]; then echo green
  elif [ "$4" -gt 0 ]; then echo skipped
  else echo none; fi
}

# rp_state_get <workdir> <KEY>: read one KEY=value from state.env without sourcing it.
rp_state_get() {
  awk -F= -v k="$2" '$1 == k { sub(/^[^=]*=/, ""); print; exit }' "$1/state.env"
}

# rp_workdir_ok <dir>: a directory this skill created (marker file + state.env).
rp_workdir_ok() {
  [ -n "${1:-}" ] && [ -d "$1" ] && [ -f "$1/.review-pr-workdir" ] && [ -f "$1/state.env" ]
}

# rp_diff_progress <workdir>: prints "<lines read> <first unread line, 0 if none>" from read.log
rp_diff_progress() {
  awk -F'\t' -v total="$(rp_state_get "$1" DIFF_LINES)" '
    $1 == "diff" { for (i = $2; i <= $3; i++) c[i] = 1 }
    END { n = 0; first = 0; for (i = 1; i <= total; i++) { if (c[i]) n++; else if (!first) first = i } print n, first }
  ' "$1/read.log" 2>/dev/null || echo "0 1"
}

# The one awk program behind redaction, windowing and the secret scan, so all three always agree.
#   mode=scan    print "line<TAB>kind<TAB>added|existing" for every suspect line (never the value)
#   mode=stream  print every line, credentials redacted
#   mode=window  print lines start..start+count-1 (stopping at maxchars), each as "| text",
#                credentials redacted and long lines wrapped (cut only past hardmax); counts and the
#                numbers of lines that were cut or hidden go to stderr as "END last cut" + one per line
# perline=1: every line is judged alone (used for lists of names)
# isdiff=1: a line is "added" only when it starts with "+" and is not a "+++" file header (a "+++"
# line inside a hunk is added content).
# A private-key block is hidden up to its END line; a block that never ends (it is closed at the next
# file or hunk, after 100 lines, or at the end of the window) is recorded as "hidden, not verified".
# sops ciphertext (ENC[...]) is shown as ENC[..] and does not stop the rest of the line being checked.
read -r -d '' RP_AWK <<'RPAWK' || true
function sub_all(s, re, rep, ci,   out, t) {
  out = ""
  while (1) {
    t = ci ? tolower(s) : s
    if (!match(t, re) || RLENGTH == 0) break
    out = out substr(s, 1, RSTART - 1) rep
    s = substr(s, RSTART + RLENGTH)
  }
  return out s
}
function scan_line(line,    i) {
  nk = 0
  for (i = 1; i <= n; i++) {
    if (match(CI[i] ? tolower(line) : line, P[i])) { nk++; KK[nk] = K[i]; KI[nk] = i }
  }
}
function close_key(terminated) {
  if (!terminated && blk != "") { cutlines = cutlines blk; cut += blkn }
  inkey = 0; blk = ""; blkn = 0; keylines = 0
}
BEGIN {
  n = 0
  P[++n] = "AKIA[0-9A-Z]{16}|ASIA[0-9A-Z]{16}";                                  K[n] = "aws-access-key-id"; CI[n] = 0
  P[++n] = "gh[pousr]_[A-Za-z0-9]{30,}";                                         K[n] = "github-token"; CI[n] = 0
  P[++n] = "github_pat_[A-Za-z0-9_]{40,}";                                       K[n] = "github-token"; CI[n] = 0
  P[++n] = "glpat-[A-Za-z0-9_-]{20,}";                                           K[n] = "gitlab-token"; CI[n] = 0
  P[++n] = "xox[abprs]-[A-Za-z0-9-]{10,}";                                       K[n] = "slack-token"; CI[n] = 0
  P[++n] = "(^|[^A-Za-z0-9])sk-[A-Za-z0-9_-]{20,}";                              K[n] = "api-key"; CI[n] = 0
  P[++n] = "(^|[^A-Za-z0-9])[sr]k_(live|test)_[A-Za-z0-9]{16,}";                 K[n] = "stripe-key"; CI[n] = 0
  P[++n] = "AIza[0-9A-Za-z_-]{35}";                                              K[n] = "google-api-key"; CI[n] = 0
  P[++n] = "eyJ[A-Za-z0-9_-]{8,}[.]eyJ[A-Za-z0-9_-]{8,}[.][A-Za-z0-9_-]{8,}";    K[n] = "jwt"; CI[n] = 0
  P[++n] = "https://discord(app)?[.]com/api/webhooks/[0-9]+/[A-Za-z0-9_-]+";     K[n] = "discord-webhook"; CI[n] = 0
  P[++n] = "tskey-[a-z]+-[A-Za-z0-9]{10,}";                                      K[n] = "tailscale-key"; CI[n] = 0
  P[++n] = "AGE-SECRET-KEY-1[A-Z0-9]{50,}";                                      K[n] = "age-secret-key"; CI[n] = 0
  P[++n] = "[$](6|5|y|2[aby])[$][A-Za-z0-9./$,=_-]{20,}";                        K[n] = "password-hash"; CI[n] = 0
  P[++n] = "://[^/@[:space:]:]+:[^/@[:space:]]{3,}@";                            K[n] = "url-with-password"; CI[n] = 0
  P[++n] = "authorization:[[:space:]]*(bearer|basic|token)[[:space:]]+[A-Za-z0-9._~+/=-]{16,}"; K[n] = "authorization-header"; CI[n] = 1
  P[++n] = "privatekey[[:space:]]*=[[:space:]]*[A-Za-z0-9+/]{42}=";              K[n] = "wireguard-key"; CI[n] = 1
  P[++n] = "(secret|password|passwd|token|api_?key|apikey|api-key)[\"']?[[:space:]]*[:=][[:space:]]*[\"']?[A-Za-z0-9+=_.-][A-Za-z0-9+/=_.-]{15,}"; K[n] = "credential-assignment"; CI[n] = 1
  inkey = 0; last = 0; chars = 0; cut = 0; blk = ""; blkn = 0; keylines = 0; inhunk = 0
  endkey = "-----END [A-Z0-9 ]*PRIVATE KEY( BLOCK)?-----"
  beginkey = "-----BEGIN [A-Z0-9 ]*PRIVATE KEY( BLOCK)?-----"
  if (hardmax == 0) hardmax = 10000
  if (slack == 0) slack = 100
}
{
  line = $0
  if (perline) { inkey = 0; blk = ""; blkn = 0; keylines = 0 }
  gsub(/ENC\[[^]]*\]/, "ENC[..]", line)
  if (isdiff) {
    if (line ~ /^diff --git /) { inhunk = 0; if (inkey) close_key(0) }
    else if (line ~ /^@@ /) { inhunk = 1; if (inkey) close_key(0) }
  }
  whole = 0; kind = ""; nk = 0
  if (inkey) {
    whole = 1; kind = "private-key-body"; keylines++
    if (line ~ endkey) close_key(1)
    else if (keylines >= 100) { if (NR >= start) { blk = blk NR "\n"; blkn++ } close_key(0); next_is_closed = 1 }
  } else if (line ~ beginkey) {
    whole = 1; kind = "private-key"
    if (line !~ endkey) { inkey = 1; keylines = 0; blk = ""; blkn = 0 }
  } else if (mode == "scan" || NR >= start || mode == "stream") {
    scan_line(line)
  }
  if (mode == "scan") {
    added = 0
    if (isdiff) added = (substr(line, 1, 1) == "+" && (inhunk || substr(line, 1, 3) != "+++"))
    if (whole && kind == "private-key") printf "%d\t%s\t%s\n", NR, kind, (added ? "added" : "existing")
    else if (!whole) for (j = 1; j <= nk; j++) printf "%d\t%s\t%s\n", NR, KK[j], (added ? "added" : "existing")
    next
  }
  out = line
  if (whole) out = "[REDACTED: private key material]"
  else for (j = 1; j <= nk; j++) out = sub_all(out, P[KI[j]], "[REDACTED:" KK[j] "]", CI[KI[j]])
  if (mode == "stream") { print out; next }
  if (NR < start) next
  if (NR >= start + count) exit
  if (length(out) > hardmax) { out = substr(out, 1, hardmax) " [+" (length(out) - hardmax) " chars cut]"; cut++; cutlines = cutlines NR "\n" }
  len = length(out)
  nseg = int((len + (maxline - slack) - 1) / (maxline - slack)); if (nseg < 1) nseg = 1    # an upper bound
  need = len + nseg * 12
  if (chars > 0 && chars + need > maxchars) exit
  pos = 1; firstrow = 1
  while (1) {
    take = maxline
    if (len - pos + 1 > maxline) {        # a long line: break after a space near the end of the row, so words stay whole
      k = 0
      for (q = maxline; q > maxline - slack; q--) if (substr(out, pos + q - 1, 1) == " ") { k = q; break }
      if (k > 0) take = k
    }
    print (firstrow ? "| " : "| [cont] ") substr(out, pos, take)
    pos += take; firstrow = 0
    if (pos > len) break
  }
  chars += need
  last = NR
  if (whole && inkey) { blk = blk NR "\n"; blkn++ }
}
END {
  if (mode == "window") {
    if (inkey && blk != "") { cutlines = cutlines blk; cut += blkn }
    printf "END %d %d\n", last, cut > "/dev/stderr"
    printf "%s", cutlines > "/dev/stderr"
  }
}
RPAWK

# rp_redact_stream: stdin -> stdout, credentials replaced by [REDACTED:kind]
rp_redact_stream() { LC_ALL=C awk -v mode=stream -v isdiff=0 "$RP_AWK"; }