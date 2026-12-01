# ParkX iOS setup

This guide is the iOS-specific counterpart to [Android setup](SETUP_ANDROID.md). **An iOS build cannot be run or signed on Windows/Linux:** you need a Mac with Xcode. The iOS project is generated from Flutter when you run the bootstrap script.

## 1. Install tools

Install Flutter 3.27.x and Xcode on a Mac. In Terminal run `flutter doctor`; resolve Xcode/CocoaPods issues before continuing. For a physical iPhone, configure Apple signing in Xcode (a free Apple ID can run development builds on your own device with limitations; App Store/TestFlight distribution requires the appropriate Apple Developer setup).

## 2. Configure Firebase

In the same Firebase project, register an **iOS app** with bundle ID `com.parkx.parkx`. Enable Email/Password Authentication and Firestore if not already done. Copy values from Firebase project settings to `env.json` based on `env.example.json`. This app reads Firebase options from Dart defines, so `GoogleService-Info.plist` is not currently required by the app initialization code.

## 3. Generate and run the iOS project

From the repository root on macOS:

```bash
flutter pub get
dart run tool/bootstrap_ios.dart
cp env.example.json env.json
# Edit env.json with Firebase values
open ios/Runner.xcworkspace
```

In Xcode, select the Runner target, set the bundle identifier to `com.parkx.parkx`, choose your Team under **Signing & Capabilities**, and connect/select your iPhone. Then run:

```bash
flutter devices
flutter run --dart-define-from-file=env.json
```

To build locally for a device, use Xcode signing or run `flutter build ios --release --dart-define-from-file=env.json` after configuring signing. `--no-codesign` can validate a build but cannot install it on a phone.

## Updating

Keep the bundle identifier and signing identity the same, and increment the build number (`+N`) in `pubspec.yaml`. TestFlight/App Store builds are updated through their respective Apple distribution channels. ParkX currently has no iOS CI release workflow.
