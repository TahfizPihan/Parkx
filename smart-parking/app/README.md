# Flutter app

Needs Flutter 3.27.4.

```bash
flutter pub get
dart run tool/bootstrap_android.dart --cleartext   # creates android/ (--cleartext only for a local http backend)
flutter run --dart-define=API_BASE=http://10.0.2.2:3000   # emulator -> your computer
flutter build apk --release --dart-define=API_BASE=https://your-api.example.com
```
Maps use OpenStreetMap tiles (fine for light use; see the tile usage policy before a big launch). Location uses the phone GPS.
`flutter test` runs the billing test (same vectors as the backend).
