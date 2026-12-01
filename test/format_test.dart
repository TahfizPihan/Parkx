import 'package:flutter_test/flutter_test.dart';
import 'package:parkx/core/format.dart';

void main() {
  group('money', () {
    test('groups thousands', () {
      expect(money(0), '৳0');
      expect(money(950), '৳950');
      expect(money(12450), '৳12,450');
      expect(money(1234567), '৳1,234,567');
    });
    test('rounds and handles negatives', () {
      expect(money(99.6), '৳100');
      expect(money(-1500), '-৳1,500');
    });
  });

  group('dates', () {
    test('fmtTime uses a 12-hour clock', () {
      expect(fmtTime(DateTime(2026, 1, 1, 0, 5)), '12:05 AM');
      expect(fmtTime(DateTime(2026, 1, 1, 12, 0)), '12:00 PM');
      expect(fmtTime(DateTime(2026, 1, 1, 15, 30)), '3:30 PM');
    });
    test('fmtDateTime', () {
      expect(fmtDateTime(DateTime(2026, 3, 9, 8, 0)), '9 Mar, 8:00 AM');
    });
    test('weekdayShort / isSameDay', () {
      expect(weekdayShort(DateTime(2026, 11, 30)), 'Mon');
      expect(isSameDay(DateTime(2026, 5, 1, 1), DateTime(2026, 5, 1, 23)), isTrue);
      expect(isSameDay(DateTime(2026, 5, 1), DateTime(2026, 5, 2)), isFalse);
    });
  });

  group('distance', () {
    test('same point is zero', () {
      expect(distanceKm(23.78, 90.41, 23.78, 90.41), closeTo(0, 1e-9));
    });
    test('Gulshan to Motijheel is roughly 6-7 km', () {
      final d = distanceKm(23.7925, 90.4078, 23.7330, 90.4172);
      expect(d, inInclusiveRange(6, 7.5));
    });
    test('labels', () {
      expect(distanceLabel(0.35), '350 m');
      expect(distanceLabel(2.04), '2.0 km');
    });
  });
}
