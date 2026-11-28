#!/usr/bin/env bash
# play-auth.sh — Google Play Developer API access token, shared by play-upload.sh and the Fastfile
# template. Source it, then: token="$(play_token)".
#
# Credentials, first match wins:
#   PLAY_ACCESS_TOKEN            a ready token with the androidpublisher scope (CI: from
#                                google-github-actions/auth with token_format: access_token)
#   PLAY_SERVICE_ACCOUNT_EMAIL   keyless: impersonate this service account with the active gcloud
#                                login (needs roles/iam.serviceAccountTokenCreator on it)
#   SUPPLY_JSON_KEY              path to a JSON file: a service-account key ("type": "service_account"),
#                                or a non-secret descriptor {"type": "gcloud_impersonated_service_account",
#                                "service_account_email": "..."} that selects impersonation
# The service account must be invited in Play Console (Users and permissions) with release rights.

# shellcheck source-path=SCRIPTDIR source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

PLAY_SCOPE="https://www.googleapis.com/auth/androidpublisher"

# _play_post URL BODY [CURL_ARGS...] — POST, print the response body; die on a non-2xx status.
_play_post() {
  local url="$1" body="$2" out code
  shift 2
  out="$(mktemp)"
  code="$(curl -sS -o "$out" -w '%{http_code}' -X POST "$@" --data "$body" "$url")" || { rm -f "$out"; die "POST $url failed (network)"; }
  if [[ "$code" != 2* ]]; then cat "$out" >&2; rm -f "$out"; die "POST $url: HTTP $code"; fi
  cat "$out"; rm -f "$out"
}

# _play_token_impersonated EMAIL — gcloud login → IAM generateAccessToken with the Play scope.
# (gcloud auth print-access-token has no --scopes flag, so the scope is requested from IAM.)
_play_token_impersonated() {
  local sa="$1" src resp
  need_cmd gcloud curl python3
  src="$(gcloud auth print-access-token --quiet)" || die "gcloud auth print-access-token failed (run gcloud auth login)"
  [[ -n "$src" ]] || die "gcloud returned an empty access token"
  resp="$(_play_post "https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/$sa:generateAccessToken" \
    "{\"scope\":[\"$PLAY_SCOPE\"],\"lifetime\":\"3600s\"}" \
    -H "Authorization: Bearer $src" -H "Content-Type: application/json")"
  printf '%s' "$resp" | python3 -c 'import json,sys; t=json.load(sys.stdin).get("accessToken",""); print(t) if t else sys.exit("IAM returned no accessToken")'
}

# _play_token_from_key FILE — OAuth 2.0 JWT bearer grant signed with the service-account key.
_play_token_from_key() {
  local key="$1" email token_uri pem header claims now unsigned sig resp
  need_cmd openssl curl python3
  email="$(json_get "$key" client_email)"; token_uri="$(json_get "$key" token_uri)"
  [[ -n "$email" ]] || die "SUPPLY_JSON_KEY has no client_email"
  token_uri="${token_uri:-https://oauth2.googleapis.com/token}"
  pem="$(mktemp)"; chmod 600 "$pem"
  python3 -c 'import json,sys; sys.stdout.write(json.load(open(sys.argv[1]))["private_key"])' "$key" > "$pem" \
    || { rm -f "$pem"; die "SUPPLY_JSON_KEY has no private_key"; }
  now="$(date +%s)"
  b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
  header="$(printf '%s' '{"alg":"RS256","typ":"JWT"}' | b64url)"
  claims="$(printf '{"iss":"%s","scope":"%s","aud":"%s","iat":%s,"exp":%s}' "$email" "$PLAY_SCOPE" "$token_uri" "$now" "$((now + 3600))" | b64url)"
  unsigned="$header.$claims"
  sig="$(printf '%s' "$unsigned" | openssl dgst -sha256 -sign "$pem" | b64url)" || { rm -f "$pem"; die "signing the token request failed"; }
  rm -f "$pem"
  resp="$(_play_post "$token_uri" "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=$unsigned.$sig" \
    -H "Content-Type: application/x-www-form-urlencoded")"
  printf '%s' "$resp" | python3 -c 'import json,sys; t=json.load(sys.stdin).get("access_token",""); print(t) if t else sys.exit("the token endpoint returned no access_token")'
}

# play_token — print an access token for the Google Play Developer API (see the header).
play_token() {
  local sa="${PLAY_SERVICE_ACCOUNT_EMAIL:-}" key="${SUPPLY_JSON_KEY:-}" type
  if [[ -n "${PLAY_ACCESS_TOKEN:-}" ]]; then printf '%s\n' "$PLAY_ACCESS_TOKEN"; return 0; fi
  if [[ -z "$sa" && -n "$key" ]]; then
    [[ -f "$key" ]] || die "SUPPLY_JSON_KEY not found: $key"
    type="$(json_get "$key" type)" || die "SUPPLY_JSON_KEY is not valid JSON: $key"
    case "$type" in
      service_account) _play_token_from_key "$key"; return ;;
      gcloud_impersonated_service_account) sa="$(json_get "$key" service_account_email)"
        [[ -n "$sa" ]] || die "SUPPLY_JSON_KEY ($type) has no service_account_email" ;;
      *) die "SUPPLY_JSON_KEY: unsupported type '$type' (service_account or gcloud_impersonated_service_account)" ;;
    esac
  fi
  [[ -n "$sa" ]] || die "no Google Play credentials: set PLAY_ACCESS_TOKEN, PLAY_SERVICE_ACCOUNT_EMAIL or SUPPLY_JSON_KEY"
  _play_token_impersonated "$sa"
}
