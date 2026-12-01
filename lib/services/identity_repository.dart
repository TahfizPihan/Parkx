import 'package:cloud_firestore/cloud_firestore.dart';

/// Writes identity details separately from the public-facing user profile.
/// Access is restricted by firestore.rules to the account owner and admins.
class IdentityRepository {
  IdentityRepository([FirebaseFirestore? db])
      : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  Future<void> submit({
    required String uid,
    required String nidNumber,
    required String drivingLicenseNumber,
    required String ownerProofDescription,
  }) =>
      _db.collection('identity_verifications').doc(uid).set({
        'nidNumber': nidNumber,
        'drivingLicenseNumber': drivingLicenseNumber,
        'ownerProofDescription': ownerProofDescription,
        'reviewStatus': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

  Future<void> removeOrphan(String uid) =>
      _db.collection('identity_verifications').doc(uid).delete();
}
