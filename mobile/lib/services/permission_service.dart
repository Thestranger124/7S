import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_service.dart';

class MyPermissions {
  const MyPermissions({
    required this.userId,
    required this.role,
    required this.permissions,
  });

  final String userId;
  final String role;
  final Set<String> permissions;

  bool get canApproveJobs =>
      role.toLowerCase() == 'owner' || permissions.contains('jobs.approve');

  factory MyPermissions.fromJson(Map<String, dynamic> json) {
    return MyPermissions(
      userId: json['user_id'] as String,
      role: json['role'] is String
          ? json['role'] as String
          : (json['role'] as Map<String, dynamic>)['value'] as String,
      permissions: (json['permissions'] as List<dynamic>)
          .whereType<String>()
          .toSet(),
    );
  }
}

abstract interface class PermissionRepository {
  Future<MyPermissions> loadMine();
}

class PermissionServiceException implements Exception {
  const PermissionServiceException(this.statusCode, this.message);

  final int? statusCode;
  final String message;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

class PermissionService implements PermissionRepository {
  PermissionService._({
    http.Client? client,
    Future<String?> Function()? tokenReader,
  }) : _client = client ?? http.Client(),
       _tokenReader = tokenReader ?? AuthService.instance.readToken;

  static final instance = PermissionService._();

  factory PermissionService.forTesting({
    required http.Client client,
    required Future<String?> Function() tokenReader,
  }) {
    return PermissionService._(client: client, tokenReader: tokenReader);
  }

  final http.Client _client;
  final Future<String?> Function() _tokenReader;

  Future<Map<String, String>> _headers() async {
    final token = await _tokenReader();

    if (token == null || token.isEmpty) {
      throw const PermissionServiceException(
        401,
        'Session expired. Sign in again. / အကောင့်သို့ ပြန်ဝင်ပါ။',
      );
    }

    return {'Accept': 'application/json', 'Authorization': 'Bearer $token'};
  }

  PermissionServiceException _responseException(int statusCode) {
    final message = switch (statusCode) {
      401 => 'Session expired. Sign in again. / အကောင့်သို့ ပြန်ဝင်ပါ။',
      403 => 'Permission denied. / ခွင့်ပြုချက်မရှိပါ။',
      429 =>
        'Too many requests. Please retry later. / ခဏစောင့်ပြီး ပြန်ကြိုးစားပါ။',
      _ =>
        'Unable to load permissions ($statusCode). / ခွင့်ပြုချက်များကို ရယူ၍မရပါ။',
    };

    return PermissionServiceException(statusCode, message);
  }

  @override
  Future<MyPermissions> loadMine() async {
    try {
      final response = await _client
          .get(
            Uri.parse('$apiBaseUrl/api/v1/permissions/me'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _responseException(response.statusCode);
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid permissions response.');
      }

      return MyPermissions.fromJson(decoded);
    } on PermissionServiceException {
      rethrow;
    } on FormatException {
      throw const PermissionServiceException(
        null,
        'Invalid permissions response. / ခွင့်ပြုချက်အချက်အလက် မှားယွင်းနေပါသည်။',
      );
    } on TypeError {
      throw const PermissionServiceException(
        null,
        'Invalid permissions response. / ခွင့်ပြုချက်အချက်အလက် မှားယွင်းနေပါသည်။',
      );
    } catch (_) {
      throw const PermissionServiceException(
        null,
        'Network error. Check your connection and retry. / အင်တာနက်ချိတ်ဆက်မှုကို စစ်ဆေးပါ။',
      );
    }
  }
}
