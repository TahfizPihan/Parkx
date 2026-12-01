// Creates an iOS project for ParkX and applies the location usage message.
// Run from the repository root on macOS: dart run tool/bootstrap_ios.dart
import 'dart:io';

Future<void> main() async {
  if (!Platform.isMacOS) {
    stderr.writeln('iOS project generation requires macOS and Xcode.');
    exitCode = 1;
    return;
  }

  final ios = Directory('ios');
  if (!ios.existsSync()) {
    stdout.writeln('> flutter create (iOS only)');
    final result = await Process.run('flutter', [
      'create',
      '--platforms=ios',
      '--org=com.parkx',
      '--project-name=parkx',
      '--description=ParkX smart parking',
      '.',
    ], runInShell: true);
    stdout.write(result.stdout);
    stderr.write(result.stderr);
    if (result.exitCode != 0) exit(result.exitCode);
  } else {
    stdout.writeln('> ios/ already exists - applying ParkX settings');
  }

  final plist = File('ios/Runner/Info.plist');
  if (!plist.existsSync()) {
    stderr.writeln('Info.plist not found. Run flutter create --platforms=ios .');
    exitCode = 1;
    return;
  }
  var contents = plist.readAsStringSync();
  const key = '<key>NSLocationWhenInUseUsageDescription</key>';
  if (!contents.contains(key)) {
    const entry = '''
	<key>NSLocationWhenInUseUsageDescription</key>
	<string>ParkX uses your location to show nearby parking spaces and your position on the map.</string>
''';
    final closing = contents.lastIndexOf('</dict>');
    if (closing < 0) {
      stderr.writeln('Could not find closing dict in Info.plist.');
      exitCode = 1;
      return;
    }
    contents = '${contents.substring(0, closing)}$entry${contents.substring(closing)}';
    plist.writeAsStringSync(contents);
  }
  stdout.writeln('> iOS project ready. Set signing and Firebase options in Xcode.');
}
