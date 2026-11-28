#!/usr/bin/env bash
# play-upload.sh — publish an .aab to a Google Play track through the Play Developer API (edits):
# insert an edit, upload the bundle (and the R8 mapping), set the track release, validate, commit.
# Any failure deletes the edit, so nothing half-done is left open in Play Console.
#
#   play-upload.sh FILE.aab --track TRACK [--package ID] [--status S] [--rollout F] [--mapping FILE]
#                  [--notes FILE --notes-language L] [--release-name NAME]
#                  [--changes-not-sent-for-review] [--validate-only]
#
#   --track        internal, alpha, beta, production, or a closed-testing track name
#   --package      application ID (default PACKAGE_NAME; else read from the bundle with bundletool)
#   --status       completed (default), draft, inProgress or halted
#   --rollout F    user fraction 0 < F < 1; only with inProgress (the default when --rollout is given) or halted
#   --mapping      R8/ProGuard mapping.txt, uploaded as the bundle's deobfuscation file
#   --notes        release notes text file (max 500 characters per language, Play's limit) in
#                  --notes-language (default en-US)
#   --changes-not-sent-for-review   commit without sending the changes for review (Play requires it
#                  for apps whose changes are managed manually in Play Console)
#   --validate-only  everything up to edits.validate, then delete the edit: nothing is published
#
# Credentials: scripts/lib/play-auth.sh (PLAY_ACCESS_TOKEN, PLAY_SERVICE_ACCOUNT_EMAIL or SUPPLY_JSON_KEY).
# The API only works for an app that already has one release uploaded through Play Console.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib/play-auth.sh
source "$HERE/lib/play-auth.sh"

usage() { sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; }

API="https://androidpublisher.googleapis.com/androidpublisher/v3/applications"
UPLOAD="https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications"

FILE="" TRACK="" PKG="" STATUS="" ROLLOUT="" MAPPING="" NOTES="" LANG_="en-US" NAME="" NO_REVIEW=0 VALIDATE_ONLY=0
need_val() { [[ $# -ge 2 && -n "$2" ]] || die "$1 needs a value (see --help)"; }
while [[ $# -gt 0 ]]; do
  case "$1" in
    --track)          need_val "$@"; TRACK="$2"; shift 2 ;;
    --package)        need_val "$@"; PKG="$2"; shift 2 ;;
    --status)         need_val "$@"; STATUS="$2"; shift 2 ;;
    --rollout)        need_val "$@"; ROLLOUT="$2"; shift 2 ;;
    --mapping)        need_val "$@"; MAPPING="$2"; shift 2 ;;
    --notes)          need_val "$@"; NOTES="$2"; shift 2 ;;
    --notes-language) need_val "$@"; LANG_="$2"; shift 2 ;;
    --release-name)   need_val "$@"; NAME="$2"; shift 2 ;;
    --changes-not-sent-for-review) NO_REVIEW=1; shift ;;
    --validate-only)  VALIDATE_ONLY=1; shift ;;
    -h|--help)        usage; exit 0 ;;
    -*)               die "unknown argument: $1 (see --help)" ;;
    *)                [[ -z "$FILE" ]] || die "one bundle at a time"; FILE="$1"; shift ;;
  esac
done
[[ -n "$FILE" && -n "$TRACK" ]] || { usage >&2; exit 1; }
[[ -f "$FILE" && "$FILE" == *.aab ]] || die "not an existing .aab: $FILE"
if [[ -n "$ROLLOUT" ]]; then
  python3 -c 'import sys; f=float(sys.argv[1]); sys.exit(0 if 0 < f < 1 else 1)' "$ROLLOUT" 2>/dev/null \
    || die "--rollout must be a fraction between 0 and 1 (exclusive): $ROLLOUT"
  STATUS="${STATUS:-inProgress}"
fi
STATUS="${STATUS:-completed}"
case "$STATUS" in
  completed|draft) [[ -z "$ROLLOUT" ]] || die "--rollout needs --status inProgress or halted" ;;
  inProgress|halted) [[ -n "$ROLLOUT" ]] || die "--status $STATUS needs --rollout" ;;
  *) die "bad --status: $STATUS (completed|draft|inProgress|halted)" ;;
esac
if [[ -n "$MAPPING" && ! -f "$MAPPING" ]]; then die "--mapping not found: $MAPPING"; fi
if [[ -n "$NOTES" && ! -f "$NOTES" ]]; then die "--notes not found: $NOTES"; fi
load_env "${RELEASE_ENV:-release.env}"
need_cmd curl python3
PKG="${PKG:-${PACKAGE_NAME:-}}"
if [[ -z "$PKG" ]]; then
  if command -v bundletool >/dev/null 2>&1; then PKG="$(bundletool dump manifest --bundle "$FILE" --xpath /manifest/@package | tail -n 1)"
  elif [[ -n "${BUNDLETOOL_JAR:-}" ]]; then PKG="$(java -jar "$BUNDLETOOL_JAR" dump manifest --bundle "$FILE" --xpath /manifest/@package | tail -n 1)"; fi
fi
[[ -n "$PKG" ]] || die "no package name: pass --package, set PACKAGE_NAME, or install bundletool"

TOKEN="$(play_token)"
BODY="$(mktemp)"
EDIT=""
cleanup() {
  local rc=$?
  if [[ -n "$EDIT" ]]; then
    curl -sS -o /dev/null -X DELETE -H "Authorization: Bearer $TOKEN" "$API/$PKG/edits/$EDIT" || warn "could not delete edit $EDIT"
  fi
  rm -f "$BODY"
  exit "$rc"
}
trap cleanup EXIT

# api METHOD URL [CURL_ARGS...] — authenticated call; the response is in $BODY; dies on non-2xx.
api() {
  local method="$1" url="$2" code
  shift 2
  code="$(curl -sS -o "$BODY" -w '%{http_code}' -X "$method" -H "Authorization: Bearer $TOKEN" "$@" "$url")" \
    || die "$method $url failed (network)"
  if [[ "$code" != 2* ]]; then cat "$BODY" >&2; echo >&2; die "$method ${url#https://androidpublisher.googleapis.com}: HTTP $code"; fi
}
field() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2], ""))' "$BODY" "$1"; }

api POST "$API/$PKG/edits" -H "Content-Type: application/json" --data '{}'
EDIT="$(field id)"; [[ -n "$EDIT" ]] || die "edits.insert returned no id"
log "edit $EDIT for $PKG"

log "uploading $(basename "$FILE")"
api POST "$UPLOAD/$PKG/edits/$EDIT/bundles?uploadType=media" -H "Content-Type: application/octet-stream" --data-binary "@$FILE"
CODE="$(field versionCode)"; [[ -n "$CODE" ]] || die "bundles.upload returned no versionCode"
ok "bundle accepted as versionCode $CODE"

if [[ -n "$MAPPING" ]]; then
  api POST "$UPLOAD/$PKG/edits/$EDIT/apks/$CODE/deobfuscationFiles/proguard?uploadType=media" \
    -H "Content-Type: application/octet-stream" --data-binary "@$MAPPING"
  ok "mapping uploaded for versionCode $CODE"
fi

release="$(python3 - "$TRACK" "$CODE" "$STATUS" "$ROLLOUT" "$NAME" "$NOTES" "$LANG_" <<'PY'
import json, sys
track, code, status, rollout, name, notes, lang = sys.argv[1:8]
rel = {"versionCodes": [code], "status": status}
if rollout:
    rel["userFraction"] = float(rollout)
if name:
    rel["name"] = name
if notes:
    text = open(notes, encoding="utf-8").read().strip()
    if len(text) > 500:
        sys.exit("release notes are %d characters; Play allows 500 per language" % len(text))
    rel["releaseNotes"] = [{"language": lang, "text": text}]
print(json.dumps({"track": track, "releases": [rel]}))
PY
)" || die "cannot build the track release"
api PUT "$API/$PKG/edits/$EDIT/tracks/$TRACK" -H "Content-Type: application/json" --data "$release"
api POST "$API/$PKG/edits/$EDIT:validate"
ok "edit validated: $TRACK, versionCode $CODE, $STATUS${ROLLOUT:+ at $ROLLOUT}"

if (( VALIDATE_ONLY )); then
  log "--validate-only: deleting the edit; nothing was published"
  exit 0   # cleanup deletes the edit
fi
q=""; if (( NO_REVIEW )); then q="?changesNotSentForReview=true"; fi
api POST "$API/$PKG/edits/$EDIT:commit$q"
EDIT=""   # committed: nothing to delete
ok "published versionCode $CODE to $TRACK ($STATUS)"
