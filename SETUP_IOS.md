# iOS setup and release

ParkX is a Flutter app. iOS builds require macOS, Xcode, and an Apple developer signing setup for installation on physical devices or App Store distribution. The repository currently builds Android in CI; this guide describes preparing and building iOS locally.

## Prerequisites

- A Mac with Xcode installed and its command-line tools initialized (`xcode-select --install`).
- Flutter 3.27 or newer (`flutter doctor` should show Xcode/iOS toolchain ready).
- An Apple Developer account for device signing and App Store distribution.

## Generate and configure the iOS project

From the repository root on macOS:

```bash
flutter pub get
dart run tool/bootstrap_ios.dart
cp env.example.json env.json
```

Register an iOS app in the same Firebase project using the bundle identifier `com.parkx.parkx`. Fill in `env.json` with the Firebase options used by `lib/services/firebase_config.dart`. Configure the matching Firebase iOS app in Firebase Console; do not commit private credentials or local environment files.

Open `ios/Runner.xcworkspace` in Xcode to select your development team, configure signing, and set the bundle identifier if you use a different registered identifier. Review the generated `Info.plist` location permission message before shipping.

## Run and build

```bash
flutter run --dart-define-from-file=env.json
flutter build ios --release --no-codesign --dart-define-from-file=env.json
```

The no-codesign build is for compile validation only. To install on a device or distribute through TestFlight/App Store, configure signing in Xcode or use the appropriate Apple distribution workflow.

## Updating an installed app

For App Store/TestFlight distribution, publish a new build with the same bundle identifier, a higher build number (`+N` in `pubspec.yaml`), and valid signing; users update through TestFlight or the App Store. A locally signed app must be updated with a compatible signing identity. ParkX does not currently have an in-app updater or an iOS CI release workflow.
