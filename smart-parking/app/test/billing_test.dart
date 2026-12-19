import 'package:flutter_test/flutter_test.dart';
import 'package:smart_parking/core/billing.dart';
import 'package:smart_parking/core/format.dart';

// Same vectors as the backend test, so phone and server can never disagree on the bill.
void main() {
  test('20 Taka per 30 minutes, rounded up', () {
    const cases = <int, int>{
      0: 20, 1: 20, 60: 20, 1800: 20, // up to 30:00 = 20
      1801: 40, 1860: 40, 3600: 40, // 30:01 - 60:00 = 40
      3601: 60, 3660: 60, 5400: 60, // 60:01 - 90:00 = 60
      5460: 80, 86400: 960,
    };
    cases.forEach((seconds, taka) => expect(billAmount(seconds), taka, reason: '$seconds s'));
  });

  test('never below one block, negative time ignored', () {
    expect(billBlocks(-5), 1);
    expect(billBlocks(0), 1);
  });

  test('formatting helpers', () {
    expect(hms(3725), '01:02:05');
    expect(distance(350), '350 m');
    expect(distance(2040), '2.0 km');
    expect(taka(40), 'Tk 40');
    expect(clock(DateTime(2026, 1, 1, 0, 5)), '12:05 AM');
    expect(clock(DateTime(2026, 1, 1, 15, 30)), '3:30 PM');
  });
}
