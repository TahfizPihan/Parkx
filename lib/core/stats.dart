import '../models/models.dart';
import 'constants.dart';
import 'format.dart';

/// Revenue (cancelled bookings excluded) for each of the last [days] days,
/// oldest first. Used by the owner earnings chart.
List<double> revenueByDay(Iterable<Booking> bookings,
    {int days = 7, DateTime? now}) {
  final today = now ?? DateTime.now();
  final dayList = List.generate(
      days, (i) => DateTime(today.year, today.month, today.day - (days - 1 - i)));
  return dayList.map((day) {
    var sum = 0.0;
    for (final b in bookings) {
      if (b.status != BookingStatus.cancelled && isSameDay(b.createdAt, day)) {
        sum += b.totalAmount;
      }
    }
    return sum;
  }).toList();
}

List<String> lastDayLabels({int days = 7, DateTime? now}) {
  final today = now ?? DateTime.now();
  return List.generate(days, (i) {
    final d = DateTime(today.year, today.month, today.day - (days - 1 - i));
    return weekdayShort(d);
  });
}

double totalRevenue(Iterable<Booking> bookings) => bookings
    .where((b) => b.status != BookingStatus.cancelled)
    .fold<double>(0, (sum, b) => sum + b.totalAmount);
