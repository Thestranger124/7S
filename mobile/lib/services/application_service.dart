import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'auth_service.dart';

class ApplicationException implements Exception {
  const ApplicationException(this.message);

  final String message;

  @override
  String toString() => message;
}

class JobApplication {
  const JobApplication({
    required this.id,
    required this.jobId,
    required this.status,
    required this.createdAt,
    this.workerFullName,
    this.jobTitle,
    this.resumeText,
    this.resumeMediaId,
    this.coverLetter,
    this.employerNote,
    this.reviewedAt,
  });

  final String id;
  final String jobId;
  final String? workerFullName;
  final String? jobTitle;
  final String status;
  final String? resumeText;
  final String? resumeMediaId;
  final String? coverLetter;
  final String? employerNote;
  final DateTime? reviewedAt;
  final DateTime createdAt;

  factory JobApplication.fromJson(Map<String, dynamic> json) {
    return JobApplication(
      id: json['id'] as String,
      jobId: json['job_id'] as String,
      workerFullName: json['worker_full_name'] as String?,
      jobTitle: json['job_title'] as String?,
      status: json['status'] as String,
      resumeText: json['resume_text'] as String?,
      resumeMediaId: json['resume_media_id'] as String?,
      coverLetter: json['cover_letter'] as String?,
      employerNote: json['employer_note'] as String?,
      reviewedAt: json['reviewed_at'] == null
          ? null
          : DateTime.tryParse(json['reviewed_at'] as String),
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }
}

abstract interface class ApplicationRepository {
  Future<JobApplication> apply({
    required String jobId,
    String? resumeText,
    String? resumeMediaId,
    String? coverLetter,
  });

  Future<List<JobApplication>> listMine();

  Future<List<JobApplication>> listEmployerApplications();

  Future<JobApplication> review({
    required String applicationId,
    required String status,
    String? employerNote,
  });

  Future<void> previewResume(String applicationId);
}

class ApplicationService implements ApplicationRepository {
  ApplicationService._({
    http.Client? client,
    Future<String?> Function()? tokenReader,
  }) : _client = client ?? http.Client(),
       _tokenReader = tokenReader ?? AuthService.instance.readToken;

  factory ApplicationService.forTesting({
    required http.Client client,
    required Future<String?> Function() tokenReader,
  }) {
    return ApplicationService._(client: client, tokenReader: tokenReader);
  }

  static final ApplicationService instance = ApplicationService._();

  final http.Client _client;
  final Future<String?> Function() _tokenReader;

  Uri _uri(String path) => Uri.parse('$apiBaseUrl$path');

  Future<Map<String, String>> _headers() async {
    final token = await _tokenReader();

    if (token == null || token.isEmpty) {
      throw const ApplicationException('ဆက်လက်လုပ်ဆောင်ရန် Login ဝင်ပါ။');
    }

    return {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
  }

  String _errorMessage(http.Response response) {
    if (response.statusCode == 401) {
      return 'Login သက်တမ်းကုန်သွားပါပြီ။ ပြန်လည်ဝင်ရောက်ပါ။';
    }

    if (response.statusCode == 403) {
      return 'ဤလုပ်ဆောင်ချက်ကို အသုံးပြုခွင့်မရှိပါ။';
    }

    if (response.statusCode == 404) {
      return 'တောင်းဆိုထားသော အချက်အလက်ကို ရှာမတွေ့ပါ။';
    }

    if (response.statusCode == 409) {
      return 'ဤအလုပ်ကို လျှောက်ထားပြီးသားဖြစ်နိုင်ပါသည်။';
    }

    if (response.statusCode == 422) {
      return 'ထည့်သွင်းထားသော အချက်အလက်များကို ပြန်စစ်ပါ။';
    }

    if (response.statusCode == 429) {
      return 'ကြိုးစားမှုများလွန်းနေပါသည်။ ခဏစောင့်ပြီး ပြန်လုပ်ပါ။';
    }

    try {
      final body = jsonDecode(response.body);
      final detail = body is Map<String, dynamic> ? body['detail'] : null;

      if (detail is String && detail.isNotEmpty) {
        return detail;
      }
    } catch (_) {
      // Use the safe fallback below.
    }

    return 'လုပ်ဆောင်မှု မအောင်မြင်ပါ။ ထပ်မံကြိုးစားပါ။';
  }

  JobApplication _parseApplication(http.Response response) {
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw ApplicationException(_errorMessage(response));
    }

    try {
      return JobApplication.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } catch (_) {
      throw const ApplicationException(
        'Server မှ မှန်ကန်သော Application အချက်အလက် မရရှိပါ။',
      );
    }
  }

  List<JobApplication> _parseList(http.Response response) {
    if (response.statusCode != 200) {
      throw ApplicationException(_errorMessage(response));
    }

    try {
      final data = jsonDecode(response.body) as List<dynamic>;

      return data
          .map((item) => JobApplication.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      throw const ApplicationException('Application စာရင်းကို ဖတ်၍မရပါ။');
    }
  }

  @override
  Future<JobApplication> apply({
    required String jobId,
    String? resumeText,
    String? resumeMediaId,
    String? coverLetter,
  }) async {
    final payload = <String, dynamic>{
      'job_id': jobId,
      if (resumeText != null && resumeText.trim().isNotEmpty)
        'resume_text': resumeText.trim(),
      if (resumeMediaId != null && resumeMediaId.isNotEmpty)
        'resume_media_id': resumeMediaId,
      if (coverLetter != null && coverLetter.trim().isNotEmpty)
        'cover_letter': coverLetter.trim(),
    };

    try {
      final response = await _client
          .post(
            _uri('/api/v1/applications'),
            headers: await _headers(),
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 30));

      return _parseApplication(response);
    } on ApplicationException {
      rethrow;
    } catch (_) {
      throw const ApplicationException(
        'အလုပ်လျှောက်ထား၍ မရပါ။ Internet ချိတ်ဆက်မှုကို စစ်ဆေးပါ။',
      );
    }
  }

  @override
  Future<List<JobApplication>> listMine() async {
    try {
      final response = await _client
          .get(_uri('/api/v1/applications/mine'), headers: await _headers())
          .timeout(const Duration(seconds: 30));

      return _parseList(response);
    } on ApplicationException {
      rethrow;
    } catch (_) {
      throw const ApplicationException(
        'သင်လျှောက်ထားသော အလုပ်စာရင်းကို ရယူ၍မရပါ။',
      );
    }
  }

  @override
  Future<List<JobApplication>> listEmployerApplications() async {
    try {
      final response = await _client
          .get(_uri('/api/v1/applications/employer'), headers: await _headers())
          .timeout(const Duration(seconds: 30));

      return _parseList(response);
    } on ApplicationException {
      rethrow;
    } catch (_) {
      throw const ApplicationException('Applicant စာရင်းကို ရယူ၍မရပါ။');
    }
  }

  @override
  Future<JobApplication> review({
    required String applicationId,
    required String status,
    String? employerNote,
  }) async {
    const allowedStatuses = {'reviewing', 'shortlisted', 'rejected', 'hired'};

    if (!allowedStatuses.contains(status)) {
      throw const ApplicationException(
        'မမှန်ကန်သော Application Status ဖြစ်ပါသည်။',
      );
    }

    try {
      final response = await _client
          .patch(
            _uri('/api/v1/applications/$applicationId/review'),
            headers: await _headers(),
            body: jsonEncode({
              'status': status,
              if (employerNote != null && employerNote.trim().isNotEmpty)
                'employer_note': employerNote.trim(),
            }),
          )
          .timeout(const Duration(seconds: 30));

      return _parseApplication(response);
    } on ApplicationException {
      rethrow;
    } catch (_) {
      throw const ApplicationException('Application Status ပြောင်းလဲ၍ မရပါ။');
    }
  }

  @override
  Future<void> previewResume(String applicationId) async {
    try {
      final response = await _client
          .get(
            _uri('/api/v1/applications/$applicationId/resume'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw ApplicationException(_errorMessage(response));
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final signedUrl = data['signed_url'];

      if (signedUrl is! String || signedUrl.isEmpty) {
        throw const ApplicationException('Resume Preview URL မမှန်ကန်ပါ။');
      }

      final uri = Uri.tryParse(signedUrl);

      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw const ApplicationException('Resume URL သည် လုံခြုံမှုမရှိပါ။');
      }

      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);

      if (!opened) {
        throw const ApplicationException('Resume ဖိုင်ကို ဖွင့်၍မရပါ။');
      }
    } on ApplicationException {
      rethrow;
    } catch (_) {
      throw const ApplicationException(
        'Resume Preview မအောင်မြင်ပါ။ Internet ကို စစ်ဆေးပါ။',
      );
    }
  }
}
