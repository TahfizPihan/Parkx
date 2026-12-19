import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/config.dart';

class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, [this.extra = const {}]);
  final int status;
  final String code;
  final String message;
  final Map<String, dynamic> extra;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({this.onUnauthorized});

  String? token;
  final void Function()? onUnauthorized;

  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) =>
      _send('GET', path, query: query);
  Future<Map<String, dynamic>> post(String path, [Map<String, dynamic>? body]) =>
      _send('POST', path, body: body ?? {});
  Future<Map<String, dynamic>> patch(String path, Map<String, dynamic> body) =>
      _send('PATCH', path, body: body);

  Future<Map<String, dynamic>> _send(String method, String path,
      {Map<String, dynamic>? body, Map<String, String>? query}) async {
    final uri = Uri.parse('$apiBase$path').replace(queryParameters: query);
    final headers = <String, String>{
      'content-type': 'application/json',
      if (token != null) 'authorization': 'Bearer $token',
    };
    http.Response res;
    try {
      final encoded = body == null ? null : jsonEncode(body);
      switch (method) {
        case 'GET':
          res = await http.get(uri, headers: headers).timeout(const Duration(seconds: 20));
        case 'PATCH':
          res = await http.patch(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 20));
        default:
          res = await http.post(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 20));
      }
    } on TimeoutException {
      throw ApiException(0, 'network', 'The server is taking too long. Check your connection and try again.');
    } on SocketException {
      throw ApiException(0, 'network', 'No internet connection.');
    } on http.ClientException {
      throw ApiException(0, 'network', 'Could not reach the server.');
    }

    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {/* non-JSON error page */}

    if (res.statusCode >= 400) {
      final err = (data['error'] is Map) ? Map<String, dynamic>.from(data['error'] as Map) : <String, dynamic>{};
      if (res.statusCode == 401) onUnauthorized?.call();
      throw ApiException(
        res.statusCode,
        (err['code'] ?? 'error').toString(),
        (err['message'] ?? 'Something went wrong. Please try again.').toString(),
        err,
      );
    }
    return data;
  }
}
