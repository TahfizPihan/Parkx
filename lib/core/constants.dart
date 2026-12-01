import 'package:latlong2/latlong.dart';

/// Firestore collection names.
class Col {
  static const users = 'users';
  static const spots = 'parking_spots';
  static const bookings = 'bookings';
  static const payments = 'payments';
  static const disputes = 'disputes';
}

class Roles {
  static const driver = 'user';
  static const owner = 'owner';
  static const admin = 'admin';
}

class SpotStatus {
  static const pending = 'pending';
  static const approved = 'approved';
  static const rejected = 'rejected';
  static const suspended = 'suspended';
}

class BookingStatus {
  static const confirmed = 'confirmed';
  static const completed = 'completed';
  static const cancelled = 'cancelled';
}

class DisputeStatus {
  static const open = 'open';
  static const inReview = 'in_review';
  static const resolved = 'resolved';
}

class PayMethod {
  static const bkash = 'bKash';
  static const nagad = 'Nagad';
  static const cash = 'Cash';
  static const all = [bkash, nagad, cash];
}

class PayStatus {
  static const paid = 'paid';
  static const cashDue = 'cash_due';
}

/// Dhaka city centre - used when the device location is unavailable.
const dhakaCenter = LatLng(23.8103, 90.4125);

const amenityOptions = [
  'CCTV',
  'Security guard',
  '24/7',
  'Covered',
  'EV charging',
  'Car wash',
];

const durationOptions = [1, 2, 3, 4, 6, 8, 12, 24];

/// Thrown for problems that should be shown to the user as-is.
class AppException implements Exception {
  const AppException(this.message);
  final String message;
  @override
  String toString() => message;
}
