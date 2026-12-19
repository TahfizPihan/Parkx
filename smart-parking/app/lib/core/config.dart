/// Backend address. Set at build time:
///   flutter run --dart-define=API_BASE=https://your-api.example.com
/// 10.0.2.2 is how the Android emulator reaches the computer it runs on.
const String apiBase = String.fromEnvironment('API_BASE', defaultValue: 'http://10.0.2.2:3000');

/// Used when the phone's GPS is off or permission is denied (central Dhaka).
const double defaultLat = 23.8103;
const double defaultLng = 90.4125;

/// Required by the OpenStreetMap tile policy: identify your app, not a generic default.
const String tileUserAgent = 'com.smartparking.app';
