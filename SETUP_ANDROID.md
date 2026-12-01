# Android setup and release

ParkX's Android project is generated from Flutter so it stays compatible with the Flutter SDK used by the build.

## Local setup

1. Install Flutter 3.27 or newer, Android Studio, and the Android SDK.
2. From the repository root, run:

   ```bash
   flutter pub get
   dart run tool/bootstrap_android.dart
   cp env.example.json env.json
   ```

3. Fill in the Firebase values in the ignored `env.json` file. Register the Android app in Firebase as `com.parkx.parkx` and enable Email/Password Authentication and Firestore.
4. Start an emulator or connect an Android phone with USB debugging enabled, then run:

   ```bash
   flutter run --dart-define-from-file=env.json
   ```

## Build and install

Build a release APK with:

```bash
flutter build apk --release --dart-define-from-file=env.json
```

Install that APK on a device. For GitHub builds, add the Firebase values as repository Actions secrets and run **Actions → Build Android APK**. Download `ParkX.apk` from the generated GitHub Release.

## Updating an installed app

When distributing APKs directly, build and install the new APK over the existing app. Keep the same Android application ID (`com.parkx.parkx`) and sign every release with the same signing key; otherwise Android treats it as a different app or rejects the update. The current CI workflow uses a debug signing key, so its APKs are suitable for development/testing, not a Play Store release. A Play Store release needs a securely stored, persistent release keystore and monotonically increasing `version: build` values in `pubspec.yaml`.

For Play Store distribution, publish a new version to the Play Console and users can update through the Play Store. For GitHub APK distribution, users download and install each newly published APK; no in-app auto-updater is configured.
