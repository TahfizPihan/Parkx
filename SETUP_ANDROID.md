# ParkX Android setup

This guide is the Android-specific counterpart to [iOS setup](SETUP_IOS.md). It builds the app from this repository; it does not change Firebase data by itself.

## 1. Install tools

Install Flutter 3.27.x, Android Studio, and Android SDK. Run `flutter doctor` and resolve Android toolchain issues.

## 2. Configure Firebase

In Firebase Console, create/use your Firebase project, enable **Authentication → Email/Password**, and create a **Cloud Firestore** database. Register an Android app with package name `com.parkx.parkx`. Copy the Firebase options into `env.json` (copy `env.example.json` first). Do not commit `env.json` or service-account credentials.

## 3. Generate, run, and build

From the repository root:

```bash
flutter pub get
dart run tool/bootstrap_android.dart
cp env.example.json env.json
# Edit env.json with your Firebase values
flutter run --dart-define-from-file=env.json
flutter build apk --release --dart-define-from-file=env.json
```

To test the app on your Android phone, enable Developer options and USB debugging, connect it, approve the computer prompt, and run `flutter devices` followed by `flutter run --dart-define-from-file=env.json`.

## Updating

Install the new APK over the old one; do not uninstall if you want to keep app-local data. This only works if package name and signing key stay the same. Increase the build number in `pubspec.yaml` for each release. The current GitHub Actions APK uses debug signing, so it is for testing; use a permanent release key for public distribution. Store-based users get updates from Google Play.
