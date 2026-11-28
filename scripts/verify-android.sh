#!/usr/bin/env bash
# verify-android.sh — check a release .aab the way Google Play receives it: signed by the upload key
# (never the debug key), every entry covered by the signature, with the expected package,
# versionCode and versionName.
#
#   verify-android.sh FILE.aab [--version-code N] [--version-name V] [--package ID]
#
# Expected signer, one of (ANDROID_UPLOAD_CERT_SHA256 wins):
#   ANDROID_UPLOAD_CERT_SHA256   SHA-256 of the upload certificate (colons and case ignored)
#   ANDROID_KEYSTORE_PATH + ANDROID_KEY_ALIAS + ANDROID_KEYSTORE_PASSWORD   the upload keystore
# Manifest values are read with bundletool (on PATH, or BUNDLETOOL_JAR=/path/bundletool-all.jar).
# Values come from the environment or release.env; flags win. Exits non-zero on any mismatch.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

usage() { sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; }

FILE="" WANT_CODE="" WANT_NAME="" WANT_PKG=""
need_val() { [[ $# -ge 2 && -n "$2" ]] || die "$1 needs a value (see --help)"; }
while [[ $# -gt 0 ]]; do
  case "$1" in
    --version-code) need_val "$@"; WANT_CODE="$2"; shift 2 ;;
    --version-name) need_val "$@"; WANT_NAME="$2"; shift 2 ;;
    --package)      need_val "$@"; WANT_PKG="$2"; shift 2 ;;
    -h|--help)      usage; exit 0 ;;
    -*)             die "unknown argument: $1 (see --help)" ;;
    *)              [[ -z "$FILE" ]] || die "one file at a time"; FILE="$1"; shift ;;
  esac
done
[[ -n "$FILE" ]] || { usage >&2; exit 1; }
[[ -f "$FILE" ]] || die "not found: $FILE"
[[ "$FILE" == *.aab ]] || die "$FILE: expected an Android App Bundle (.aab)"
load_env "${RELEASE_ENV:-release.env}"
need_cmd keytool jarsigner

# BT: bundletool from PATH, else java -jar BUNDLETOOL_JAR.
if command -v bundletool >/dev/null 2>&1; then BT=(bundletool)
elif [[ -n "${BUNDLETOOL_JAR:-}" ]]; then
  [[ -f "$BUNDLETOOL_JAR" ]] || die "BUNDLETOOL_JAR not found: $BUNDLETOOL_JAR"
  need_cmd java; BT=(java -jar "$BUNDLETOOL_JAR")
else die "bundletool not found: install it (brew install bundletool) or set BUNDLETOOL_JAR to bundletool-all-<version>.jar"; fi
manifest() { "${BT[@]}" dump manifest --bundle "$FILE" --xpath "$1" 2>/dev/null | tr -d '\r' | tail -n 1; }

fails=()
# --- signature: JAR signing covers every entry, exactly one signer
out="$(jarsigner -verify "$FILE" 2>&1)" || true
if [[ "$out" != *"jar verified."* ]]; then
  fails+=("not signed (jarsigner: $(printf '%s' "$out" | head -n 1))")
elif [[ "$out" == *"unsigned entries"* ]]; then
  fails+=("contains entries the signature does not cover")
fi
certs="$(keytool -printcert -jarfile "$FILE" 2>&1)" || certs=""
owner="$(printf '%s\n' "$certs" | awk -F': ' '/^Owner:/ { print $2; exit }')"
got_fp="$(printf '%s\n' "$certs" | awk '$1 == "SHA256:" { print $2 }')"
if [[ -z "$got_fp" ]]; then fails+=("no signer certificate found")
elif [[ "$(printf '%s\n' "$got_fp" | wc -l | tr -d ' ')" != 1 ]]; then fails+=("more than one signer certificate")
fi
case "$owner" in *"CN=Android Debug"*) fails+=("signed with the Android debug key ($owner): the release signing config did not apply") ;; esac

want_fp=""
if [[ -n "${ANDROID_UPLOAD_CERT_SHA256:-}" ]]; then
  want_fp="$ANDROID_UPLOAD_CERT_SHA256"
elif [[ -n "${ANDROID_KEYSTORE_PATH:-}" && -n "${ANDROID_KEY_ALIAS:-}" && -n "${ANDROID_KEYSTORE_PASSWORD:-}" ]]; then
  ks="$(keytool -list -v -keystore "$ANDROID_KEYSTORE_PATH" -alias "$ANDROID_KEY_ALIAS" -storepass:env ANDROID_KEYSTORE_PASSWORD 2>&1)" \
    || die "cannot read alias $ANDROID_KEY_ALIAS from $ANDROID_KEYSTORE_PATH: $(printf '%s' "$ks" | head -n 1)"
  want_fp="$(printf '%s\n' "$ks" | awk '$1 == "SHA256:" { print $2; exit }')"
else
  die "no expected signer: set ANDROID_UPLOAD_CERT_SHA256, or ANDROID_KEYSTORE_PATH + ANDROID_KEY_ALIAS + ANDROID_KEYSTORE_PASSWORD"
fi
if [[ -n "$got_fp" && "$(norm_fp "$got_fp")" != "$(norm_fp "$want_fp")" ]]; then
  fails+=("signed by $owner (SHA-256 $got_fp), not the upload key (SHA-256 $want_fp)")
fi

# --- manifest
got_pkg="$(manifest /manifest/@package)"
got_code="$(manifest /manifest/@android:versionCode)"
got_name="$(manifest /manifest/@android:versionName)"
[[ -n "$got_pkg" && -n "$got_code" ]] || fails+=("bundletool could not read the manifest")
if [[ -n "$WANT_PKG" && "$got_pkg" != "$WANT_PKG" ]]; then fails+=("package is $got_pkg, expected $WANT_PKG"); fi
if [[ -n "$WANT_CODE" && "$got_code" != "$WANT_CODE" ]]; then
  fails+=("versionCode is $got_code, expected $WANT_CODE (the module's build.gradle must read the Gradle property: versionCode (findProperty('versionCode') ?: 1) as Integer; Expo: prepare-android.sh --version-code)")
fi
if [[ -n "$WANT_NAME" && "$got_name" != "$WANT_NAME" ]]; then
  fails+=("versionName is $got_name, expected $WANT_NAME (read findProperty('versionName') in build.gradle; Expo: prepare-android.sh --version-name)")
fi

if (( ${#fails[@]} > 0 )); then
  for f in "${fails[@]}"; do printf '  - %s\n' "$f" >&2; done
  die "$(basename "$FILE"): ${#fails[@]} problem(s)"
fi
ok "$(basename "$FILE"): $got_pkg $got_name ($got_code), signed by $owner"
