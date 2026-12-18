import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seven_stars/services/owner_company_review_service.dart';

void main() {
  const companyJson = {
    'id': 'company-001',
    'owner_id': 'employer-001',
    'name': 'Test Company',
    'business_type': 'Technology',
    'address': 'Yangon',
    'phone': '09123456789',
    'contact_email': 'test@example.com',
    'description': 'Test description',
    'logo_url': null,
    'status': 'pending',
    'reviewed_by': null,
    'reviewed_at': null,
    'rejection_reason': null,
    'created_at': '2026-12-17T10:00:00Z',
    'updated_at': '2026-12-17T10:00:00Z',
  };

  OwnerCompanyReviewService createService(
    Future<http.Response> Function(http.Request) handler, {
    Future<String?> Function()? tokenReader,
  }) {
    return OwnerCompanyReviewService.forTesting(
      client: MockClient(handler),
      tokenReader: tokenReader ?? () async => 'test-token',
    );
  }

  group('OwnerCompanyReviewService', () {
    test('loads pending companies with authentication', () async {
      final service = createService((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, endsWith('/api/v1/owner/companies'));
        expect(request.url.queryParameters['status'], 'pending');
        expect(request.headers['Authorization'], 'Bearer test-token');
        return http.Response(jsonEncode([companyJson]), 200);
      });

      final companies = await service.listPending();

      expect(companies, hasLength(1));
      expect(companies.first.id, 'company-001');
      expect(companies.first.name, 'Test Company');
      expect(companies.first.status, 'pending');
    });

    test('approves a company', () async {
      final service = createService((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, endsWith('/api/v1/owner/companies/company-001/review'));
        expect(jsonDecode(request.body), {'status': 'approved'});
        return http.Response(jsonEncode(companyJson), 200);
      });

      await expectLater(
        service.review('company-001', 'approved'),
        completes,
      );
    });

    test('rejects a company with trimmed reason', () async {
      final service = createService((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['status'], 'rejected');
        expect(body['rejection_reason'], 'Incomplete documents');
        return http.Response(jsonEncode(companyJson), 200);
      });

      await expectLater(
        service.review(
          'company-001',
          'rejected',
          rejectionReason: '  Incomplete documents  ',
        ),
        completes,
      );
    });

    test('does not send request without token', () async {
      final service = createService(
        (request) async => http.Response('', 200),
        tokenReader: () async => null,
      );

      await expectLater(
        service.listPending(),
        throwsA(
          isA<OwnerCompanyReviewException>().having(
            (error) => error.statusCode,
            'statusCode',
            401,
          ),
        ),
      );
    });

    test('handles owner permission denied', () async {
      final service = createService(
        (request) async => http.Response(
          jsonEncode({'detail': 'Forbidden'}),
          403,
        ),
      );

      await expectLater(
        service.listPending(),
        throwsA(
          isA<OwnerCompanyReviewException>().having(
            (error) => error.statusCode,
            'statusCode',
            403,
          ),
        ),
      );
    });

    test('reject requires a reason of at least three characters', () async {
      final service = createService((request) async {
        fail('Request should not be sent');
      });

      await expectLater(
        service.review(
          'company-001',
          'rejected',
          rejectionReason: 'ab',
        ),
        throwsA(isA<OwnerCompanyReviewException>()),
      );
    });

    test('reject reason cannot exceed 2000 characters', () async {
      final service = createService((request) async {
        fail('Request should not be sent');
      });

      await expectLater(
        service.review(
          'company-001',
          'rejected',
          rejectionReason: 'a' * 2001,
        ),
        throwsA(isA<OwnerCompanyReviewException>()),
      );
    });

    test('rejects unsupported review status locally', () async {
      final service = createService((request) async {
        fail('Request should not be sent');
      });

      await expectLater(
        service.review('company-001', 'pending'),
        throwsA(isA<OwnerCompanyReviewException>()),
      );
    });
  });
}
