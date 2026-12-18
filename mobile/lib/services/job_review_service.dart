import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_service.dart';

class ReviewJob {
  const ReviewJob({
    required this.id,
    required this.companyId,
    required this.employerUserId,
    required this.title,
    required this.description,
    required this.location,
    required this.employmentType,
    required this.status,
    required this.isActive,
    this.requirements,
    this.salaryMin,
    this.salaryMax,
    this.salaryCurrency = 'MMK',
    this.rejectionReason,
    this.createdAt,
  });

  final String id;
  final String companyId;
  final String employerUserId;
  final String title;
  final String description;
  final String location;
  final String employmentType;
  final String status;
  final bool isActive;
  final String? requirements;
  final num? salaryMin;
  final num? salaryMax;
  final String salaryCurrency;
  final String? rejectionReason;
  final DateTime? createdAt;

  factory ReviewJob.fromJson(Map<String, dynamic> json) {
    return ReviewJob(
      id: json['id'] as String,
      companyId: json['company_id'] as String,
      employerUserId: json['employer_user_id'] as String,
      title: json['title'] as String,
      description: json['description'] as String,
      location: json['location'] as String,
      employmentType: json['employment_type'] as String,
      status: json['status'] as String,
      isActive: json['is_active'] as bool? ?? true,
      requirements: json['requirements'] as String?,
      salaryMin: json['salary_min'] as num?,
      salaryMax: json['salary_max'] as num?,
      salaryCurrency: json['salary_currency'] as String? ?? 'MMK',
      rejectionReason: json['rejection_reason'] as String?,
      createdAt: json['created_at'] == null
          ? null
          : DateTime.tryParse(json['created_at'] as String),
    );
  }
}

abstract interface class JobReviewRepository {
  Future<List<ReviewJob>> listPending();

  Future<void> review(String jobId, String status, {String? rejectionReason});
}

class JobReviewServiceException implements Exception {
  const JobReviewServiceException(this.statusCode, this.message);

  final int? statusCode;
  final String message;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

class JobReviewService implements JobReviewRepository {
  JobReviewService._({
    http.Client? client,
    Future<String?> Function()? tokenReader,
  }) : _client = client ?? http.Client(),
       _tokenReader = tokenReader ?? AuthService.instance.readToken;

  static final instance = JobReviewService._();

  factory JobReviewService.forTesting({
    required http.Client client,
    required Future<String?> Function() tokenReader,
  }) {
    return JobReviewService._(client: client, tokenReader: tokenReader);
  }

  final http.Client _client;
  final Future<String?> Function() _tokenReader;

  Future<Map<String, String>> _headers() async {
    final token = await _tokenReader();

    if (token == null || token.trim().isEmpty) {
      throw const JobReviewServiceException(
        401,
        'အကောင့်ဝင်ရောက်ရန် လိုအပ်ပါသည်။',
      );
    }

    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  JobReviewServiceException _responseException(int statusCode) {
    switch (statusCode) {
      case 401:
        return const JobReviewServiceException(
          401,
          'အကောင့်ဝင်ရောက်မှု သက်တမ်းကုန်ဆုံးသွားပါပြီ။',
        );
      case 403:
        return const JobReviewServiceException(
          403,
          'ဤလုပ်ဆောင်ချက်အတွက် ခွင့်ပြုချက်မရှိပါ။',
        );
      case 404:
        return const JobReviewServiceException(404, 'အချက်အလက်ကို ရှာမတွေ့ပါ။');
      case 409:
        return const JobReviewServiceException(
          409,
          'ဤ Job ကို ပြောင်းလဲ၍မရတော့ပါ။',
        );
      case 422:
        return const JobReviewServiceException(
          422,
          'ထည့်သွင်းထားသော အချက်အလက်များ မမှန်ကန်ပါ။',
        );
      case 429:
        return const JobReviewServiceException(
          429,
          'လုပ်ဆောင်မှုများလွန်းနေပါသည်။ ခဏစောင့်ပြီး ပြန်ကြိုးစားပါ။',
        );
      default:
        return const JobReviewServiceException(
          null,
          'Server နှင့် ဆက်သွယ်ရာတွင် အမှားဖြစ်ပွားခဲ့ပါသည်။',
        );
    }
  }

  @override
  Future<List<ReviewJob>> listPending() async {
    try {
      final response = await _client
          .get(
            Uri.parse(
              '$apiBaseUrl/api/v1/jobs/review-queue'
              '?status=pending&skip=0&limit=100',
            ),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _responseException(response.statusCode);
      }

      final decoded = jsonDecode(response.body);

      if (decoded is! List) {
        throw const FormatException('Invalid job list');
      }

      return decoded.map((item) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('Invalid job item');
        }
        return ReviewJob.fromJson(item);
      }).toList();
    } on JobReviewServiceException {
      rethrow;
    } on FormatException {
      throw const JobReviewServiceException(
        null,
        'Server မှရရှိသော Job အချက်အလက် မမှန်ကန်ပါ။',
      );
    } catch (_) {
      throw const JobReviewServiceException(
        null,
        'Job များရယူရာတွင် အမှားဖြစ်ပွားခဲ့ပါသည်။',
      );
    }
  }

  @override
  Future<void> review(
    String jobId,
    String status, {
    String? rejectionReason,
  }) async {
    if (jobId.trim().isEmpty ||
        (status != 'approved' && status != 'rejected')) {
      throw const JobReviewServiceException(
        null,
        'Job Approval အချက်အလက် မမှန်ကန်ပါ။',
      );
    }

    final reason = rejectionReason?.trim();

    if (status == 'rejected' &&
        (reason == null || reason.length < 3 || reason.length > 2000)) {
      throw const JobReviewServiceException(
        null,
        'Reject လုပ်ရန် အကြောင်းပြချက် အနည်းဆုံး ၃ လုံး ရေးပေးပါ။',
      );
    }

    try {
      final body = <String, dynamic>{
        'status': status,
        if (status == 'rejected') 'rejection_reason': reason,
      };

      final response = await _client
          .patch(
            Uri.parse('$apiBaseUrl/api/v1/jobs/$jobId/review'),
            headers: await _headers(),
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _responseException(response.statusCode);
      }
    } on JobReviewServiceException {
      rethrow;
    } catch (_) {
      throw const JobReviewServiceException(
        null,
        'Job Review လုပ်ဆောင်ရာတွင် အမှားဖြစ်ပွားခဲ့ပါသည်။',
      );
    }
  }
}
