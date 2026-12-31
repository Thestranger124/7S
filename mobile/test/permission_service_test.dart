import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seven_stars/services/permission_service.dart';

void main() {
  group('MyPermissions', () {
    test('parses permissions and recognizes Owner role', () {
      final result = MyPermissions.fromJson({
        'user_id': 'user-001',
        'role': 'owner',
        'permissions': [],
      });

      expect(result.userId, 'user-001');
      expect(result.role, 'owner');
      expect(result.canApproveJobs, isTrue);
    });

    test('parses map-based role and permission list', () {
      final result = MyPermissions.fromJson({
        'user_id': 'user-002',
        'role': {'value': 'admin'},
        'permissions': ['jobs.approve', 'users.view'],
      });

      expect(result.role, 'admin');
      expect(result.permissions, containsAll(['jobs.approve', 'users.view']));
      expect(result.canApproveJobs, isTrue);
    });

    test('does not grant approval to a user without permission', () {
      final result = MyPermissions.fromJson({
        'user_id': 'user-003',
        'role': 'worker',
        'permissions': [],
      });

      expect(result.canApproveJobs, isFalse);
    });

    test('ignores non-string permission entries and removes duplicates', () {
      final result = MyPermissions.fromJson({
        'user_id': 'user-004',
        'role': 'staff',
        'permissions': ['jobs.approve', 123, null, 'jobs.approve'],
      });

      expect(result.permissions, {'jobs.approve'});
    });
  });

  group('PermissionService', () {
    PermissionService createService(
      Future<http.Response> Function(http.Request) handler, {
      Future<String?> Function()? tokenReader,
    }) {
      return PermissionService.forTesting(
        client: MockClient(handler),
        tokenReader: tokenReader ?? () async => 'test-token',
      );
    }

    test('loads current user permissions successfully', () async {
      final service = createService((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/permissions/me');
        expect(request.headers['Accept'], 'application/json');
        expect(request.headers['Authorization'], 'Bearer test-token');

        return http.Response(
          jsonEncode({
            'user_id': 'user-001',
            'role': 'owner',
            'permissions': ['jobs.approve'],
          }),
          200,
        );
      });

      final result = await service.loadMine();

      expect(result.userId, 'user-001');
      expect(result.role, 'owner');
      expect(result.canApproveJobs, isTrue);
    });

    test('rejects missing token without sending HTTP request', () async {
      final service = createService(
        (_) async {
          fail('HTTP request must not be sent without a token.');
        },
        tokenReader: () async => null,
      );

      await expectLater(
        service.loadMine(),
        throwsA(
          isA<PermissionServiceException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue),
        ),
      );
    });

    test('rejects empty token without sending HTTP request', () async {
      final service = createService(
        (_) async {
          fail('HTTP request must not be sent with an empty token.');
        },
        tokenReader: () async => '',
      );

      await expectLater(
        service.loadMine(),
        throwsA(
          isA<PermissionServiceException>()
              .having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    });

    for (final statusCode in [401, 403, 429, 500]) {
      test('handles HTTP $statusCode response safely', () async {
        final service = createService(
          (_) async => http.Response(
            jsonEncode({'detail': 'internal server detail'}),
            statusCode,
          ),
        );

        await expectLater(
          service.loadMine(),
          throwsA(
            isA<PermissionServiceException>()
                .having((e) => e.statusCode, 'statusCode', statusCode)
                .having(
                  (e) => e.message,
                  'message',
                  isNot(contains('internal server detail')),
                ),
          ),
        );
      });
    }

    test('rejects invalid JSON response', () async {
      final service = createService(
        (_) async => http.Response('not-json', 200),
      );

      await expectLater(
        service.loadMine(),
        throwsA(
          isA<PermissionServiceException>()
              .having((e) => e.statusCode, 'statusCode', isNull)
              .having(
                (e) => e.message,
                'message',
                contains('Invalid permissions response'),
              ),
        ),
      );
    });

    test('rejects non-object JSON response', () async {
      final service = createService(
        (_) async => http.Response(jsonEncode(['invalid']), 200),
      );

      await expectLater(
        service.loadMine(),
        throwsA(
          isA<PermissionServiceException>().having(
            (e) => e.message,
            'message',
            contains('Invalid permissions response'),
          ),
        ),
      );
    });

    test('handles malformed permission fields as invalid response', () async {
      final service = createService(
        (_) async => http.Response(
          jsonEncode({
            'user_id': 123,
            'role': 'worker',
            'permissions': [],
          }),
          200,
        ),
      );

      await expectLater(
        service.loadMine(),
        throwsA(
          isA<PermissionServiceException>().having(
            (e) => e.message,
            'message',
            contains('Invalid permissions response'),
          ),
        ),
      );
    });

    test('handles network errors without exposing internal details', () async {
      final service = createService((_) async {
        throw Exception('private network detail');
      });

      await expectLater(
        service.loadMine(),
        throwsA(
          isA<PermissionServiceException>()
              .having((e) => e.statusCode, 'statusCode', isNull)
              .having(
                (e) => e.message,
                'message',
                allOf(
                  contains('Network error'),
                  isNot(contains('private network detail')),
                ),
              ),
        ),
      );
    });
  });
}
