import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seven_stars/services/application_service.dart';

const applicationId = '11111111-1111-4111-8111-111111111111';
const jobId = '22222222-2222-4222-8222-222222222222';

Map<String, dynamic> applicationJson({String status = 'pending'}) {
  return {
    'id': applicationId,
    'job_id': jobId,
    'job_title': 'Python Developer',
    'worker_full_name': 'Test Worker',
    'resume_text': 'Flutter developer',
    'resume_media_id': null,
    'cover_letter': 'I am interested.',
    'status': status,
    'employer_note': null,
    'reviewed_at': null,
    'created_at': '2026-12-15T10:00:00Z',
    'updated_at': '2026-12-15T10:00:00Z',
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
  group('ApplicationService', () {
    test('apply sends authenticated request and parses response', () async {
      var requestReceived = false;

      final client = MockClient((request) async {
        requestReceived = true;

        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/applications');
        expect(request.headers['authorization'], 'Bearer test-token');

        final body = jsonDecode(request.body) as Map<String, dynamic>;

        expect(body['job_id'], jobId);
        expect(body['resume_text'], 'Flutter developer');
        expect(body['cover_letter'], 'I am interested.');

        return jsonResponse(applicationJson(), statusCode: 201);
      });

      final service = ApplicationService.forTesting(
        client: client,
        tokenReader: () async => 'test-token',
      );

      final result = await service.apply(
        jobId: jobId,
        resumeText: ' Flutter developer ',
        coverLetter: ' I am interested. ',
      );

      expect(requestReceived, isTrue);
      expect(result.id, applicationId);
      expect(result.jobId, jobId);
      expect(result.jobTitle, 'Python Developer');
      expect(result.workerFullName, 'Test Worker');
      expect(result.status, 'pending');

      client.close();
    });

    test('apply supports optional resume and cover letter', () async {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;

        expect(body.keys.toSet(), {'job_id'});
        expect(body['job_id'], jobId);

        return jsonResponse(applicationJson(), statusCode: 201);
      });

      final service = ApplicationService.forTesting(
        client: client,
        tokenReader: () async => 'test-token',
      );

      await service.apply(jobId: jobId);

      client.close();
    });

    test('duplicate application returns safe conflict message', () async {
      final client = MockClient(
        (_) async => jsonResponse({
          'detail': 'You have already applied for this job.',
        }, statusCode: 409),
      );

      final service = ApplicationService.forTesting(
        client: client,
        tokenReader: () async => 'test-token',
      );

      expect(
        () => service.apply(jobId: jobId),
        throwsA(
          isA<ApplicationException>().having(
            (error) => error.message,
            'message',
            contains('လျှောက်ထားပြီးသား'),
          ),
        ),
      );

      client.close();
    });

    test('missing token prevents API request', () async {
      var requestSent = false;

      final client = MockClient((_) async {
        requestSent = true;
        return jsonResponse({});
      });

      final service = ApplicationService.forTesting(
        client: client,
        tokenReader: () async => null,
      );

      await expectLater(
        service.listMine(),
        throwsA(isA<ApplicationException>()),
      );

      expect(requestSent, isFalse);

      client.close();
    });

    test('listMine parses application list', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/applications/mine');

        return jsonResponse([
          applicationJson(),
          applicationJson(status: 'shortlisted'),
        ]);
      });

      final service = ApplicationService.forTesting(
        client: client,
        tokenReader: () async => 'test-token',
      );

      final results = await service.listMine();

      expect(results, hasLength(2));
      expect(results.first.status, 'pending');
      expect(results.last.status, 'shortlisted');

      client.close();
    });

    test('employer list uses employer endpoint', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/applications/employer');

        return jsonResponse([applicationJson()]);
      });

      final service = ApplicationService.forTesting(
        client: client,
        tokenReader: () async => 'employer-token',
      );

      final results = await service.listEmployerApplications();

      expect(results, hasLength(1));

      client.close();
    });

    test('review sends valid status and employer note', () async {
      final client = MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/api/v1/applications/$applicationId/review');

        final body = jsonDecode(request.body) as Map<String, dynamic>;

        expect(body['status'], 'shortlisted');
        expect(body['employer_note'], 'Interview requested.');

        return jsonResponse(applicationJson(status: 'shortlisted'));
      });

      final service = ApplicationService.forTesting(
        client: client,
        tokenReader: () async => 'employer-token',
      );

      final result = await service.review(
        applicationId: applicationId,
        status: 'shortlisted',
        employerNote: ' Interview requested. ',
      );

      expect(result.status, 'shortlisted');

      client.close();
    });

    test('review rejects unsupported status locally', () async {
      final client = MockClient((_) async => jsonResponse(applicationJson()));

      final service = ApplicationService.forTesting(
        client: client,
        tokenReader: () async => 'employer-token',
      );

      await expectLater(
        service.review(applicationId: applicationId, status: 'pending'),
        throwsA(isA<ApplicationException>()),
      );

      client.close();
    });

    test('resume preview rejects non-HTTPS URL', () async {
      final client = MockClient(
        (_) async => jsonResponse({
          'signed_url': 'http://storage.example/private-resume.pdf',
          'expires_in': 300,
        }),
      );

      final service = ApplicationService.forTesting(
        client: client,
        tokenReader: () async => 'test-token',
      );

      await expectLater(
        service.previewResume(applicationId),
        throwsA(
          isA<ApplicationException>().having(
            (error) => error.message,
            'message',
            contains('လုံခြုံမှုမရှိ'),
          ),
        ),
      );

      client.close();
    });

    test('unauthorized response is handled safely', () async {
      final client = MockClient(
        (_) async => jsonResponse({'detail': 'Unauthorized'}, statusCode: 401),
      );

      final service = ApplicationService.forTesting(
        client: client,
        tokenReader: () async => 'expired-token',
      );

      await expectLater(
        service.listMine(),
        throwsA(
          isA<ApplicationException>().having(
            (error) => error.message,
            'message',
            contains('Login သက်တမ်းကုန်'),
          ),
        ),
      );

      client.close();
    });
  });
}
