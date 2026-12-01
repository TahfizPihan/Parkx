import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants.dart';

typedef Doc = DocumentSnapshot<Map<String, dynamic>>;

DateTime? _ts(dynamic v) => v is Timestamp ? v.toDate() : null;
double _num(dynamic v) => v is num ? v.toDouble() : 0.0;
int _int(dynamic v) => v is num ? v.toInt() : 0;
String _str(dynamic v) => v is String ? v : '';

class UserProfile {
  const UserProfile({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    required this.isActive,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String email;
  final String phone;
  final String role;
  final bool isActive;
  final DateTime createdAt;

  factory UserProfile.fromDoc(Doc doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    return UserProfile(
      id: doc.id,
      name: _str(d['name']),
      email: _str(d['email']),
      phone: _str(d['phone']),
      role: _str(d['role']).isEmpty ? Roles.driver : _str(d['role']),
      isActive: d['isActive'] != false,
      createdAt: _ts(d['createdAt']) ?? DateTime.now(),
    );
  }

  String get roleLabel {
    switch (role) {
      case Roles.admin:
        return 'Admin';
      case Roles.owner:
        return 'Parking owner';
      default:
        return 'Driver';
    }
  }
}

class ParkingSpot {
  const ParkingSpot({
    required this.id,
    required this.ownerId,
    required this.ownerName,
    required this.name,
    required this.address,
    required this.lat,
    required this.lng,
    required this.pricePerHour,
    required this.totalSlots,
    required this.availableSlots,
    required this.status,
    required this.isOpen,
    required this.amenities,
    required this.createdAt,
  });

  final String id;
  final String ownerId;
  final String ownerName;
  final String name;
  final String address;
  final double lat;
  final double lng;
  final double pricePerHour;
  final int totalSlots;
  final int availableSlots;
  final String status;
  final bool isOpen;
  final List<String> amenities;
  final DateTime createdAt;

  bool get bookable =>
      status == SpotStatus.approved && isOpen && availableSlots > 0;

  factory ParkingSpot.fromDoc(Doc doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    final loc = d['location'];
    final rawAmenities = d['amenities'];
    return ParkingSpot(
      id: doc.id,
      ownerId: _str(d['ownerId']),
      ownerName: _str(d['ownerName']),
      name: _str(d['name']),
      address: _str(d['address']),
      lat: loc is GeoPoint ? loc.latitude : 0.0,
      lng: loc is GeoPoint ? loc.longitude : 0.0,
      pricePerHour: _num(d['pricePerHour']),
      totalSlots: _int(d['totalSlots']),
      availableSlots: _int(d['availableSlots']),
      status: _str(d['status']),
      isOpen: d['isOpen'] != false,
      amenities: rawAmenities is List
          ? rawAmenities.whereType<String>().toList()
          : const <String>[],
      createdAt: _ts(d['createdAt']) ?? DateTime.now(),
    );
  }
}

class Booking {
  const Booking({
    required this.id,
    required this.userId,
    required this.userName,
    required this.userPhone,
    required this.ownerId,
    required this.spotId,
    required this.spotName,
    required this.spotAddress,
    required this.startTime,
    required this.endTime,
    required this.durationHours,
    required this.totalAmount,
    required this.status,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.vehicleNumber,
    required this.createdAt,
  });

  final String id;
  final String userId;
  final String userName;
  final String userPhone;
  final String ownerId;
  final String spotId;
  final String spotName;
  final String spotAddress;
  final DateTime startTime;
  final DateTime endTime;
  final int durationHours;
  final double totalAmount;
  final String status;
  final String paymentMethod;
  final String paymentStatus;
  final String vehicleNumber;
  final DateTime createdAt;

  bool get isConfirmed => status == BookingStatus.confirmed;

  factory Booking.fromDoc(Doc doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    final created = _ts(d['createdAt']) ?? DateTime.now();
    return Booking(
      id: doc.id,
      userId: _str(d['userId']),
      userName: _str(d['userName']),
      userPhone: _str(d['userPhone']),
      ownerId: _str(d['ownerId']),
      spotId: _str(d['spotId']),
      spotName: _str(d['spotName']),
      spotAddress: _str(d['spotAddress']),
      startTime: _ts(d['startTime']) ?? created,
      endTime: _ts(d['endTime']) ?? created,
      durationHours: _int(d['durationHours']),
      totalAmount: _num(d['totalAmount']),
      status: _str(d['status']),
      paymentMethod: _str(d['paymentMethod']),
      paymentStatus: _str(d['paymentStatus']),
      vehicleNumber: _str(d['vehicleNumber']),
      createdAt: created,
    );
  }
}

class Dispute {
  const Dispute({
    required this.id,
    required this.bookingId,
    required this.userId,
    required this.userName,
    required this.spotName,
    required this.message,
    required this.status,
    required this.adminNote,
    required this.createdAt,
  });

  final String id;
  final String bookingId;
  final String userId;
  final String userName;
  final String spotName;
  final String message;
  final String status;
  final String adminNote;
  final DateTime createdAt;

  factory Dispute.fromDoc(Doc doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    return Dispute(
      id: doc.id,
      bookingId: _str(d['bookingId']),
      userId: _str(d['userId']),
      userName: _str(d['userName']),
      spotName: _str(d['spotName']),
      message: _str(d['message']),
      status: _str(d['status']),
      adminNote: _str(d['adminNote']),
      createdAt: _ts(d['createdAt']) ?? DateTime.now(),
    );
  }
}

/// Aggregated numbers for the admin overview.
class AdminStats {
  const AdminStats({
    required this.totalBookings,
    required this.activeBookings,
    required this.completedBookings,
    required this.cancelledBookings,
    required this.revenue,
    required this.drivers,
    required this.owners,
    required this.activeUsers7d,
    required this.liveSpots,
    required this.pendingSpots,
    required this.openDisputes,
    required this.revenueLast7Days,
    required this.dayLabels,
  });

  final int totalBookings;
  final int activeBookings;
  final int completedBookings;
  final int cancelledBookings;
  final double revenue;
  final int drivers;
  final int owners;
  final int activeUsers7d;
  final int liveSpots;
  final int pendingSpots;
  final int openDisputes;
  final List<double> revenueLast7Days;
  final List<String> dayLabels;
}
