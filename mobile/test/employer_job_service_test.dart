import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seven_stars/services/employer_job_service.dart';

const jobId = '11111111-1111-4111-8111-111111111111';
const companyId = '22222222-2222-4222-8222-222222222222';

Map<String, dynamic> jobJson({
  String status = 'pending',
  bool isActive = true,
  Object? latitude,
  Object? longitude,
}) {
  return {
    'id': jobId,
    'company_id': companyId,
    'employer_user_id': '33333333-3333-4333-8333-333333333333',
    'title': 'Flutter Developer',
    'description': 'We are looking for an experienced Flutter developer.',
    'location': 'Yangon',
    'employment_type': 'Full-time',
    'requirements': 'Flutter and Dart experience',
    'salary_min': 500000,
    'salary_max': 1000000,
    'salary_currency': 'MMK',
    'status': status,
    'is_active': isActive,
    'reviewed_by': null,
    'reviewed_at': null,
    'rejection_reason': null,
    'created_at': '2026-12-15T10:00:00Z',
    'updated_at': '2026-12-15T10:00:00Z',
    'latitude': latitude,
    'longitude': longitude,
  };
}

http.Response jsonResponse(Object body, {int statusCode = 200}) {
  return http.Response(
    jsonEncode(body),
    statusCode,
    headers: {'content-type': 'application/json'},
  );
}

void main() {
  group('EmployerJobService', () {
    test('listMine sends authenticated GET and parses jobs', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/jobs/mine');
        expect(request.headers['authorization'], 'Bearer employer-token');

        return jsonResponse([
          jobJson(),
          jobJson(status: 'approved', isActive: false),
        ]);
      });

      final service = EmployerJobService.forTesting(
        client: client,
        tokenReader: () async => 'employer-token',
      );

      final jobs = await service.listMine();

      expect(jobs, hasLength(2));
      expect(jobs.first.id, jobId);
      expect(jobs.first.companyId, companyId);
      expect(jobs.first.title, 'Flutter Developer');
      expect(jobs.first.salaryMin, 500000);
      expect(jobs.first.salaryMax, 1000000);
      expect(jobs.first.status, 'pending');
      expect(jobs.last.status, 'approved');
      expect(jobs.last.isActive, isFalse);

      client.close();
    });

    test('create sends correct authenticated POST payload', () async {
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/jobs');
        expect(request.headers['authorization'], 'Bearer employer-token');

        final body = jsonDecode(request.body) as Map<String, dynamic>;

        expect(body['company_id'], companyId);
        expect(body['title'], 'Flutter Developer');
        expect(body['description'], contains('experienced'));
        expect(body['location'], 'Yangon');
        expect(body['employment_type'], 'Full-time');
        expect(body['requirements'], 'Flutter and Dart experience');
        expect(body['salary_min'], 500000);
        expect(body['salary_max'], 1000000);
        expect(body['salary_currency'], 'MMK');

        return jsonResponse(jobJson(), statusCode: 201);
      });

      final service = EmployerJobService.forTesting(
        client: client,
        tokenReader: () async => 'employer-token',
      );

      final result = await service.create(
        const EmployerJobCreateInput(
          companyId: companyId,
          title: ' Flutter Developer ',
          description: ' We are looking for an experienced Flutter developer. ',
          location: ' Yangon ',
          employmentType: ' Full-time ',
          requirements: ' Flutter and Dart experience ',
          salaryMin: 500000,
          salaryMax: 1000000,
        ),
      );

      expect(result.id, jobId);
      expect(result.status, 'pending');

      client.close();
    });

    test('create supports optional requirements and salary', () async {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;

        expect(body['company_id'], companyId);
        expect(body['requirements'], isNull);
        expect(body['salary_min'], isNull);
        expect(body['salary_max'], isNull);
        expect(body['salary_currency'], 'MMK');

        return jsonResponse(jobJson(), statusCode: 201);
      });

      final service = EmployerJobService.forTesting(
        client: client,
        tokenReader: () async => 'employer-token',
      );

      await service.create(
        const EmployerJobCreateInput(
          companyId: companyId,
          title: 'Flutter Developer',
          description: 'We are looking for an experienced Flutter developer.',
          location: 'Yangon',
          employmentType: 'Full-time',
        ),
      );

      client.close();
    });

    test('update sends partial PATCH request', () async {
      final client = MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/api/v1/jobs/$jobId');
        expect(request.headers['authorization'], 'Bearer employer-token');

        final body = jsonDecode(request.body) as Map<String, dynamic>;

        expect(body, {'title': 'Senior Flutter Developer'});

        return jsonResponse(jobJson(status: 'pending'));
      });

      final service = EmployerJobService.forTesting(
        client: client,
        tokenReader: () async => 'employer-token',
      );

      final result = await service.update(
        jobId,
        const EmployerJobUpdateInput(title: ' Senior Flutter Developer '),
      );

      expect(result.id, jobId);

      client.close();
    });

    test('update supports active-only toggle', () async {
      final client = MockClient((request) async {
        expect(request.method, 'PATCH');

        final body = jsonDecode(request.body) as Map<String, dynamic>;

        expect(body, {'is_active': false});

        return jsonResponse(jobJson(status: 'approved', isActive: false));
      });

      final service = EmployerJobService.forTesting(
        client: client,
        tokenReader: () async => 'employer-token',
      );

      final result = await service.update(
        jobId,
        const EmployerJobUpdateInput(isActive: false),
      );

      expect(result.isActive, isFalse);
      expect(result.status, 'approved');

      client.close();
    });

    test('create sends GPS coordinates', () async {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['latitude'], 16.8661);
        expect(body['longitude'], 96.1951);
        return jsonResponse(
          jobJson(latitude: 16.8661, longitude: 96.1951),
          statusCode: 201,
        );
      });

      final service = EmployerJobService.forTesting(
        client: client,
        tokenReader: () async => 'employer-token',
      );

      final result = await service.create(
        const EmployerJobCreateInput(
          companyId: companyId,
          title: 'Flutter Developer',
          description: 'Flutter developer wanted.',
          location: 'Yangon',
          employmentType: 'Full-time',
          latitude: 16.8661,
          longitude: 96.1951,
        ),
      );

      expect(result.latitude, 16.8661);
      expect(result.longitude, 96.1951);
      client.close();
    });

    test('update sends new GPS coordinates', () async {
      final client = MockClient((request) async {
        expect(request.method, 'PATCH');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['latitude'], 16.85);
        expect(body['longitude'], 96.17);

        return jsonResponse(jobJson(latitude: 16.85, longitude: 96.17));
      });

      final service = EmployerJobService.forTesting(
        client: client,
        tokenReader: () async => 'employer-token',
      );

      final result = await service.update(
        jobId,
        const EmployerJobUpdateInput(latitude: 16.85, longitude: 96.17),
      );

      expect(result.latitude, 16.85);
      expect(result.longitude, 96.17);
      client.close();
    });

    test('update clears both GPS coordinates', () async {
      final client = MockClient((request) async {
        expect(request.method, 'PATCH');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body.containsKey('latitude'), isTrue);
        expect(body.containsKey('longitude'), isTrue);
        expect(body['latitude'], isNull);
        expect(body['longitude'], isNull);

        return jsonResponse(jobJson(latitude: null, longitude: null));
      });

      final service = EmployerJobService.forTesting(
        client: client,
        tokenReader: () async => 'employer-token',
      );

      final result = await service.update(
        jobId,
        const EmployerJobUpdateInput(clearCoordinates: true),
      );

      expect(result.latitude, isNull);
      expect(result.longitude, isNull);
      client.close();
    });

    test('missing token prevents API request', () async {
      var requestSent = false;

      final client = MockClient((request) async {
        requestSent = true;
        return jsonResponse([]);
      });

      final service = EmployerJobService.forTesting(
        client: client,
        tokenReader: () async => null,
      );

      await expectLater(
        service.listMine(),
        throwsA(
          isA<EmployerJobServiceException>().having(
            (error) => error.statusCode,
            'statusCode',
            401,
          ),
        ),
      );

      expect(requestSent, isFalse);

      client.close();
    });

    test('unauthorized response returns safe error', () async {
      final client = MockClient(
        (_) async => jsonResponse({'detail': 'Unauthorized'}, statusCode: 401),
      );

      final service = EmployerJobService.forTesting(
        client: client,
        tokenReader: () async => 'expired-token',
      );

      await expectLater(
        service.listMine(),
        throwsA(
          isA<EmployerJobServiceException>().having(
            (error) => error.isUnauthorized,
            'isUnauthorized',
            isTrue,
          ),
        ),
      );

      client.close();
    });

    test('forbidden response rejects job management', () async {
      final client = MockClient(
        (_) async => jsonResponse({'detail': 'Forbidden'}, statusCode: 403),
      );

      final service = EmployerJobService.forTesting(
        client: client,
        tokenReader: () async => 'worker-token',
      );

      await expectLater(
        service.listMine(),
        throwsA(
          isA<EmployerJobServiceException>().having(
            (error) => error.message,
            'message',
            contains('စီမံ'),
          ),
        ),
      );

      client.close();
    });

    test('validation error returns safe message', () async {
      final client = MockClient(
        (_) async =>
            jsonResponse({'detail': 'Invalid salary range'}, statusCode: 422),
      );

      final service = EmployerJobService.forTesting(
        client: client,
        tokenReader: () async => 'employer-token',
      );

      await expectLater(
        service.create(
          const EmployerJobCreateInput(
            companyId: companyId,
            title: 'Flutter Developer',
            description: 'We are looking for an experienced Flutter developer.',
            location: 'Yangon',
            employmentType: 'Full-time',
          ),
        ),
        throwsA(
          isA<EmployerJobServiceException>().having(
            (error) => error.statusCode,
            'statusCode',
            422,
          ),
        ),
      );

      client.close();
    });
  });
}
