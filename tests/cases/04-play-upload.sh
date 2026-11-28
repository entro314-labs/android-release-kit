# shellcheck shell=bash
# play-upload.sh against the curl stub: the edit sequence, validate-only, cleanup, argument rules.
U="$ROOT/upload"; mkdir -p "$U"; CC="$STUB_STATE/curl.calls"; PUTF="$STUB_STATE/curl.put"
mk_aab "$U/app.aab" com.example.app 42 1.4.0 "$FX/upload.jks" upload
echo "mapping" > "$U/mapping.txt"; printf 'Fixes and improvements.\n' > "$U/notes.txt"
API=https://androidpublisher.googleapis.com/androidpublisher/v3/applications/com.example.app
UP=https://androidpublisher.googleapis.com/upload/androidpublisher/v3/applications/com.example.app
rm -f "$CC"
run env PLAY_ACCESS_TOKEN=tok "$SH" "$SCRIPTS/play-upload.sh" "$U/app.aab" --track internal --mapping "$U/mapping.txt" --notes "$U/notes.txt"
expected="POST $API/edits
POST $UP/edits/edit-1/bundles?uploadType=media
POST $UP/edits/edit-1/apks/42/deobfuscationFiles/proguard?uploadType=media
PUT $API/edits/edit-1/tracks/internal
POST $API/edits/edit-1:validate
POST $API/edits/edit-1:commit"
[[ $RC == 0 && "$(cat "$CC")" == "$expected" ]]
check "publish: insert, bundle, mapping, track, validate, commit (package read from the bundle)"
python3 - "$PUTF" <<'PY'
import json, sys
t = json.load(open(sys.argv[1]))
r = t["releases"][0]
assert t["track"] == "internal" and r["versionCodes"] == ["42"] and r["status"] == "completed", t
assert r["releaseNotes"] == [{"language": "en-US", "text": "Fixes and improvements."}], r
assert "userFraction" not in r
PY
check "track body: versionCodes, completed, release notes"
rm -f "$CC"
run env PLAY_ACCESS_TOKEN=tok "$SH" "$SCRIPTS/play-upload.sh" "$U/app.aab" --track production --rollout 0.1 --package com.example.app --validate-only
[[ $RC == 0 && "$(tail -n 1 "$CC")" == "DELETE $API/edits/edit-1" ]] && ! grep -q ':commit' "$CC" && \
  python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))["releases"][0]; sys.exit(0 if r["status"]=="inProgress" and r["userFraction"]==0.1 else 1)' "$PUTF"
check "--validate-only with --rollout: inProgress at 0.1, validated, edit deleted, no commit"
rm -f "$CC"
run env PLAY_ACCESS_TOKEN=tok "$SH" "$SCRIPTS/play-upload.sh" "$U/app.aab" --track beta --package com.example.app --changes-not-sent-for-review
[[ $RC == 0 && "$(tail -n 1 "$CC")" == "POST $API/edits/edit-1:commit?changesNotSentForReview=true" ]]
check "--changes-not-sent-for-review on the commit"
rm -f "$CC"
run env PLAY_ACCESS_TOKEN=tok STUB_CURL_FAIL=/bundles "$SH" "$SCRIPTS/play-upload.sh" "$U/app.aab" --track internal --package com.example.app
[[ $RC == 1 && "$ERR" == *"does not have permission"* && "$ERR" == *"HTTP 403"* && "$(tail -n 1 "$CC")" == "DELETE $API/edits/edit-1" ]]
check "failed upload: Google's error shown, edit deleted"
run env PLAY_ACCESS_TOKEN=tok "$SH" "$SCRIPTS/play-upload.sh" "$U/app.aab" --track internal --package x --status inProgress
[[ $RC == 1 && "$ERR" == *"needs --rollout"* ]]
check "inProgress without a rollout fraction: refused"
run env PLAY_ACCESS_TOKEN=tok "$SH" "$SCRIPTS/play-upload.sh" "$U/app.aab" --track internal --package x --rollout 1
[[ $RC == 1 && "$ERR" == *"between 0 and 1"* ]]
check "rollout 1: refused (use completed)"
run env PLAY_ACCESS_TOKEN=tok "$SH" "$SCRIPTS/play-upload.sh" "$U/app.aab" --track internal --package x --status completed --rollout 0.5
[[ $RC == 1 && "$ERR" == *"needs --status inProgress or halted"* ]]
check "completed with a rollout: refused"
python3 -c 'print("x" * 501)' > "$U/long.txt"; rm -f "$CC"
run env PLAY_ACCESS_TOKEN=tok "$SH" "$SCRIPTS/play-upload.sh" "$U/app.aab" --track internal --package com.example.app --notes "$U/long.txt"
[[ $RC == 1 && "$ERR" == *"501 characters"* && "$(tail -n 1 "$CC")" == "DELETE $API/edits/edit-1" ]]
check "notes over 500 characters: refused, edit deleted"
