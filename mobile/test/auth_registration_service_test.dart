import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seven_stars/services/auth_service.dart';

void main() {
  test(
    'Worker registration keeps the existing endpoint and request schema',
    () async {
      late http.Request captured;
      final service = _service((request) async {
        captured = request;
        return http.Response(jsonEncode(_userJson(role: 'worker')), 201);
      });
      addTearDown(service.dispose);

      final user = await service.register(
        fullName: ' Worker Name ',
        email: ' worker@example.com ',
        password: 'long-password-123',
      );

      expect(captured.url.path, '/api/v1/auth/register');
      expect(jsonDecode(captured.body), {
        'full_name': 'Worker Name',
        'email': 'worker@example.com',
        'password': 'long-password-123',
      });
      expect(user.role, 'worker');
    },
  );

  test(
    'Employer no-token response requires manual login and stores no token',
    () async {
      late http.Request captured;
      final tokenStore = _FakeTokenStore();
      final service = _service((request) async {
        captured = request;
        return http.Response(jsonEncode(_userJson(role: 'employer')), 201);
      }, tokenStore: tokenStore);
      addTearDown(service.dispose);

      final result = await service.registerEmployer(
        fullName: ' Employer Name ',
        email: ' employer@example.com ',
        password: 'long-password-123',
      );

      expect(captured.url.path, '/api/v1/auth/register/employer');
      expect(jsonDecode(captured.body), {
        'full_name': 'Employer Name',
        'email': 'employer@example.com',
        'password': 'long-password-123',
      });
      expect(result.user.role, 'employer');
      expect(result.authenticated, isFalse);
      expect(tokenStore.token, isNull);
    },
  );

  test(
    'Employer token response stores token and verifies /auth/me role',
    () async {
      final paths = <String>[];
      final tokenStore = _FakeTokenStore();
      final service = _service((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/api/v1/auth/register/employer') {
          return http.Response(
            jsonEncode({
              ..._userJson(role: 'employer'),
              'access_token': 'test-token',
            }),
            201,
          );
        }
        expect(request.headers['authorization'], 'Bearer test-token');
        return http.Response(jsonEncode(_userJson(role: 'employer')), 200);
      }, tokenStore: tokenStore);
      addTearDown(service.dispose);

      final result = await service.registerEmployer(
        fullName: 'Employer Name',
        email: 'employer@example.com',
        password: 'long-password-123',
      );

      expect(paths, ['/api/v1/auth/register/employer', '/api/v1/auth/me']);
      expect(tokenStore.token, 'test-token');
      expect(result.authenticated, isTrue);
      expect(result.user.role, 'employer');
    },
  );

  test(
    'Employer token is cleared when /auth/me reports another role',
    () async {
      final tokenStore = _FakeTokenStore();
      final service = _service((request) async {
        if (request.url.path == '/api/v1/auth/register/employer') {
          return http.Response(
            jsonEncode({
              ..._userJson(role: 'worker'),
              'access_token': 'test-token',
            }),
            201,
          );
        }
        return http.Response(jsonEncode(_userJson(role: 'worker')), 200);
      }, tokenStore: tokenStore);
      addTearDown(service.dispose);

      await expectLater(
        service.registerEmployer(
          fullName: 'Employer Name',
          email: 'employer@example.com',
          password: 'long-password-123',
        ),
        throwsA(isA<AuthException>()),
      );
      expect(tokenStore.token, isNull);
      expect(tokenStore.deleteCalls, 1);
    },
  );

  test(
    'Employer errors are safe and mapped by status without server details',
    () async {
      final cases = <int, String>{
        409: 'already exists',
        403: 'limit has been reached',
        422: 'requirements',
        500: 'temporarily unavailable',
      };

      for (final entry in cases.entries) {
        final service = _service(
          (_) async =>
              http.Response('{"detail":"secret server trace"}', entry.key),
        );
        addTearDown(service.dispose);

        try {
          await service.registerEmployer(
            fullName: 'Employer Name',
            email: 'employer@example.com',
            password: 'long-password-123',
          );
          fail('Expected registration to fail for HTTP ${entry.key}');
        } on AuthException catch (error) {
          expect(error.message, contains(entry.value));
          expect(error.message, isNot(contains('secret server trace')));
        }
      }
    },
  );
}

AuthService _service(
  Future<http.Response> Function(http.Request) handler, {
  _FakeTokenStore? tokenStore,
}) => AuthService.forTesting(
  client: MockClient(handler),
  tokenStore: tokenStore ?? _FakeTokenStore(),
);

Map<String, dynamic> _userJson({required String role}) => {
  'id': 'user-id',
  'email': 'employer@example.com',
  'full_name': 'Employer Name',
  'role': role,
  'is_active': true,
};

class _FakeTokenStore implements AuthTokenStore {
  String? token;
  int deleteCalls = 0;

  @override
  Future<void> delete() async {
    token = null;
    deleteCalls++;
  }

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String value) async {
    token = value;
  }
}
