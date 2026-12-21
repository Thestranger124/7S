import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seven_stars/services/auth_service.dart';

void main() {
  test('Forgot password sends the identifier to the correct endpoint', () async {
    late http.Request captured;
    final service = _service((request) async {
      captured = request;
      return http.Response(
        jsonEncode({'message': 'If the account exists, instructions will be sent.'}),
        200,
      );
    });
    addTearDown(service.dispose);

    await service.requestPasswordReset(
      identifier: ' user@example.com ',
    );

    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/auth/password/forgot');
    expect(jsonDecode(captured.body), {'identifier': 'user@example.com'});
  });

  test('Phone OTP verification returns the reset token', () async {
    late http.Request captured;
    final service = _service((request) async {
      captured = request;
      return http.Response(
        jsonEncode({
          'reset_token': 'test-reset-token',
          'token_type': 'bearer',
        }),
        200,
      );
    });
    addTearDown(service.dispose);

    final token = await service.verifyPhonePasswordResetOtp(
      phoneNumber: ' 09123456789 ',
      otp: ' 123456 ',
    );

    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/auth/password/verify-otp');
    expect(
      jsonDecode(captured.body),
      {'phone_number': '09123456789', 'otp': '123456'},
    );
    expect(token, 'test-reset-token');
  });

  test('Password reset sends the reset token and new password', () async {
    late http.Request captured;
    final service = _service((request) async {
      captured = request;
      return http.Response(
        jsonEncode({'message': 'Password has been reset successfully'}),
        200,
      );
    });
    addTearDown(service.dispose);

    await service.resetPassword(
      token: 'test-reset-token',
      newPassword: 'new-secure-password-123',
    );

    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/auth/password/reset');
    expect(
      jsonDecode(captured.body),
      {
        'token': 'test-reset-token',
        'new_password': 'new-secure-password-123',
      },
    );
  });

  test('Recovery errors do not expose server internals', () async {
    final service = _service(
      (_) async => http.Response(
        '{"detail":"secret server trace"}',
        500,
      ),
    );
    addTearDown(service.dispose);

    await expectLater(
      service.requestPasswordReset(identifier: 'user@example.com'),
      throwsA(
        isA<AuthException>().having(
          (error) => error.message,
          'message',
          isNot(contains('secret server trace')),
        ),
      ),
    );
  });
}

AuthService _service(
  Future<http.Response> Function(http.Request) handler,
) {
  return AuthService.forTesting(
    client: MockClient(handler),
    tokenStore: _FakeTokenStore(),
  );
}

class _FakeTokenStore implements AuthTokenStore {
  String? token;

  @override
  Future<void> delete() async {
    token = null;
  }

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async {
    token = value;
  }
}
