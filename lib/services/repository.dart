import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants.dart';
import '../core/format.dart';
import '../models/models.dart';

/// Every Firestore read/write in the app goes through this class.
class Repository {
  Repository([FirebaseFirestore? db]) : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _users =>
      _db.collection(Col.users);
  CollectionReference<Map<String, dynamic>> get _spots =>
      _db.collection(Col.spots);
  CollectionReference<Map<String, dynamic>> get _bookings =>
      _db.collection(Col.bookings);
  CollectionReference<Map<String, dynamic>> get _payments =>
      _db.collection(Col.payments);
  CollectionReference<Map<String, dynamic>> get _disputes =>
      _db.collection(Col.disputes);

  // ───────────────────────── users ─────────────────────────

  Stream<UserProfile?> watchProfile(String uid) => _users
      .doc(uid)
      .snapshots()
      .map((s) => s.exists ? UserProfile.fromDoc(s) : null);

  Future<void> createProfile({
    required String uid,
    required String name,
    required String email,
    required String phone,
    required String role,
  }) {
    return _users.doc(uid).set({
      'name': name,
      'email': email,
      'phone': phone,
      'role': role,
      'isActive': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateOwnProfile(String uid, {String? name, String? phone}) {
    final data = <String, dynamic>{};
    if (name != null) data['name'] = name;
    if (phone != null) data['phone'] = phone;
    return _users.doc(uid).update(data);
  }

  Stream<List<UserProfile>> allUsers() => _users.snapshots().map((s) {
        final list = s.docs.map(UserProfile.fromDoc).toList();
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return list;
      });

  Future<void> setUserActive(String uid, bool active) =>
      _users.doc(uid).update({'isActive': active});

  // ───────────────────────── parking spots ─────────────────────────

  Stream<List<ParkingSpot>> approvedSpots() => _spots
      .where('status', isEqualTo: SpotStatus.approved)
      .snapshots()
      .map((s) => s.docs.map(ParkingSpot.fromDoc).toList());

  Stream<List<ParkingSpot>> ownerSpots(String ownerId) => _spots
      .where('ownerId', isEqualTo: ownerId)
      .snapshots()
      .map((s) {
        final list = s.docs.map(ParkingSpot.fromDoc).toList();
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return list;
      });

  Stream<List<ParkingSpot>> allSpots() => _spots.snapshots().map((s) {
        final list = s.docs.map(ParkingSpot.fromDoc).toList();
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return list;
      });

  Future<void> addSpot({
    required UserProfile owner,
    required String name,
    required String address,
    required double lat,
    required double lng,
    required int pricePerHour,
    required int totalSlots,
    required List<String> amenities,
  }) {
    return _spots.add({
      'ownerId': owner.id,
      'ownerName': owner.name,
      'name': name,
      'address': address,
      'location': GeoPoint(lat, lng),
      'pricePerHour': pricePerHour,
      'totalSlots': totalSlots,
      'availableSlots': totalSlots,
      'status': SpotStatus.pending,
      'isOpen': true,
      'amenities': amenities,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> setSpotOpen(String spotId, bool open) =>
      _spots.doc(spotId).update({'isOpen': open});

  /// Owner manually corrects the number of free slots.
  Future<void> setAvailableSlots(String spotId, int value) =>
      _spots.doc(spotId).update({'availableSlots': value});

  Future<void> setSpotPrice(String spotId, int pricePerHour) =>
      _spots.doc(spotId).update({'pricePerHour': pricePerHour});

  Future<void> setSpotStatus(String spotId, String status) =>
      _spots.doc(spotId).update({'status': status});

  // ───────────────────────── bookings ─────────────────────────

  Stream<List<Booking>> userBookings(String uid) => _bookings
      .where('userId', isEqualTo: uid)
      .snapshots()
      .map(_sortedBookings);

  Stream<List<Booking>> ownerBookings(String ownerId) => _bookings
      .where('ownerId', isEqualTo: ownerId)
      .snapshots()
      .map(_sortedBookings);

  Stream<List<Booking>> allBookings() => _bookings
      .orderBy('createdAt', descending: true)
      .limit(500)
      .snapshots()
      .map((s) => s.docs.map(Booking.fromDoc).toList());

  List<Booking> _sortedBookings(QuerySnapshot<Map<String, dynamic>> s) {
    final list = s.docs.map(Booking.fromDoc).toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  /// Books one slot. Runs in a transaction so two drivers can never take the
  /// last slot at the same time. The payment is simulated (mock).
  Future<void> createBooking({
    required UserProfile driver,
    required ParkingSpot spot,
    required int hours,
    required String method,
    required String vehicleNumber,
  }) async {
    final spotRef = _spots.doc(spot.id);
    final bookingRef = _bookings.doc();
    final paymentRef = _payments.doc();

    await _db.runTransaction((tx) async {
      final snap = await tx.get(spotRef);
      if (!snap.exists) {
        throw const AppException('This parking spot no longer exists.');
      }
      final fresh = ParkingSpot.fromDoc(snap);
      if (!fresh.bookable) {
        throw const AppException('Sorry, this spot just became unavailable.');
      }

      final unitPrice = fresh.pricePerHour.round();
      final total = unitPrice * hours;
      final start = DateTime.now();
      final end = start.add(Duration(hours: hours));
      final isCash = method == PayMethod.cash;

      tx.update(spotRef, {'availableSlots': fresh.availableSlots - 1});
      tx.set(bookingRef, {
        'userId': driver.id,
        'userName': driver.name,
        'userPhone': driver.phone,
        'ownerId': fresh.ownerId,
        'spotId': fresh.id,
        'spotName': fresh.name,
        'spotAddress': fresh.address,
        'startTime': Timestamp.fromDate(start),
        'endTime': Timestamp.fromDate(end),
        'durationHours': hours,
        'totalAmount': total,
        'status': BookingStatus.confirmed,
        'paymentMethod': method,
        'paymentStatus': isCash ? PayStatus.cashDue : PayStatus.paid,
        'vehicleNumber': vehicleNumber,
        'createdAt': FieldValue.serverTimestamp(),
      });
      tx.set(paymentRef, {
        'bookingId': bookingRef.id,
        'userId': driver.id,
        'ownerId': fresh.ownerId,
        'amount': total,
        'method': method,
        'status': isCash ? PayStatus.cashDue : PayStatus.paid,
        'transactionId': 'MOCK-${DateTime.now().millisecondsSinceEpoch}',
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Driver cancels their own confirmed booking and the slot is released.
  Future<void> cancelBooking(Booking booking) async {
    final bookingRef = _bookings.doc(booking.id);
    final spotRef = _spots.doc(booking.spotId);
    await _db.runTransaction((tx) async {
      final b = await tx.get(bookingRef);
      if (!b.exists || Booking.fromDoc(b).status != BookingStatus.confirmed) {
        throw const AppException('This booking can no longer be cancelled.');
      }
      final s = await tx.get(spotRef);
      tx.update(bookingRef, {'status': BookingStatus.cancelled});
      if (s.exists) {
        final spot = ParkingSpot.fromDoc(s);
        if (spot.availableSlots < spot.totalSlots) {
          tx.update(spotRef, {'availableSlots': spot.availableSlots + 1});
        }
      }
    });
  }

  /// Owner marks a booking finished (car left). Cash is collected on the spot.
  Future<void> completeBooking(Booking booking) async {
    final bookingRef = _bookings.doc(booking.id);
    final spotRef = _spots.doc(booking.spotId);
    await _db.runTransaction((tx) async {
      final b = await tx.get(bookingRef);
      if (!b.exists || Booking.fromDoc(b).status != BookingStatus.confirmed) {
        throw const AppException('This booking is already closed.');
      }
      final s = await tx.get(spotRef);
      tx.update(bookingRef, {
        'status': BookingStatus.completed,
        'paymentStatus': PayStatus.paid,
      });
      if (s.exists) {
        final spot = ParkingSpot.fromDoc(s);
        if (spot.availableSlots < spot.totalSlots) {
          tx.update(spotRef, {'availableSlots': spot.availableSlots + 1});
        }
      }
    });
  }

  // ───────────────────────── disputes ─────────────────────────

  Future<void> createDispute({
    required UserProfile driver,
    required Booking booking,
    required String message,
  }) {
    return _disputes.add({
      'bookingId': booking.id,
      'userId': driver.id,
      'userName': driver.name,
      'spotName': booking.spotName,
      'message': message,
      'status': DisputeStatus.open,
      'adminNote': '',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Stream<List<Dispute>> allDisputes() => _disputes.snapshots().map((s) {
        final list = s.docs.map(Dispute.fromDoc).toList();
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return list;
      });

  Future<void> updateDispute(String id,
      {required String status, required String note}) {
    return _disputes.doc(id).update({'status': status, 'adminNote': note});
  }

  // ───────────────────────── admin analytics ─────────────────────────

  Future<AdminStats> loadAdminStats() async {
    final results = await Future.wait([
      _bookings.orderBy('createdAt', descending: true).limit(1000).get(),
      _users.get(),
      _spots.get(),
      _disputes.get(),
    ]);
    final bookings = results[0].docs.map(Booking.fromDoc).toList();
    final users = results[1].docs.map(UserProfile.fromDoc).toList();
    final spots = results[2].docs.map(ParkingSpot.fromDoc).toList();
    final disputes = results[3].docs.map(Dispute.fromDoc).toList();

    final now = DateTime.now();
    final weekAgo = now.subtract(const Duration(days: 7));
    final activeIds = <String>{
      for (final b in bookings)
        if (b.createdAt.isAfter(weekAgo)) b.userId,
    };
    final revenue = bookings
        .where((b) => b.status != BookingStatus.cancelled)
        .fold<double>(0, (sum, b) => sum + b.totalAmount);

    final days = List.generate(
        7, (i) => DateTime(now.year, now.month, now.day - (6 - i)));
    final daily = days.map((day) {
      return bookings
          .where((b) =>
              b.status != BookingStatus.cancelled &&
              isSameDay(b.createdAt, day))
          .fold<double>(0, (sum, b) => sum + b.totalAmount);
    }).toList();

    return AdminStats(
      totalBookings: bookings.length,
      activeBookings: bookings.where((b) => b.isConfirmed).length,
      completedBookings:
          bookings.where((b) => b.status == BookingStatus.completed).length,
      cancelledBookings:
          bookings.where((b) => b.status == BookingStatus.cancelled).length,
      revenue: revenue,
      drivers: users.where((u) => u.role == Roles.driver).length,
      owners: users.where((u) => u.role == Roles.owner).length,
      activeUsers7d: activeIds.length,
      liveSpots: spots.where((s) => s.status == SpotStatus.approved).length,
      pendingSpots: spots.where((s) => s.status == SpotStatus.pending).length,
      openDisputes:
          disputes.where((d) => d.status != DisputeStatus.resolved).length,
      revenueLast7Days: daily,
      dayLabels: days.map(weekdayShort).toList(),
    );
  }
}
