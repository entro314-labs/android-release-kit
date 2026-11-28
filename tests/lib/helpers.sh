# shellcheck shell=bash
# Helpers for run-all.sh: result bookkeeping and a command runner (same conventions as apple-release-kit).
PASS=0; FAIL=0; FAILED=()
RC=0; OUT=""; ERR=""
section() { printf '\n== %s\n' "$*"; }
# run CMD... — exit code, stdout and stderr land in RC, OUT and ERR.
# shellcheck disable=SC2034 # read by the case files
run() { RC=0; OUT="$("$@" 2>"$ROOT/last.err")" || RC=$?; ERR="$(cat "$ROOT/last.err")"; }
# check DESC — records the exit status of the command just before it.
check() {
  local status=$?
  if (( status == 0 )); then PASS=$((PASS + 1)); printf 'PASS %s\n' "$1"
  else FAIL=$((FAIL + 1)); FAILED+=("${CASE:-?}: $1"); printf 'FAIL %s\n' "$1"; printf 'rc=%s\n%s\n' "$RC" "$ERR" | tail -n 10 | sed 's/^/    | /'; fi
}
last_line() { printf '%s\n' "${1##*$'\n'}"; }

# mk_keystore FILE ALIAS CN — PKCS12 keystore, password "storepass1" for store and key.
mk_keystore() {
  keytool -genkeypair -noprompt -keystore "$1" -storetype PKCS12 -alias "$2" -keyalg RSA -keysize 2048 \
    -validity 365 -dname "CN=$3" -storepass storepass1 -keypass storepass1 >/dev/null 2>&1
}
# fp_of FILE ALIAS — SHA-256 of the alias's certificate.
fp_of() { keytool -list -v -keystore "$1" -alias "$2" -storepass storepass1 | awk '$1 == "SHA256:" { print $2; exit }'; }

# mk_aab OUT PACKAGE CODE NAME [KEYSTORE ALIAS] — a fake bundle: a zip with the manifest values in
# kit-fixture.txt (read by the bundletool stub), JAR-signed with the keystore when one is given.
mk_aab() {
  local out="$1" d
  d="$(mktemp -d)"; mkdir -p "$d/base/manifest"
  echo manifest > "$d/base/manifest/AndroidManifest.xml"
  printf 'package=%s\nversionCode=%s\nversionName=%s\n' "$2" "$3" "$4" > "$d/kit-fixture.txt"
  rm -f "$out"; (cd "$d" && zip -qr "$out" .); rm -rf "$d"
  if [[ -n "${5:-}" ]]; then jarsigner -keystore "$5" -storepass storepass1 -keypass storepass1 "$out" "$6" >/dev/null 2>&1; fi
}
