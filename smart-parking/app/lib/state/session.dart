import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';

/// Holds the logged-in user and the API client. OTP is the only way in; there is no password anywhere.
class Session extends ChangeNotifier {
  Session() {
    api = ApiClient(onUnauthorized: _expired);
  }

  late final ApiClient api;
  Map<String, dynamic>? user;
  bool ready = false;

  bool get loggedIn => user != null;
  String get firstName => ((user?['full_name'] ?? '') as String).split(' ').first;

  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('token');
    if (token != null) {
      api.token = token;
      try {
        user = await api.get('/me');
      } on ApiException catch (e) {
        // Only a rejected token logs the user out; being offline keeps the saved login.
        if (e.status == 401) {
          api.token = null;
          await prefs.remove('token');
        }
      }
    }
    ready = true;
    notifyListeners();
  }

  /// Returns the development code when the server runs in dev mode (null in production).
  Future<String?> requestOtp(String phone, {Map<String, String>? signup}) async {
    final r = await api.post('/auth/request-otp', {'phone': phone, ...?signup});
    return r['dev_code'] as String?;
  }

  Future<void> verifyOtp(String phone, String code) async {
    final r = await api.post('/auth/verify-otp', {'phone': phone, 'code': code});
    api.token = r['token'] as String;
    user = Map<String, dynamic>.from(r['user'] as Map);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', api.token!);
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      await api.post('/auth/logout');
    } catch (_) {/* already logged out or offline */}
    await _clear();
  }

  void _expired() {
    if (user != null) _clear();
  }

  Future<void> _clear() async {
    api.token = null;
    user = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    notifyListeners();
  }
}
