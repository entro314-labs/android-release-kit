# shellcheck shell=bash
# build-android.sh against the gradlew stand-in: injected signing, versions, outputs, refusals.
B="$ROOT/build"; P="$B/project"; mkdir -p "$P"; cp "$TESTS/stubs/gradlew" "$P/gradlew"
KEYS=(ANDROID_KEYSTORE_PATH="$FX/upload.jks" ANDROID_KEYSTORE_PASSWORD=storepass1 ANDROID_KEY_ALIAS=upload ANDROID_KEY_PASSWORD=storepass1)
GA="$STUB_STATE/gradlew.args"
run env "${KEYS[@]}" "$SH" "$SCRIPTS/build-android.sh" --project "$P" --out "$B/out" --version-code 42 --version-name 1.4.0
[[ $RC == 0 && "$(last_line "$OUT")" == "$B/out/app-release.aab" && -f "$B/out/mapping.txt" && "$ERR" == *"1.4.0 (42), signed by CN=Example Upload"* ]]
check "builds, copies the bundle and mapping, verifies, prints the path"
[[ "$(sed -n 1p "$GA")" == ":app:bundleRelease" ]] && grep -qx -- -PversionCode=42 "$GA" && grep -qx -- -PversionName=1.4.0 "$GA"
check "gradle task and version properties"
! grep -q storepass1 "$GA" && [[ "$(cat "$STUB_STATE/gradlew.signing-env")" == 4 ]]
check "signing reaches gradle through the environment, never the command line"
run env "${KEYS[@]}" "$SH" "$SCRIPTS/build-android.sh" --project "$P" --out "$B/flavor" --variant prodRelease --module app
[[ $RC == 0 && "$(sed -n 1p "$GA")" == ":app:bundleProdRelease" && -f "$B/flavor/app-prodRelease.aab" ]]
check "flavor variant: bundleProdRelease and its output directory"
run env "${KEYS[@]}" STUB_LITERAL=1 "$SH" "$SCRIPTS/build-android.sh" --project "$P" --out "$B/literal" --version-code 42
[[ $RC == 1 && "$ERR" == *"versionCode is 1, expected 42"* ]]
check "project that ignores -PversionCode: caught by the read-back"
run env "${KEYS[@]}" STUB_DEBUG_KEYSTORE="$FX/debug.jks" "$SH" "$SCRIPTS/build-android.sh" --project "$P" --out "$B/debug"
[[ $RC == 1 && "$ERR" == *"Android debug key"* ]]
check "build that ends up debug-signed: refused"
run env "${KEYS[@]}" STUB_GRADLE_FAIL=1 "$SH" "$SCRIPTS/build-android.sh" --project "$P" --out "$B/fail"
[[ $RC == 1 && "$ERR" == *"stub failure"* && "$ERR" == *"full log:"* ]]
check "gradle failure: the error lines and the log path"
run "$SH" "$SCRIPTS/build-android.sh" --project "$P" --out "$B/nokeys"
[[ $RC == 1 && "$ERR" == *"missing configuration: ANDROID_KEYSTORE_PATH ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD"* ]]
check "no signing configuration: every missing variable listed"
run env "${KEYS[@]}" "$SH" "$SCRIPTS/build-android.sh" --project "$P" --out "$B/x" --version-code 0
[[ $RC == 1 && "$ERR" == *"positive integer"* ]]
check "versionCode 0: refused"
