# shellcheck shell=bash
# prepare-android.sh per stack against the npx stub.
Q="$ROOT/prepare"; NC="$STUB_STATE/npx.calls"
mkdir -p "$Q/cap/android"; cp "$TESTS/stubs/gradlew" "$Q/cap/android/gradlew"; rm -f "$NC"
run "$SH" "$SCRIPTS/prepare-android.sh" --stack capacitor --dir "$Q/cap"
[[ $RC == 0 && "$(last_line "$OUT")" == "$Q/cap/android" && "$(cat "$NC")" == "$Q/cap|--no cap sync android" ]]
check "capacitor: cap sync android, android/ printed"
mkdir -p "$Q/expo"; rm -f "$NC"
run "$SH" "$SCRIPTS/prepare-android.sh" --stack expo --dir "$Q/expo" --version-code 12 --version-name 3.1.0
[[ $RC == 0 && "$(last_line "$OUT")" == "$Q/expo/android" && "$(cat "$NC")" == "$Q/expo|--no expo prebuild --platform android" ]] && \
  grep -qx '        versionCode 12' "$Q/expo/android/app/build.gradle" && grep -qx '        versionName "3.1.0"' "$Q/expo/android/app/build.gradle"
check "expo: prebuild, literal versions replaced in place"
printf '        versionCode 5\n' >> "$Q/expo/android/app/build.gradle"
run "$SH" "$SCRIPTS/prepare-android.sh" --stack expo --dir "$Q/expo" --version-code 13
[[ $RC == 1 && "$ERR" == *"expected one 'versionCode' line, found 2"* ]]
check "expo with two versionCode lines: refused instead of guessing"
mkdir -p "$Q/rn/android"; cp "$TESTS/stubs/gradlew" "$Q/rn/android/gradlew"
run "$SH" "$SCRIPTS/prepare-android.sh" --stack react-native --dir "$Q/rn"
[[ $RC == 0 && "$(last_line "$OUT")" == "$Q/rn/android" ]]
check "react-native: android/ printed"
mkdir -p "$Q/native"; cp "$TESTS/stubs/gradlew" "$Q/native/gradlew"
run "$SH" "$SCRIPTS/prepare-android.sh" --stack native --dir "$Q/native"
[[ $RC == 0 && "$(last_line "$OUT")" == "$Q/native" ]]
check "native: the project root printed"
mkdir -p "$Q/nogradle/android"
run "$SH" "$SCRIPTS/prepare-android.sh" --stack react-native --dir "$Q/nogradle"
[[ $RC == 1 && "$ERR" == *"no executable gradlew"* ]]
check "no gradlew: refused"
run "$SH" "$SCRIPTS/prepare-android.sh" --stack capacitor --dir "$Q/cap" --version-code 3
[[ $RC == 1 && "$ERR" == *"for --stack expo only"* ]]
check "versions outside expo: refused (build-android.sh sets them)"
run env STUB_NPX_FAIL=1 "$SH" "$SCRIPTS/prepare-android.sh" --stack capacitor --dir "$Q/cap"
[[ $RC == 1 && "$ERR" == *"JavaScript dependencies installed"* ]]
check "failing cap sync: stops with a hint"
