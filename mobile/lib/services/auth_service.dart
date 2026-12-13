import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

const String apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://127.0.0.1:8000',
);

class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AuthUser {
  const AuthUser({
    required this.id,
    required this.email,
    required this.fullName,
    required this.role,
    required this.isActive,
  });

  final String id;
  final String email;
  final String fullName;
  final String role;
  final bool isActive;

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      id: json['id'] as String,
      email: json['email'] as String,
      fullName: json['full_name'] as String,
      role: json['role'] as String,
      isActive: json['is_active'] as bool,
    );
  }
}

class AuthService {
  AuthService._();

  static final AuthService instance = AuthService._();

  static const _storage = FlutterSecureStorage();
  static const _tokenKey = '7stars_access_token';

  final http.Client _client = http.Client();

  Uri _uri(String path) => Uri.parse('$apiBaseUrl$path');

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  AuthException _parseError(http.Response response) {
    String message = 'တစ်ခုခု မှားယွင်းနေပါသည်။ ထပ်မံကြိုးစားပါ။';

    try {
      final body = jsonDecode(response.body);
      final detail = body['detail'];

      if (detail is String) {
        message = detail;
      } else if (detail is List) {
        message = detail
            .map((item) => item['msg'] ?? 'Invalid input')
            .join('\n');
      }
    } catch (_) {
      message = 'Server မှ မှန်ကန်သော အဖြေမရရှိပါ။';
    }

    if (response.statusCode == 401) {
      message = 'Email သို့မဟုတ် Password မှားယွင်းနေပါသည်။';
    } else if (response.statusCode == 403) {
      if (response.body.toLowerCase().contains('registration limit')) {
        message = 'အကောင့်ဖွင့်ခွင့် သတ်မှတ်ချက် ပြည့်သွားပါပြီ။';
      } else {
        message = 'ဤအကောင့်ကို အသုံးပြုခွင့် ပိတ်ထားပါသည်။';
      }
    } else if (response.statusCode == 409) {
      message = 'ဤ Email ဖြင့် အကောင့်ရှိပြီးသားဖြစ်ပါသည်။';
    } else if (response.statusCode == 429) {
      message = 'ကြိုးစားမှုများလွန်းနေပါသည်။ ခဏစောင့်ပြီး ပြန်လုပ်ပါ။';
    }

    return AuthException(message);
  }

  Future<AuthUser> login({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client
          .post(
            _uri('/api/v1/auth/login'),
            headers: _headers,
            body: jsonEncode({'email': email.trim(), 'password': password}),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _parseError(response);
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final token = data['access_token'] as String;
      await _storage.write(key: _tokenKey, value: token);

      return AuthUser.fromJson(data['user'] as Map<String, dynamic>);
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException(
        'Server ကို ချိတ်ဆက်၍ မရပါ။ Network နှင့် API Server ကို စစ်ဆေးပါ။',
      );
    }
  }

  Future<AuthUser> register({
    required String fullName,
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client
          .post(
            _uri('/api/v1/auth/register'),
            headers: _headers,
            body: jsonEncode({
              'full_name': fullName.trim(),
              'email': email.trim(),
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 201) {
        throw _parseError(response);
      }

      return AuthUser.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException('အကောင့်ဖွင့်ရန် Server ကို ချိတ်ဆက်၍ မရပါ။');
    }
  }

  Future<AuthUser?> restoreSession() async {
    final token = await _storage.read(key: _tokenKey);

    if (token == null || token.isEmpty) {
      return null;
    }

    try {
      final response = await _client
          .get(
            _uri('/api/v1/auth/me'),
            headers: {..._headers, 'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode == 401 || response.statusCode == 403) {
        await logout();
        return null;
      }

      if (response.statusCode != 200) {
        throw AuthException(
          'Server မှ ယာယီအမှား (${response.statusCode}) ဖြစ်နေပါသည်။ Retry လုပ်ပါ။',
        );
      }

      return AuthUser.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on AuthException {
      rethrow;
    } catch (_) {
      // Keep the token if the server is temporarily unreachable.
      rethrow;
    }
  }

  Future<void> logout() async {
    await _storage.delete(key: _tokenKey);
  }

  Future<String?> readToken() {
    return _storage.read(key: _tokenKey);
  }

  void dispose() {
    _client.close();
  }
}
