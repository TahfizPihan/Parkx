import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../core/constants.dart';
import '../models/models.dart';
import 'identity_repository.dart';
import 'repository.dart';

/// Holds the signed-in user and their Firestore profile (role).
class AppState extends ChangeNotifier {
  AppState(this._repo, {FirebaseAuth? auth, IdentityRepository? identityRepo})
      : _auth = auth ?? FirebaseAuth.instance,
        _identityRepo = identityRepo ?? IdentityRepository() {
    _authSub = _auth.authStateChanges().listen(_onAuthChanged);
  }

  final Repository _repo;
  final FirebaseAuth _auth;
  final IdentityRepository _identityRepo;
  StreamSubscription<User?>? _authSub;
  StreamSubscription<UserProfile?>? _profileSub;

  User? firebaseUser;
  UserProfile? profile;
  bool initializing = true;
  String? notice;

  void _onAuthChanged(User? user) {
    _profileSub?.cancel();
    _profileSub = null;
    firebaseUser = user;
    profile = null;
    if (user == null) {
      initializing = false;
      notifyListeners();
      return;
    }
    _profileSub = _repo.watchProfile(user.uid).listen((p) {
      if (p != null && !p.isActive) {
        notice = 'This account has been suspended. Please contact support.';
        _auth.signOut();
        return;
      }
      profile = p;
      initializing = false;
      notifyListeners();
    }, onError: (Object e) {
      initializing = false;
      notice = 'Could not load your profile: $e';
      notifyListeners();
    });
  }

  String? takeNotice() {
    final n = notice;
    notice = null;
    return n;
  }

  Future<void> signIn(String email, String password) async {
    try {
      await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
    } on FirebaseAuthException catch (e) {
      throw AppException(_authMessage(e));
    }
  }

  Future<void> register({
    required String name,
    required String phone,
    required String email,
    required String password,
    required String role,
    required String nidNumber,
    required String drivingLicenseNumber,
    required String ownerProofDescription,
  }) async {
    final safeRole = role == Roles.owner ? Roles.owner : Roles.driver;
    UserCredential cred;
    try {
      cred = await _auth.createUserWithEmailAndPassword(
          email: email.trim(), password: password);
    } on FirebaseAuthException catch (e) {
      throw AppException(_authMessage(e));
    }
    final uid = cred.user!.uid;
    try {
      // Submit private details first so a failed submission cannot leave an
      // account that appears verified or complete.
      await _identityRepo.submit(
        uid: uid,
        accountRole: safeRole,
        nidNumber: nidNumber,
        drivingLicenseNumber: drivingLicenseNumber,
        ownerProofDescription: ownerProofDescription,
      );
      await _repo.createProfile(
        uid: uid,
        name: name.trim(),
        email: email.trim(),
        phone: phone.trim(),
        role: safeRole,
      );
    } catch (e) {
      try {
        await _identityRepo.removePending(uid);
      } catch (_) {
        // Best-effort cleanup; Firebase console can remove an orphan record.
      }
      await cred.user?.delete();
      throw AppException('Could not complete registration: $e');
    }
  }

  Future<void> signOut() => _auth.signOut();

  String _authMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
        return 'Wrong email or password.';
      case 'invalid-email':
        return 'That email address is not valid.';
      case 'email-already-in-use':
        return 'An account with this email already exists.';
      case 'weak-password':
        return 'Choose a stronger password (at least 6 characters).';
      case 'network-request-failed':
        return 'No internet connection. Please try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and retry.';
      case 'operation-not-allowed':
        return 'Email/password sign-in is not enabled in Firebase yet.';
      default:
        return e.message ?? 'Authentication failed (${e.code}).';
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _profileSub?.cancel();
    super.dispose();
  }
}
