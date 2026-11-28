#!/usr/bin/env bash
# build-android.sh — build a release .aab with the upload key, whatever the project's own signing
# config says, then verify it (verify-android.sh) and print its path.
#
#   build-android.sh --project DIR --out DIR [--module app] [--variant release]
#                    [--version-code N] [--version-name V]
#
#   --project DIR   the Gradle project (holds gradlew): android/ for Capacitor, Expo, React Native
#   --out DIR       receives <module>-<variant>.aab, plus mapping.txt and native-debug-symbols.zip
#                   when the build makes them (for Play's deobfuscation and native crash reports)
#   --module M      application module (default app)
#   --variant V     build variant (default release; a flavor variant such as prodRelease works too)
#   --version-code / --version-name   passed as the Gradle properties versionCode / versionName,
#                   then read back from the bundle. The module's build.gradle must read them
#                   (findProperty('versionCode')); Expo's generated one is set by prepare-android.sh.
#
# Signing: ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD
# (environment or release.env). They reach Gradle as the android.injected.signing.* properties
# through ORG_GRADLE_PROJECT_* environment variables, never on the command line, and override the
# module's signingConfig for this build (the mechanism Android Studio's "Generate Signed Bundle" uses).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib/common.sh
source "$HERE/lib/common.sh"

usage() { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; }

PROJECT="" OUT="" MODULE=app VARIANT=release CODE="" NAME=""
need_val() { [[ $# -ge 2 && -n "$2" ]] || die "$1 needs a value (see --help)"; }
while [[ $# -gt 0 ]]; do
  case "$1" in
    --project)      need_val "$@"; PROJECT="$2"; shift 2 ;;
    --out)          need_val "$@"; OUT="$2"; shift 2 ;;
    --module)       need_val "$@"; MODULE="$2"; shift 2 ;;
    --variant)      need_val "$@"; VARIANT="$2"; shift 2 ;;
    --version-code) need_val "$@"; CODE="$2"; shift 2 ;;
    --version-name) need_val "$@"; NAME="$2"; shift 2 ;;
    -h|--help)      usage; exit 0 ;;
    *)              die "unknown argument: $1 (see --help)" ;;
  esac
done
[[ -n "$PROJECT" && -n "$OUT" ]] || die "--project and --out are required (see --help)"
[[ -x "$PROJECT/gradlew" ]] || die "no executable gradlew in $PROJECT"
[[ -z "$CODE" || "$CODE" =~ ^[1-9][0-9]*$ ]] || die "--version-code must be a positive integer: $CODE"
[[ "$VARIANT" =~ ^[a-z][A-Za-z0-9]*$ ]] || die "--variant must be a Gradle variant name such as release or prodRelease: $VARIANT"
load_env "${RELEASE_ENV:-release.env}"
require_vars ANDROID_KEYSTORE_PATH ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD
[[ -f "$ANDROID_KEYSTORE_PATH" ]] || die "ANDROID_KEYSTORE_PATH not found: $ANDROID_KEYSTORE_PATH"
PROJECT="$(cd "$PROJECT" && pwd)"
KEYSTORE="$(cd "$(dirname "$ANDROID_KEYSTORE_PATH")" && pwd)/$(basename "$ANDROID_KEYSTORE_PATH")"
mkdir -p "$OUT/logs"; OUT="$(cd "$OUT" && pwd)"

task=":$MODULE:bundle$(printf '%s' "${VARIANT:0:1}" | tr '[:lower:]' '[:upper:]')${VARIANT:1}"
props=()
if [[ -n "$CODE" ]]; then props+=("-PversionCode=$CODE"); fi
if [[ -n "$NAME" ]]; then props+=("-PversionName=$NAME"); fi
log "gradle $task (log: $OUT/logs/gradle.log)"
if ! (cd "$PROJECT" && env \
      "ORG_GRADLE_PROJECT_android.injected.signing.store.file=$KEYSTORE" \
      "ORG_GRADLE_PROJECT_android.injected.signing.store.password=$ANDROID_KEYSTORE_PASSWORD" \
      "ORG_GRADLE_PROJECT_android.injected.signing.key.alias=$ANDROID_KEY_ALIAS" \
      "ORG_GRADLE_PROJECT_android.injected.signing.key.password=$ANDROID_KEY_PASSWORD" \
      ./gradlew "$task" ${props[@]+"${props[@]}"} --console=plain) >"$OUT/logs/gradle.log" 2>&1; then
  grep -E -m 20 '(FAILURE|What went wrong|^> |error:)' "$OUT/logs/gradle.log" >&2 || true
  tail -n 20 "$OUT/logs/gradle.log" >&2
  die "gradle $task failed; full log: $OUT/logs/gradle.log"
fi

outputs="$PROJECT/$MODULE/build/outputs"
shopt -s nullglob
bundles=("$outputs/bundle/$VARIANT"/*.aab)
shopt -u nullglob
[[ ${#bundles[@]} -eq 1 ]] || die "expected exactly one .aab in $outputs/bundle/$VARIANT, found ${#bundles[@]}"
aab="$OUT/$MODULE-$VARIANT.aab"
cp "${bundles[0]}" "$aab"
if [[ -f "$outputs/mapping/$VARIANT/mapping.txt" ]]; then cp "$outputs/mapping/$VARIANT/mapping.txt" "$OUT/mapping.txt"; ok "R8 mapping: $OUT/mapping.txt"; fi
if [[ -f "$outputs/native-debug-symbols/$VARIANT/native-debug-symbols.zip" ]]; then
  cp "$outputs/native-debug-symbols/$VARIANT/native-debug-symbols.zip" "$OUT/native-debug-symbols.zip"; ok "native symbols: $OUT/native-debug-symbols.zip"
fi

vargs=()
if [[ -n "$CODE" ]]; then vargs+=(--version-code "$CODE"); fi
if [[ -n "$NAME" ]]; then vargs+=(--version-name "$NAME"); fi
"$HERE/verify-android.sh" "$aab" ${vargs[@]+"${vargs[@]}"} >&2 || die "verification failed for $aab"
printf '%s\n' "$aab"
