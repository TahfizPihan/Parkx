import 'package:cloud_firestore/cloud_firestore.dart';

/// Private identity records. Firestore rules restrict access to the account
/// holder and administrators. These values are sensitive personal data.
class IdentityRepository {
  IdentityRepository([FirebaseFirestore? db])
      : _db = db ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  Future<void> submit({
    required String uid,
    required String accountRole,
    required String nidNumber,
    required String drivingLicenseNumber,
    required String ownerProofDescription,
  }) =>
      _db.collection('identity_verifications').doc(uid).set({
        'accountRole': accountRole,
        'nidNumber': nidNumber.trim(),
        'drivingLicenseNumber': drivingLicenseNumber.trim(),
        'ownerProofDescription': ownerProofDescription.trim(),
        'reviewStatus': 'pending',
        'reviewNote': '',
        'createdAt': FieldValue.serverTimestamp(),
      });

  Future<void> removePending(String uid) =>
      _db.collection('identity_verifications').doc(uid).delete();
}
