import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seven_stars/services/job_service.dart';

Map<String, dynamic> publicJobJson({
  String id = '11111111-1111-4111-8111-111111111111',
  Object? latitude = 16.8661,
  Object? longitude = 96.1951,
}) {
  return {
    'id': id,
    'company_id': '22222222-2222-4222-8222-222222222222',
    'title': 'Flutter Developer',
    'description': 'Flutter developer wanted.',
    'location': 'Yangon',
    'employment_type': 'Full-time',
    'requirements': 'Flutter and Dart',
    'salary_min': 500000,
    'salary_max': 1000000,
    'salary_currency': 'MMK',
    'created_at': '2026-12-15T10:00:00Z',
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
  group('JobService nearby GPS search', () {
    test('sends coordinates and radius as query parameters', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/jobs');
        expect(request.url.queryParameters['latitude'], '16.8661');
        expect(request.url.queryParameters['longitude'], '96.1951');
        expect(request.url.queryParameters['radius_km'], '10.0');

        return jsonResponse([publicJobJson()]);
      });

      final service = JobService.forTesting(client: client);

      final jobs = await service.listNearby(
        latitude: 16.8661,
        longitude: 96.1951,
        radiusKm: 10,
      );

      expect(jobs, hasLength(1));
      expect(jobs.first.title, 'Flutter Developer');
      expect(jobs.first.latitude, closeTo(16.8661, 0.000001));
      expect(jobs.first.longitude, closeTo(96.1951, 0.000001));

      client.close();
    });

    test('uses default 25 km radius when not specified', () async {
      final client = MockClient((request) async {
        expect(request.url.queryParameters['latitude'], '16.8');
        expect(request.url.queryParameters['longitude'], '96.1');
        expect(request.url.queryParameters['radius_km'], '25.0');

        return jsonResponse([]);
      });

      final service = JobService.forTesting(client: client);

      final jobs = await service.listNearby(latitude: 16.8, longitude: 96.1);

      expect(jobs, isEmpty);

      client.close();
    });

    test('parses GPS coordinates returned as integers', () {
      final job = Job.fromJson(publicJobJson(latitude: 17, longitude: 96));

      expect(job.latitude, 17.0);
      expect(job.longitude, 96.0);
    });

    test('supports jobs without GPS coordinates', () {
      final job = Job.fromJson(publicJobJson(latitude: null, longitude: null));

      expect(job.latitude, isNull);
      expect(job.longitude, isNull);
    });

    test('throws a safe error when nearby API request fails', () async {
      final client = MockClient(
        (_) async =>
            jsonResponse({'detail': 'Internal server error'}, statusCode: 500),
      );

      final service = JobService.forTesting(client: client);

      await expectLater(
        service.listNearby(latitude: 16.8661, longitude: 96.1951),
        throwsA(
          isA<Exception>().having(
            (error) => error.toString(),
            'message',
            contains('Nearby jobs could not be loaded (500)'),
          ),
        ),
      );

      client.close();
    });
  });

  group('JobService pagination', () {
    test('loads all public jobs across multiple pages', () async {
      final requestedSkips = <String>[];

      final client = MockClient((request) async {
        expect(request.url.queryParameters['limit'], '100');
        final skip = request.url.queryParameters['skip']!;
        requestedSkips.add(skip);

        final count = skip == '200' ? 5 : 100;
        return jsonResponse(
          List.generate(count, (index) => publicJobJson(id: 'job-$skip-$index')),
        );
      });

      final service = JobService.forTesting(client: client);
      final jobs = await service.list();

      expect(jobs, hasLength(205));
      expect(requestedSkips, ['0', '100', '200']);

      client.close();
    });

    test('deduplicates jobs repeated across page boundaries', () async {
      final requestedSkips = <String>[];

      final client = MockClient((request) async {
        final skip = request.url.queryParameters['skip']!;
        requestedSkips.add(skip);

        if (skip == '0') {
          return jsonResponse(
            List.generate(
              100,
              (index) => publicJobJson(id: 'job-$index'),
            ),
          );
        }

        return jsonResponse([
          publicJobJson(id: 'job-99'),
          publicJobJson(id: 'job-100'),
        ]);
      });

      final service = JobService.forTesting(client: client);
      final jobs = await service.list();
      final ids = jobs.map((job) => job.id).toList();

      expect(jobs, hasLength(101));
      expect(ids.toSet(), hasLength(101));
      expect(ids.first, 'job-0');
      expect(ids.last, 'job-100');
      expect(requestedSkips, ['0', '100']);

      client.close();
    });

    test('propagates an error when a later page fails', () async {
      final requestedSkips = <String>[];

      final client = MockClient((request) async {
        final skip = request.url.queryParameters['skip']!;
        requestedSkips.add(skip);

        if (skip == '0') {
          return jsonResponse(
            List.generate(
              100,
              (index) => publicJobJson(id: 'first-$index'),
            ),
          );
        }

        return jsonResponse(
          {'detail': 'Internal server error'},
          statusCode: 500,
        );
      });

      final service = JobService.forTesting(client: client);
      try {
        await expectLater(
          service.list(),
          throwsA(
            isA<Exception>().having(
              (error) => error.toString(),
              'message',
              contains('Jobs could not be loaded (500)'),
            ),
          ),
        );
        expect(requestedSkips, ['0', '100']);
      } finally {
        client.close();
      }
    });

    test('paginates nearby jobs while preserving GPS filters', () async {
      final requestedSkips = <String>[];

      final client = MockClient((request) async {
        expect(request.url.queryParameters['limit'], '100');
        expect(request.url.queryParameters['latitude'], '16.8661');
        expect(request.url.queryParameters['longitude'], '96.1951');
        expect(request.url.queryParameters['radius_km'], '10.0');

        final skip = request.url.queryParameters['skip']!;
        requestedSkips.add(skip);

        final count = skip == '0' ? 100 : 1;
        return jsonResponse(
          List.generate(count, (index) => publicJobJson(id: 'nearby-$skip-$index')),
        );
      });

      final service = JobService.forTesting(client: client);
      final jobs = await service.listNearby(
        latitude: 16.8661,
        longitude: 96.1951,
        radiusKm: 10,
      );

      expect(jobs, hasLength(101));
      expect(requestedSkips, ['0', '100']);

      client.close();
    });
  });

}
