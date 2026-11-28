#!/bin/bash
# run-all.sh — offline test suite for ../scripts.
#
#   tests/run-all.sh [--keep]
#
# Real keytool/jarsigner sign and check fake bundles with throwaway keystores; Gradle (a gradlew
# stand-in), bundletool, npx, curl and gcloud are stubbed through PATH, so nothing is built for real,
# no network is used and no credentials are needed. Exits non-zero when any check fails.
set -u -o pipefail
TESTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC2034 # used by the sourced case files
SCRIPTS="$(cd "$TESTS/../scripts" && pwd)"
# shellcheck disable=SC2034
SH=/bin/bash
KEEP=0
case "${1:-}" in --keep) KEEP=1 ;; "") ;; *) echo "usage: run-all.sh [--keep]" >&2; exit 2 ;; esac
for c in keytool jarsigner zip unzip python3 openssl; do
  command -v "$c" >/dev/null 2>&1 || { echo "missing required tool: $c" >&2; exit 2; }
done
ROOT="$(mktemp -d "${TMPDIR:-/tmp}/android-kit-tests.XXXXXX")" || exit 2
ROOT="$(cd "$ROOT" && pwd -P)"
# shellcheck disable=SC2317,SC2329 # called by the EXIT trap (older shellcheck: SC2317)
cleanup() { if (( KEEP )); then echo "kept: $ROOT"; else rm -rf "$ROOT"; fi; }
trap cleanup EXIT
unset ANDROID_KEYSTORE_PATH ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD ANDROID_UPLOAD_CERT_SHA256 \
  BUNDLETOOL_JAR PACKAGE_NAME PLAY_ACCESS_TOKEN PLAY_SERVICE_ACCOUNT_EMAIL SUPPLY_JSON_KEY \
  STUB_LITERAL STUB_DEBUG_KEYSTORE STUB_GRADLE_FAIL STUB_PACKAGE STUB_NPX_FAIL STUB_CURL_FAIL STUB_GCLOUD_FAIL CI
mkdir -p "$ROOT/tmp" "$ROOT/stub"
export TMPDIR="$ROOT/tmp" STUB_STATE="$ROOT/stub" RELEASE_ENV="$ROOT/no-release.env"
export PATH="$TESTS/stubs:$PATH"
cd "$ROOT" || exit 2
# shellcheck source-path=SCRIPTDIR source=lib/helpers.sh
source "$TESTS/lib/helpers.sh"
FX="$ROOT/fixtures"; mkdir -p "$FX"
mk_keystore "$FX/upload.jks" upload "Example Upload"
mk_keystore "$FX/other.jks" other "Someone Else"
mk_keystore "$FX/debug.jks" debug "Android Debug"
# shellcheck disable=SC2034
UPLOAD_FP="$(fp_of "$FX/upload.jks" upload)"
for f in "$TESTS"/cases/*.sh; do
  CASE="$(basename "$f" .sh)"; section "$CASE"
  # shellcheck source=/dev/null
  source "$f"
  # shellcheck disable=SC2181
  if (( $? != 0 )); then FAIL=$((FAIL + 1)); FAILED+=("$CASE: case file did not run to its end"); fi
done
printf '\n== summary: %d passed, %d failed\n' "$PASS" "$FAIL"
if (( FAIL > 0 )); then for f in "${FAILED[@]}"; do printf '  - %s\n' "$f"; done; exit 1; fi
exit 0
