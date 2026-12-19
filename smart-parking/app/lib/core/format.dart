String taka(num n) => 'Tk ${n.round()}';

String two(int n) => n.toString().padLeft(2, '0');

String clock(DateTime t) {
  final l = t.toLocal();
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  return '$h:${two(l.minute)} ${l.hour < 12 ? 'AM' : 'PM'}';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String dateTime(DateTime t) {
  final l = t.toLocal();
  return '${l.day} ${_months[l.month - 1]}, ${clock(l)}';
}

/// 3725 -> "01:02:05"
String hms(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  return '${two(s ~/ 3600)}:${two((s % 3600) ~/ 60)}:${two(s % 60)}';
}

String distance(int? meters) {
  if (meters == null) return '';
  return meters < 1000 ? '$meters m' : '${(meters / 1000).toStringAsFixed(1)} km';
}
