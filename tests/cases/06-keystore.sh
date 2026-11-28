# shellcheck shell=bash
# generate-upload-keystore.sh with real keytool.
G="$ROOT/keygen"
run env ANDROID_KEYSTORE_PASSWORD=storepass1 "$SH" "$SCRIPTS/generate-upload-keystore.sh" --out "$G/upload.jks" --alias upload --dname "CN=Gen Test"
fp="$(fp_of "$G/upload.jks" upload 2>/dev/null)"
[[ $RC == 0 && "$(last_line "$OUT")" == "$G/upload.jks" && -n "$fp" && "$ERR" == *"ANDROID_UPLOAD_CERT_SHA256=$fp"* && "$(stat -f %Lp "$G/upload.jks" 2>/dev/null || stat -c %a "$G/upload.jks")" == 600 ]]
check "creates a 600 keystore and prints its certificate SHA-256"
run env ANDROID_KEYSTORE_PASSWORD=storepass1 "$SH" "$SCRIPTS/generate-upload-keystore.sh" --out "$G/upload.jks" --alias upload --dname "CN=Gen Test"
[[ $RC == 1 && "$ERR" == *"refusing to overwrite"* ]]
check "existing keystore: never overwritten"
run "$SH" "$SCRIPTS/generate-upload-keystore.sh" --out "$G/gen.jks" --alias upload --dname "CN=Gen Test"
[[ $RC == 0 && "$ERR" == *"ANDROID_KEYSTORE_PASSWORD="*"it is not saved anywhere"* ]]
check "no password given: one is generated and shown once"
