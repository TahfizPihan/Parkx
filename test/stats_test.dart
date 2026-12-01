import 'package:flutter_test/flutter_test.dart';
import 'package:parkx/core/constants.dart';
import 'package:parkx/core/stats.dart';
import 'package:parkx/models/models.dart';

Booking _b(double amount, DateTime at, {String status = BookingStatus.confirmed}) {
  return Booking(
    id: 'x',
    userId: 'u',
    userName: 'U',
    userPhone: '',
    ownerId: 'o',
    spotId: 's',
    spotName: 'S',
    spotAddress: '',
    startTime: at,
    endTime: at,
    durationHours: 1,
    totalAmount: amount,
    status: status,
    paymentMethod: PayMethod.cash,
    paymentStatus: PayStatus.paid,
    vehicleNumber: '',
    createdAt: at,
  );
}

void main() {
  final now = DateTime(2026, 11, 30, 14);

  test('totalRevenue ignores cancelled bookings', () {
    final list = [
      _b(100, now),
      _b(50, now, status: BookingStatus.completed),
      _b(999, now, status: BookingStatus.cancelled),
    ];
    expect(totalRevenue(list), 150);
  });

  test('revenueByDay buckets the last 7 days, oldest first', () {
    final list = [
      _b(100, now),
      _b(40, now.subtract(const Duration(hours: 3))),
      _b(70, now.subtract(const Duration(days: 2))),
      _b(500, now.subtract(const Duration(days: 9))),
      _b(300, now, status: BookingStatus.cancelled),
    ];
    final r = revenueByDay(list, now: now);
    expect(r.length, 7);
    expect(r.last, 140);
    expect(r[4], 70);
    expect(r.fold<double>(0, (a, b) => a + b), 210);
  });

  test('lastDayLabels ends with today', () {
    final labels = lastDayLabels(now: now);
    expect(labels.length, 7);
    expect(labels.last, 'Mon');
    expect(labels.first, 'Tue');
  });
}
