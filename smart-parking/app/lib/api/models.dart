class Lot {
  Lot({required this.id, required this.name, required this.address, required this.lat, required this.lng,
      required this.totalSlots, required this.availableSlots, required this.ratePerBlock,
      required this.blockMinutes, this.distanceM});

  final String id, name, address;
  final double lat, lng;
  final int totalSlots, availableSlots, ratePerBlock, blockMinutes;
  final int? distanceM;

  factory Lot.fromJson(Map<String, dynamic> j) => Lot(
        id: j['id'] as String,
        name: j['name'] as String,
        address: (j['address'] ?? '') as String,
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        totalSlots: j['total_slots'] as int,
        availableSlots: j['available_slots'] as int,
        ratePerBlock: j['rate_per_block'] as int,
        blockMinutes: j['block_minutes'] as int,
        distanceM: j['distance_m'] as int?,
      );
}

class Booking {
  Booking({required this.id, required this.type, required this.status, required this.lotName,
      required this.lotAddress, required this.lotLat, required this.lotLng, required this.slot,
      required this.holdExpiresAt, required this.ratePerBlock, required this.blockMinutes,
      required this.amountDue, required this.paid, required this.serverTime, this.checkedInAt,
      this.checkedOutAt});

  final String id, type, status, lotName, lotAddress, slot;
  final double lotLat, lotLng;
  final DateTime holdExpiresAt, serverTime;
  final DateTime? checkedInAt, checkedOutAt;
  final int ratePerBlock, blockMinutes, amountDue;
  final bool paid;

  bool get isHeld => status == 'held';
  bool get isActive => status == 'active';

  /// Difference between the server clock and this phone's clock, so the timer is right even if the phone's time is off.
  Duration get clockOffset => serverTime.difference(DateTime.now());

  factory Booking.fromJson(Map<String, dynamic> j) {
    final lot = j['lot'] as Map<String, dynamic>;
    DateTime? d(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    return Booking(
      id: j['id'] as String,
      type: j['type'] as String,
      status: j['status'] as String,
      lotName: lot['name'] as String,
      lotAddress: (lot['address'] ?? '') as String,
      lotLat: (lot['lat'] as num).toDouble(),
      lotLng: (lot['lng'] as num).toDouble(),
      slot: j['slot'] as String,
      holdExpiresAt: d('hold_expires_at')!,
      checkedInAt: d('checked_in_at'),
      checkedOutAt: d('checked_out_at'),
      ratePerBlock: j['rate_per_block'] as int,
      blockMinutes: j['block_minutes'] as int,
      amountDue: j['amount_due'] as int,
      paid: j['paid'] as bool,
      serverTime: d('server_time')!,
    );
  }
}
