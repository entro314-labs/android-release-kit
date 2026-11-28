# shellcheck shell=bash
# play_token credential resolution against the gcloud and curl stubs.
A="$ROOT/auth"; mkdir -p "$A"; CC="$STUB_STATE/curl.calls"
printf '#!/bin/bash\nsource "%s/lib/play-auth.sh" && play_token\n' "$SCRIPTS" > "$A/tok"; chmod +x "$A/tok"
run env PLAY_ACCESS_TOKEN=ready "$A/tok"
[[ $RC == 0 && "$OUT" == ready ]]
check "PLAY_ACCESS_TOKEN is used as is"
rm -f "$CC"
run env PLAY_SERVICE_ACCOUNT_EMAIL=deploy@p.iam.gserviceaccount.com "$A/tok"
[[ $RC == 0 && "$OUT" == tok-impersonated && "$(cat "$CC")" == "POST https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/deploy@p.iam.gserviceaccount.com:generateAccessToken" ]]
check "impersonation: gcloud login exchanged at IAM for a Play-scoped token"
printf '{"type":"gcloud_impersonated_service_account","service_account_email":"deploy@p.iam.gserviceaccount.com"}' > "$A/descriptor.json"
run env SUPPLY_JSON_KEY="$A/descriptor.json" "$A/tok"
[[ $RC == 0 && "$OUT" == tok-impersonated ]]
check "SUPPLY_JSON_KEY descriptor selects impersonation"
openssl genrsa -out "$A/k.pem" 2048 2>/dev/null
python3 - "$A/k.pem" "$A/sa.json" <<'PY'
import json, sys
json.dump({"type": "service_account", "client_email": "ci@p.iam.gserviceaccount.com",
           "private_key": open(sys.argv[1]).read(), "token_uri": "https://oauth2.googleapis.com/token"}, open(sys.argv[2], "w"))
PY
run env SUPPLY_JSON_KEY="$A/sa.json" "$A/tok"
form="$(cat "$STUB_STATE/curl.form" 2>/dev/null)"
[[ $RC == 0 && "$OUT" == tok-from-key && "$form" == "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion="*.*.* ]]
check "service-account key: signed JWT exchanged for a token"
jwt="${form#*assertion=}"
python3 - "$jwt" "$A/k.pem" <<'PY'
import base64, json, sys, subprocess, tempfile
h, c, s = sys.argv[1].split(".")
pad = lambda x: x + "=" * (-len(x) % 4)
claims = json.loads(base64.urlsafe_b64decode(pad(c)))
assert claims["iss"] == "ci@p.iam.gserviceaccount.com" and claims["scope"].endswith("/androidpublisher"), claims
assert claims["exp"] - claims["iat"] == 3600
pub = subprocess.run(["openssl", "rsa", "-in", sys.argv[2], "-pubout"], capture_output=True, check=True).stdout
with tempfile.NamedTemporaryFile() as k, tempfile.NamedTemporaryFile() as sig:
    k.write(pub); k.flush(); sig.write(base64.urlsafe_b64decode(pad(s))); sig.flush()
    r = subprocess.run(["openssl", "dgst", "-sha256", "-verify", k.name, "-signature", sig.name], input=(h + "." + c).encode(), capture_output=True)
    assert r.returncode == 0, r.stdout
PY
check "the JWT claims are right and its RS256 signature verifies"
run env STUB_GCLOUD_FAIL=1 PLAY_SERVICE_ACCOUNT_EMAIL=deploy@p.iam.gserviceaccount.com "$A/tok"
[[ $RC == 1 && "$ERR" == *"run gcloud auth login"* ]]
check "no gcloud login: says so"
run "$A/tok"
[[ $RC == 1 && "$ERR" == *"no Google Play credentials"* ]]
check "no credentials: lists the three ways"
printf '{"type":"authorized_user"}' > "$A/user.json"
run env SUPPLY_JSON_KEY="$A/user.json" "$A/tok"
[[ $RC == 1 && "$ERR" == *"unsupported type 'authorized_user'"* ]]
check "unsupported JSON credential type: refused"
