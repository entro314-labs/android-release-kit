# shellcheck shell=bash
# verify-android.sh with real JAR signatures and the bundletool stub.
V="$ROOT/verify"; mkdir -p "$V"
mk_aab "$V/good.aab" com.example.app 7 1.2.3 "$FX/upload.jks" upload
run env ANDROID_UPLOAD_CERT_SHA256="$UPLOAD_FP" "$SH" "$SCRIPTS/verify-android.sh" "$V/good.aab" --version-code 7 --version-name 1.2.3 --package com.example.app
[[ $RC == 0 && "$ERR" == *"com.example.app 1.2.3 (7), signed by CN=Example Upload"* ]]
check "upload-key bundle with the expected versions: passes"
run env ANDROID_UPLOAD_CERT_SHA256="$(printf '%s' "$UPLOAD_FP" | tr -d ':' | tr 'A-F' 'a-f')" "$SH" "$SCRIPTS/verify-android.sh" "$V/good.aab"
[[ $RC == 0 ]]
check "fingerprint compared without colons or case"
run env ANDROID_KEYSTORE_PATH="$FX/upload.jks" ANDROID_KEY_ALIAS=upload ANDROID_KEYSTORE_PASSWORD=storepass1 "$SH" "$SCRIPTS/verify-android.sh" "$V/good.aab"
[[ $RC == 0 ]]
check "expected signer taken from the keystore when no fingerprint is set"
mk_aab "$V/other.aab" com.example.app 7 1.2.3 "$FX/other.jks" other
run env ANDROID_UPLOAD_CERT_SHA256="$UPLOAD_FP" "$SH" "$SCRIPTS/verify-android.sh" "$V/other.aab"
[[ $RC == 1 && "$ERR" == *"not the upload key"* ]]
check "another key: refused"
mk_aab "$V/debug.aab" com.example.app 7 1.2.3 "$FX/debug.jks" debug
run env ANDROID_UPLOAD_CERT_SHA256="$UPLOAD_FP" "$SH" "$SCRIPTS/verify-android.sh" "$V/debug.aab"
[[ $RC == 1 && "$ERR" == *"Android debug key"* ]]
check "debug key: refused with the reason"
mk_aab "$V/unsigned.aab" com.example.app 7 1.2.3
run env ANDROID_UPLOAD_CERT_SHA256="$UPLOAD_FP" "$SH" "$SCRIPTS/verify-android.sh" "$V/unsigned.aab"
[[ $RC == 1 && "$ERR" == *"not signed"* ]]
check "unsigned bundle: refused"
cp "$V/good.aab" "$V/extra.aab"; echo extra > "$ROOT/added.txt"; (cd "$ROOT" && zip -q "$V/extra.aab" added.txt)
run env ANDROID_UPLOAD_CERT_SHA256="$UPLOAD_FP" "$SH" "$SCRIPTS/verify-android.sh" "$V/extra.aab"
[[ $RC == 1 && "$ERR" == *"does not cover"* ]]
check "entry added after signing: refused"
run env ANDROID_UPLOAD_CERT_SHA256="$UPLOAD_FP" "$SH" "$SCRIPTS/verify-android.sh" "$V/good.aab" --version-code 8 --version-name 2.0.0 --package com.example.other
[[ $RC == 1 && "$ERR" == *"versionCode is 7, expected 8"*"findProperty('versionCode')"* && "$ERR" == *"versionName is 1.2.3, expected 2.0.0"* && "$ERR" == *"package is com.example.app"* && "$ERR" == *"3 problem(s)"* ]]
check "version and package mismatches: all reported, with the build.gradle fix"
run "$SH" "$SCRIPTS/verify-android.sh" "$V/good.aab"
[[ $RC == 1 && "$ERR" == *"no expected signer"* ]]
check "no expected signer configured: refused"
run env ANDROID_UPLOAD_CERT_SHA256="$UPLOAD_FP" PATH="/usr/bin:/bin" "$SH" "$SCRIPTS/verify-android.sh" "$V/good.aab"
[[ $RC == 1 && "$ERR" == *"bundletool not found"* ]]
check "no bundletool: says how to get it"
