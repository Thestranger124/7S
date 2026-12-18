import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:seven_stars/services/job_review_service.dart';

void main() {
  group('JobReviewService', () {
    const jobJson = {
      'id': 'job-001',
      'company_id': 'company-001',
      'employer_user_id': 'employer-001',
      'title': 'Flutter Developer',
      'description': 'Develop mobile applications',
      'location': 'Yangon',
      'employment_type': 'full_time',
      'status': 'pending',
      'is_active': true,
      'requirements': 'Flutter and Dart',
      'salary_min': 500000,
      'salary_max': 1000000,
      'salary_currency': 'MMK',
      'rejection_reason': null,
      'created_at': '2026-12-15T10:00:00Z',
    };

    JobReviewService createService(
      Future<http.Response> Function(http.Request) handler, {
      Future<String?> Function()? tokenReader,
    }) {
      return JobReviewService.forTesting(
        client: MockClient(handler),
        tokenReader: tokenReader ?? () async => 'test-token',
      );
    }

    test('loads pending jobs successfully', () async {
      final service = createService((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, endsWith('/api/v1/jobs/review-queue'));
        expect(request.url.queryParameters['status'], 'pending');
        expect(request.headers['Authorization'], 'Bearer test-token');

        return http.Response(jsonEncode([jobJson]), 200);
      });

      final jobs = await service.listPending();

      expect(jobs, hasLength(1));
      expect(jobs.first.id, 'job-001');
      expect(jobs.first.title, 'Flutter Developer');
      expect(jobs.first.status, 'pending');
      expect(jobs.first.salaryMin, 500000);
      expect(jobs.first.salaryMax, 1000000);
    });

    test('approves a job successfully', () async {
      final service = createService((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, endsWith('/api/v1/jobs/job-001/review'));

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body, {'status': 'approved'});

        return http.Response(jsonEncode(jobJson), 200);
      });

      await expectLater(service.review('job-001', 'approved'), completes);
    });

    test('rejects a job with a reason', () async {
      final service = createService((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;

        expect(body['status'], 'rejected');
        expect(body['rejection_reason'], 'Incomplete job details');

        return http.Response(jsonEncode(jobJson), 200);
      });

      await expectLater(
        service.review(
          'job-001',
          'rejected',
          rejectionReason: '  Incomplete job details  ',
        ),
        completes,
      );
    });

    test('reject requires a reason of at least three characters', () async {
      final service = createService((request) async {
        fail('Request should not be sent');
      });

      await expectLater(
        service.review('job-001', 'rejected', rejectionReason: 'ab'),
        throwsA(isA<JobReviewServiceException>()),
      );
    });

    test('reject reason cannot exceed 2000 characters', () async {
      final service = createService((request) async {
        fail('Request should not be sent');
      });

      await expectLater(
        service.review('job-001', 'rejected', rejectionReason: 'a' * 2001),
        throwsA(isA<JobReviewServiceException>()),
      );
    });

    test('does not send request without authentication', () async {
      final service = createService((request) async {
        fail('Request should not be sent');
      }, tokenReader: () async => null);

      await expectLater(
        service.listPending(),
        throwsA(
          isA<JobReviewServiceException>().having(
            (error) => error.statusCode,
            'statusCode',
            401,
          ),
        ),
      );
    });

    test('handles permission denied response', () async {
      final service = createService((request) async {
        return http.Response(
          jsonEncode({'detail': 'Not enough permissions'}),
          403,
        );
      });

      await expectLater(
        service.listPending(),
        throwsA(
          isA<JobReviewServiceException>().having(
            (error) => error.statusCode,
            'statusCode',
            403,
          ),
        ),
      );
    });

    test('rejects unsupported review status locally', () async {
      final service = createService((request) async {
        fail('Request should not be sent');
      });

      await expectLater(
        service.review('job-001', 'pending'),
        throwsA(isA<JobReviewServiceException>()),
      );
    });
  });
}
