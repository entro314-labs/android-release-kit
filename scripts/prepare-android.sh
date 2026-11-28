#!/usr/bin/env bash
# prepare-android.sh — turn a Capacitor, Expo, React Native or native Android project into a Gradle
# project build-android.sh can build, and print its directory.
#
#   prepare-android.sh --stack capacitor|expo|react-native|native [--dir DIR]
#                      [--version-code N] [--version-name V]
#
#   capacitor     npx cap sync android; prints DIR/android
#   expo          npx expo prebuild --platform android; prints DIR/android. Prebuild writes
#                 versionCode/versionName as literals into android/app/build.gradle, so
#                 --version-code/--version-name are written there
#   react-native  nothing to generate; prints DIR/android
#   native        prints DIR (the Gradle project root)
#
# JavaScript dependencies must already be installed (npx --no never downloads a tool). Runs CI=1.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib/common.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

usage() { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; }

STACK="" DIR="." CODE="" NAME=""
need_val() { [[ $# -ge 2 && -n "$2" ]] || die "$1 needs a value (see --help)"; }
while [[ $# -gt 0 ]]; do
  case "$1" in
    --stack)        need_val "$@"; STACK="$2"; shift 2 ;;
    --dir)          need_val "$@"; DIR="$2"; shift 2 ;;
    --version-code) need_val "$@"; CODE="$2"; shift 2 ;;
    --version-name) need_val "$@"; NAME="$2"; shift 2 ;;
    -h|--help)      usage; exit 0 ;;
    *)              die "unknown argument: $1 (see --help)" ;;
  esac
done
case "$STACK" in
  capacitor|expo|react-native|native) ;;
  "") die "--stack is required (capacitor|expo|react-native|native)" ;;
  *)  die "bad --stack: $STACK (capacitor|expo|react-native|native)" ;;
esac
[[ -d "$DIR" ]] || die "--dir not found: $DIR"
DIR="$(cd "$DIR" && pwd)"
if [[ "$STACK" != expo && ( -n "$CODE" || -n "$NAME" ) ]]; then
  die "--version-code/--version-name are for --stack expo only; pass them to build-android.sh"
fi
[[ -z "$CODE" || "$CODE" =~ ^[1-9][0-9]*$ ]] || die "--version-code must be a positive integer: $CODE"
export CI=1

js_tool() {
  need_cmd npx
  (cd "$DIR" && npx --no "$@" >&2) || die "'$*' failed in $DIR (are the JavaScript dependencies installed?)"
}

# set_gradle_line FILE KEYWORD VALUE — replace the single "KEYWORD <literal>" line of a generated
# build.gradle; dies unless exactly one such line exists.
set_gradle_line() {
  local f="$1" kw="$2" val="$3" n tmp
  n="$(grep -cE "^[[:space:]]*${kw}[[:space:]]+[^[:space:]]" "$f" || true)"
  [[ "$n" == 1 ]] || die "$f: expected one '$kw' line, found $n"
  tmp="$(mktemp)"
  awk -v kw="$kw" -v val="$val" '$1 == kw { sub(/[^[:space:]].*/, kw " " val) } { print }' "$f" > "$tmp" && mv "$tmp" "$f"
}

case "$STACK" in
  capacitor)
    [[ -d "$DIR/android" ]] || die "no android/ in $DIR (run npx cap add android once and commit it)"
    js_tool cap sync android
    out="$DIR/android" ;;
  expo)
    js_tool expo prebuild --platform android
    out="$DIR/android"
    gradle="$out/app/build.gradle"
    if [[ -n "$CODE" || -n "$NAME" ]]; then
      [[ -f "$gradle" ]] || die "no $gradle to write the versions into"
      [[ -z "$CODE" ]] || set_gradle_line "$gradle" versionCode "$CODE"
      [[ -z "$NAME" ]] || set_gradle_line "$gradle" versionName "\"$NAME\""
      ok "versions written to android/app/build.gradle: ${NAME:-unchanged} (${CODE:-unchanged})"
    fi ;;
  react-native) out="$DIR/android" ;;
  native) out="$DIR" ;;
esac
[[ -x "$out/gradlew" ]] || die "no executable gradlew in $out"
ok "$STACK project ready: $out"
printf '%s\n' "$out"
