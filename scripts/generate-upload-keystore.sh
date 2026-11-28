#!/usr/bin/env bash
# generate-upload-keystore.sh — create the upload key Google Play App Signing expects, once.
#
#   generate-upload-keystore.sh --out FILE.jks --alias ALIAS --dname "CN=App, O=Company, C=US"
#
# The store and key passwords come from ANDROID_KEYSTORE_PASSWORD / ANDROID_KEY_PASSWORD (generated
# with openssl and printed once when unset). Prints the certificate SHA-256 (ANDROID_UPLOAD_CERT_SHA256)
# and the base64 line for the CI secret. Refuses to overwrite: an upload key can be reset through
# Play Console support, but every build signed with a lost key is unusable until then.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

usage() { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; }
OUTF="" ALIAS="" DNAME=""
need_val() { [[ $# -ge 2 && -n "$2" ]] || die "$1 needs a value (see --help)"; }
while [[ $# -gt 0 ]]; do
  case "$1" in
    --out)   need_val "$@"; OUTF="$2"; shift 2 ;;
    --alias) need_val "$@"; ALIAS="$2"; shift 2 ;;
    --dname) need_val "$@"; DNAME="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done
[[ -n "$OUTF" && -n "$ALIAS" && -n "$DNAME" ]] || { usage >&2; exit 1; }
[[ ! -e "$OUTF" ]] || die "$OUTF exists; refusing to overwrite an upload key"
need_cmd keytool openssl
generated=0
if [[ -z "${ANDROID_KEYSTORE_PASSWORD:-}" ]]; then ANDROID_KEYSTORE_PASSWORD="$(openssl rand -hex 24)"; generated=1; fi
export ANDROID_KEYSTORE_PASSWORD
export ANDROID_KEY_PASSWORD="${ANDROID_KEY_PASSWORD:-$ANDROID_KEYSTORE_PASSWORD}"
mkdir -p "$(dirname "$OUTF")"
keytool -genkeypair -noprompt -keystore "$OUTF" -storetype PKCS12 -alias "$ALIAS" \
  -keyalg RSA -keysize 4096 -validity 10000 -dname "$DNAME" \
  -storepass:env ANDROID_KEYSTORE_PASSWORD -keypass:env ANDROID_KEY_PASSWORD >&2
chmod 600 "$OUTF"
fp="$(keytool -list -v -keystore "$OUTF" -alias "$ALIAS" -storepass:env ANDROID_KEYSTORE_PASSWORD | awk '$1 == "SHA256:" { print $2; exit }')"
ok "upload key: $OUTF (alias $ALIAS)"
printf 'ANDROID_UPLOAD_CERT_SHA256=%s\n' "$fp" >&2
if (( generated )); then printf 'ANDROID_KEYSTORE_PASSWORD=%s   (store it now; it is not saved anywhere)\n' "$ANDROID_KEYSTORE_PASSWORD" >&2; fi
printf 'CI secret ANDROID_KEYSTORE_BASE64: base64 < %s | tr -d "\\n"\n' "$OUTF" >&2
printf '%s\n' "$OUTF"
