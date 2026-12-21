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
    this.phoneNumber,
    this.address,
    this.skills,
    this.experience,
    this.education,
    this.profilePhotoId,
    this.profileComplete = false,
    this.missingFields = const [],
  });

  final String id;
  final String email;
  final String fullName;
  final String role;
  final bool isActive;
  final String? phoneNumber;
  final String? address;
  final String? skills;
  final String? experience;
  final String? education;
  final String? profilePhotoId;
  final bool profileComplete;
  final List<String> missingFields;

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      id: json['id'] as String,
      email: json['email'] as String,
      fullName: json['full_name'] as String,
      role: json['role'] as String,
      isActive: json['is_active'] as bool,
      phoneNumber: json['phone_number'] as String?,
      address: json['address'] as String?,
      skills: json['skills'] as String?,
      experience: json['experience'] as String?,
      education: json['education'] as String?,
      profilePhotoId: json['profile_photo_id'] as String?,
      profileComplete: json['profile_complete'] as bool? ?? false,
      missingFields:
          (json['missing_fields'] as List<dynamic>?)
              ?.whereType<String>()
              .toList() ??
          const [],
    );
  }
}

class EmployerRegistrationResult {
  const EmployerRegistrationResult({
    required this.user,
    required this.authenticated,
  });

  final AuthUser user;
  final bool authenticated;
}

abstract interface class AuthGateway {
  Future<AuthUser> login({
    required String identifier,
    required String password,
  });
  Future<AuthUser> register({
    required String fullName,
    required String email,
    required String password,
  });
  Future<EmployerRegistrationResult> registerEmployer({
    required String fullName,
    required String email,
    required String password,
  });
  Future<AuthUser> updateProfile({
    required String fullName,
    String? phoneNumber,
    String? address,
    String? skills,
    String? experience,
    String? education,
  });
  Future<AuthUser?> restoreSession();
  Future<String?> readToken();
}

abstract interface class PasswordRecoveryGateway {
  Future<void> requestPasswordReset({required String identifier});

  Future<String> verifyPhonePasswordResetOtp({
    required String phoneNumber,
    required String otp,
  });

  Future<void> resetPassword({
    required String token,
    required String newPassword,
  });
}

abstract interface class AuthTokenStore {
  Future<void> write(String token);
  Future<String?> read();
  Future<void> delete();
}

class _SecureAuthTokenStore implements AuthTokenStore {
  static const _storage = FlutterSecureStorage();
  static const _tokenKey = '7stars_access_token';

  @override
  Future<void> write(String token) =>
      _storage.write(key: _tokenKey, value: token);

  @override
  Future<String?> read() => _storage.read(key: _tokenKey);

  @override
  Future<void> delete() => _storage.delete(key: _tokenKey);
}

class AuthService implements AuthGateway, PasswordRecoveryGateway {
  AuthService._({http.Client? client, AuthTokenStore? tokenStore})
    : _client = client ?? http.Client(),
      _tokenStore = tokenStore ?? _SecureAuthTokenStore();

  factory AuthService.forTesting({
    required http.Client client,
    required AuthTokenStore tokenStore,
  }) => AuthService._(client: client, tokenStore: tokenStore);

  static final AuthService instance = AuthService._();

  final http.Client _client;
  final AuthTokenStore _tokenStore;

  AuthException _parseRecoveryError(http.Response response) {
    if (response.statusCode == 429) {
      return const AuthException(
        'ကြိုးစားမှုများလွန်းနေပါသည်။ ခဏစောင့်ပြီး ပြန်လုပ်ပါ။',
      );
    }
    if (response.statusCode == 400 || response.statusCode == 422) {
      return const AuthException(
        'အချက်အလက် မမှန်ကန်ပါ သို့မဟုတ် သက်တမ်းကုန်ဆုံးသွားပါပြီ။',
      );
    }
    return const AuthException(
      'Password ပြန်လည်သတ်မှတ်မှု မအောင်မြင်ပါ။ Network နှင့် Server ကို စစ်ဆေးပါ။',
    );
  }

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
      message =
          'Email သို့မဟုတ် ဖုန်းနံပါတ် သို့မဟုတ် Password မှားယွင်းနေပါသည်။';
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

  @override
  Future<AuthUser> login({
    required String identifier,
    required String password,
  }) async {
    try {
      final response = await _client
          .post(
            _uri('/api/v1/auth/login'),
            headers: _headers,
            body: jsonEncode({
              'identifier': identifier.trim(),
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _parseError(response);
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final token = data['access_token'] as String;
      await _tokenStore.write(token);

      return AuthUser.fromJson(data['user'] as Map<String, dynamic>);
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException(
        'Server ကို ချိတ်ဆက်၍ မရပါ။ Network နှင့် API Server ကို စစ်ဆေးပါ။',
      );
    }
  }

  @override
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

  AuthException _registrationError(int statusCode) =>
      AuthException(switch (statusCode) {
        409 => 'An account with this email already exists. / ဤ Email ဖြင့် အကောင့်ရှိပြီးသားဖြစ်ပါသည်။',
        403 => 'Employer registration is unavailable or its limit has been reached. / Employer မှတ်ပုံတင်ခွင့် ပိတ်ထားခြင်း သို့မဟုတ် ကန့်သတ်ချက် ပြည့်နေပါသည်။',
        422 => 'Check the name, email, and password requirements. / အမည်၊ Email နှင့် Password သတ်မှတ်ချက်များကို စစ်ဆေးပါ။',
        429 => 'Too many attempts. Wait and try again. / ကြိုးစားမှုများလွန်းပါသည်။ ခဏစောင့်ပြီး ပြန်ကြိုးစားပါ။',
        >= 500 => 'The server is temporarily unavailable. Try again later. / Server ယာယီအသုံးမပြုနိုင်ပါ။ နောက်မှ ပြန်ကြိုးစားပါ။',
        _ => 'Employer registration could not be completed. / Employer အကောင့်ဖွင့်၍ မရပါ။',
      });

  @override
  Future<EmployerRegistrationResult> registerEmployer({
    required String fullName,
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client
          .post(
            _uri('/api/v1/auth/register/employer'),
            headers: _headers,
            body: jsonEncode({
              'full_name': fullName.trim(),
              'email': email.trim(),
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 201) {
        throw _registrationError(response.statusCode);
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (data.containsKey('access_token')) {
        final token = data['access_token'];
        if (token is! String || token.isEmpty) {
          throw const AuthException(
            'The server returned an invalid session. Please sign in. / Server မှန်ကန်သော Session မပေးခဲ့ပါ။ ပြန်ဝင်ပါ။',
          );
        }

        await _tokenStore.write(token);
        try {
          final meResponse = await _client
              .get(
                _uri('/api/v1/auth/me'),
                headers: {..._headers, 'Authorization': 'Bearer $token'},
              )
              .timeout(const Duration(seconds: 20));
          if (meResponse.statusCode != 200) {
            throw const AuthException(
              'Could not verify the new account. Please sign in. / အကောင့်အသစ်ကို အတည်ပြု၍ မရပါ။ ပြန်ဝင်ပါ။',
            );
          }

          final user = AuthUser.fromJson(
            jsonDecode(meResponse.body) as Map<String, dynamic>,
          );
          if (user.role.toLowerCase() != 'employer') {
            throw const AuthException(
              'The new account is not an Employer account. Please contact support. / Employer အကောင့်မဟုတ်ပါ။ အကူအညီကို ဆက်သွယ်ပါ။',
            );
          }
          return EmployerRegistrationResult(user: user, authenticated: true);
        } catch (_) {
          await logout();
          rethrow;
        }
      }

      final user = AuthUser.fromJson(data);
      if (user.role.toLowerCase() != 'employer') {
        throw const AuthException(
          'The server did not create an Employer account. / Server မှ Employer အကောင့် ဖန်တီးမပေးခဲ့ပါ။',
        );
      }
      return EmployerRegistrationResult(user: user, authenticated: false);
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException(
        'Could not connect to complete registration. Check your connection and retry. / အကောင့်ဖွင့်ရန် ချိတ်ဆက်၍မရပါ။ အင်တာနက်ကိုစစ်ဆေးပြီး ပြန်ကြိုးစားပါ။',
      );
    }
  }

  @override
  Future<AuthUser> updateProfile({
    required String fullName,
    String? phoneNumber,
    String? address,
    String? skills,
    String? experience,
    String? education,
  }) async {
    final token = await _tokenStore.read();
    if (token == null || token.isEmpty) {
      throw const AuthException('ပြန်လည် Login ဝင်ပါ။');
    }

    try {
      final response = await _client
          .patch(
            _uri('/api/v1/auth/me'),
            headers: {..._headers, 'Authorization': 'Bearer $token'},
            body: jsonEncode({
              'full_name': fullName.trim(),
              'phone_number': phoneNumber,
              'address': address,
              'skills': skills,
              'experience': experience,
              'education': education,
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _parseError(response);
      }

      return AuthUser.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException(
        'Profile သိမ်းဆည်း၍ မရပါ။ Server ကို စစ်ဆေးပါ။',
      );
    }
  }

  @override
  Future<AuthUser?> restoreSession() async {
    final token = await _tokenStore.read();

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
    await _tokenStore.delete();
  }

  @override
  Future<String?> readToken() {
    return _tokenStore.read();
  }

  @override
  Future<void> requestPasswordReset({required String identifier}) async {
    try {
      final response = await _client
          .post(
            _uri('/api/v1/auth/password/forgot'),
            headers: _headers,
            body: jsonEncode({'identifier': identifier.trim()}),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _parseRecoveryError(response);
      }
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException(
        'Recovery တောင်းဆိုမှု မအောင်မြင်ပါ။ Network နှင့် Server ကို စစ်ဆေးပါ။',
      );
    }
  }

  @override
  Future<String> verifyPhonePasswordResetOtp({
    required String phoneNumber,
    required String otp,
  }) async {
    try {
      final response = await _client
          .post(
            _uri('/api/v1/auth/password/verify-otp'),
            headers: _headers,
            body: jsonEncode({
              'phone_number': phoneNumber.trim(),
              'otp': otp.trim(),
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _parseRecoveryError(response);
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final token = data['reset_token'];
      if (token is! String || token.isEmpty) {
        throw const AuthException('Server မှ Reset Token မှန်ကန်စွာ မရရှိပါ။');
      }
      return token;
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException(
        'OTP အတည်ပြု၍ မရပါ။ Network နှင့် Server ကို စစ်ဆေးပါ။',
      );
    }
  }

  @override
  Future<void> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    try {
      final response = await _client
          .post(
            _uri('/api/v1/auth/password/reset'),
            headers: _headers,
            body: jsonEncode({'token': token, 'new_password': newPassword}),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _parseRecoveryError(response);
      }
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException(
        'Password အသစ် သတ်မှတ်၍ မရပါ။ Network နှင့် Server ကို စစ်ဆေးပါ။',
      );
    }
  }

  void dispose() {
    _client.close();
  }
}
