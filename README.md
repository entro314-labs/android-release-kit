# android-release-kit

Release scripts and a reusable GitHub Actions workflow for Android apps on Google Play, whatever
builds them: **Capacitor**, **Expo**, **React Native** or a **native Gradle** project. The kit
builds a release `.aab` signed with your upload key, proves it is signed by that key (never the
debug key) with the versions you asked for, and publishes it to a Play track, either through the
Play Developer API directly or with **fastlane supply**.

Sibling of [apple-release-kit](https://github.com/entro314-labs/apple-release-kit) (same script conventions) and the other
release kits; version bumps, changelog and tags are [release-kit](https://github.com/entro314-labs/release-kit)'s job.

## What is in it

| Path | What |
|---|---|
| `scripts/prepare-android.sh` | `--stack capacitor\|expo\|react-native\|native`: `cap sync android`, `expo prebuild --platform android` (and the versions into the generated build.gradle), or nothing; prints the Gradle project |
| `scripts/build-android.sh` | `gradlew :app:bundleRelease` with the upload key injected (overrides the module's own signing config), copies the .aab, `mapping.txt` and native symbols, verifies, prints the .aab |
| `scripts/verify-android.sh` | signer = upload key (by SHA-256), no debug key, every entry signed; package, versionCode, versionName read back with bundletool |
| `scripts/play-upload.sh` | Play Developer API edit: bundle + mapping upload, track release (status, staged rollout, notes), validate, commit; `--validate-only` deletes the edit instead |
| `scripts/lib/play-auth.sh` | one credential resolver for the API script and the Fastfile: ready token, keyless impersonation, or a service-account key |
| `scripts/generate-upload-keystore.sh` | creates the upload keystore once and prints its SHA-256 and the CI secret line |
| `templates/fastlane/` | Fastfile (`build`, `publish`, `promote` lanes) and Gemfile for the fastlane path |
| `.github/workflows/release.yml` | reusable workflow (`workflow_call`): prepare → build → verify → artifact → optional Play publish |

## Stacks

| Stack | prepare | Versions |
|---|---|---|
| Capacitor | `npx cap sync android` (android/ is committed) | the module's build.gradle must read the Gradle properties (below) |
| Expo | `npx expo prebuild --platform android` | prebuild writes literals; `prepare-android.sh --version-code/--version-name` rewrites them |
| React Native | nothing (android/ is committed) | build.gradle reads the Gradle properties |
| Native | nothing | build.gradle reads the Gradle properties |

`build-android.sh` passes `-PversionCode` / `-PversionName` and then reads them back from the bundle,
so a project that ignores them fails instead of shipping the wrong version. In `app/build.gradle`:

```groovy
versionCode((findProperty('versionCode') ?: 1) as Integer)
versionName((findProperty('versionName') ?: '1.0.0') as String)
```

## Local use

```bash
export ANDROID_KEYSTORE_PATH=~/keys/upload.jks ANDROID_KEY_ALIAS=upload
export ANDROID_KEYSTORE_PASSWORD=… ANDROID_KEY_PASSWORD=…   # or put them in release.env
export BUNDLETOOL_JAR=~/tools/bundletool-all-1.18.3.jar      # or brew install bundletool

project=$(scripts/prepare-android.sh --stack capacitor --dir ~/src/my-app)
aab=$(scripts/build-android.sh --project "$project" --out build/android --version-code 42 --version-name 1.4.0)
scripts/play-upload.sh "$aab" --track internal --mapping build/android/mapping.txt --validate-only
```

With a rollout fraction strictly between 0 and 1, the default Play status is
`inProgress`. Use `halted` explicitly to pause a staged rollout. Without a fraction
the default is `completed`, and `draft` is also allowed. Validation fails if Play
does not confirm edit deletion. Check the reported edit ID and track before retrying.

First upload key: `scripts/generate-upload-keystore.sh --out ~/keys/upload.jks --alias upload --dname "CN=My App, O=Me, C=US"`.
Keep the keystore and its password backed up outside the repo.

## CI

```yaml
# .github/workflows/android.yml in the app repo
on:
  push:
    tags: ['v*']
permissions:
  contents: read
  id-token: write          # required: the reusable workflow's job asks for it (keyless Play access)
jobs:
  android:
    uses: entro314-labs/android-release-kit/.github/workflows/release.yml@<commit sha>
    with:
      stack: capacitor
      node_version: '24'
      install_command: npm ci
      track: internal
      version_code_offset: 100        # past the versionCodes already on Play
      workload_identity_provider: projects/123/locations/global/workloadIdentityPools/github/providers/github
      service_account: play-deploy@my-project.iam.gserviceaccount.com
    secrets:
      ANDROID_KEYSTORE_BASE64: ${{ secrets.ANDROID_KEYSTORE_BASE64 }}
      ANDROID_KEYSTORE_PASSWORD: ${{ secrets.ANDROID_KEYSTORE_PASSWORD }}
      ANDROID_KEY_ALIAS: ${{ secrets.ANDROID_KEY_ALIAS }}
      ANDROID_KEY_PASSWORD: ${{ secrets.ANDROID_KEY_PASSWORD }}
```

Pin the kit by commit SHA: the workflow handles your signing key and Play access.

## Google Play credentials

`play-auth.sh` takes the first of:

1. `PLAY_ACCESS_TOKEN`: a token with the `androidpublisher` scope (the workflow gets one from
   `google-github-actions/auth` with Workload Identity Federation: no key file exists anywhere).
2. `PLAY_SERVICE_ACCOUNT_EMAIL`: keyless from a workstation. Your gcloud login needs
   `roles/iam.serviceAccountTokenCreator` on the service account; the script exchanges the login for a
   Play-scoped token through IAM `generateAccessToken` (`gcloud auth print-access-token` has no `--scopes`).
3. `SUPPLY_JSON_KEY`: a service-account JSON key, or the descriptor
   `{"type": "gcloud_impersonated_service_account", "service_account_email": "…"}`, which selects (2).

The service account must be invited in Play Console → Users and permissions with release rights.
The API only works for an app that already exists with one upload made in Play Console
([edits workflow](https://developers.google.com/android-publisher/edits/workflow)).

## Status

shellcheck and actionlint/zizmor are clean. The lint workflow runs them on Ubuntu and is green.

Run for real (Gradle 9.7, AGP from a Capacitor 8 app, bundletool 1.18.3): `build-android.sh` with a
throwaway upload key over a project whose own signing config points at another key. The injected key
won, the versions were injected and read back, and `verify-android.sh` accepted the project's
existing bundle and refused one signed by another key.

The Fastfile's `build` lane ran under fastlane against a Gradle stand-in.

Not run for real: any Play API call (`play-upload.sh`, `play-auth.sh`), the Fastfile's
`publish`/`promote` lanes, the reusable release workflow, `prepare-android.sh` on Expo or
React Native. APK builds are not supported. Capacitor apps that bundle their web assets (no
`server.url`) need their web build before `cap sync`; the workflow's `install_command` can run it.
