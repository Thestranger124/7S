import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_service.dart';

class EmployerJob {
  const EmployerJob({
    required this.id,
    required this.companyId,
    required this.title,
    required this.description,
    required this.location,
    required this.employmentType,
    required this.requirements,
    required this.salaryMin,
    required this.salaryMax,
    required this.salaryCurrency,
    required this.status,
    required this.isActive,
    required this.rejectionReason,
    required this.createdAt,
    this.latitude,
    this.longitude,
  });

  final String id;
  final String companyId;
  final String title;
  final String description;
  final String location;
  final String employmentType;
  final String? requirements;
  final num? salaryMin;
  final num? salaryMax;
  final String salaryCurrency;
  final String status;
  final bool isActive;
  final String? rejectionReason;
  final DateTime createdAt;
  final double? latitude;
  final double? longitude;

  factory EmployerJob.fromJson(Map<String, dynamic> json) {
    return EmployerJob(
      id: json['id'] as String,
      companyId: json['company_id'] as String,
      title: json['title'] as String,
      description: json['description'] as String,
      location: json['location'] as String,
      employmentType: json['employment_type'] as String,
      requirements: json['requirements'] as String?,
      salaryMin: json['salary_min'] as num?,
      salaryMax: json['salary_max'] as num?,
      salaryCurrency: json['salary_currency'] as String,
      status: json['status'] is String
          ? json['status'] as String
          : (json['status'] as Map<String, dynamic>)['value'] as String,
      isActive: json['is_active'] as bool,
      rejectionReason: json['rejection_reason'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
    );
  }
}

class EmployerJobCreateInput {
  const EmployerJobCreateInput({
    required this.companyId,
    required this.title,
    required this.description,
    required this.location,
    required this.employmentType,
    this.requirements,
    this.salaryMin,
    this.salaryMax,
    this.salaryCurrency = 'MMK',
    this.latitude,
    this.longitude,
  }) : assert((latitude == null) == (longitude == null));

  final String companyId;
  final String title;
  final String description;
  final String location;
  final String employmentType;
  final String? requirements;
  final num? salaryMin;
  final num? salaryMax;
  final String salaryCurrency;
  final double? latitude;
  final double? longitude;

  Map<String, dynamic> toJson() => {
    'company_id': companyId,
    'title': title.trim(),
    'description': description.trim(),
    'location': location.trim(),
    'employment_type': employmentType.trim(),
    'requirements': _clean(requirements),
    'salary_min': salaryMin,
    'salary_max': salaryMax,
    'salary_currency': salaryCurrency.trim().toUpperCase(),
    'latitude': latitude,
    'longitude': longitude,
  };
}

class EmployerJobUpdateInput {
  const EmployerJobUpdateInput({
    this.title,
    this.description,
    this.location,
    this.employmentType,
    this.requirements,
    this.salaryMin,
    this.salaryMax,
    this.salaryCurrency,
    this.isActive,
    this.latitude,
    this.longitude,
    this.clearCoordinates = false,
  }) : assert(
         clearCoordinates ||
             ((latitude == null) == (longitude == null)),
       );

  final String? title;
  final String? description;
  final String? location;
  final String? employmentType;
  final String? requirements;
  final num? salaryMin;
  final num? salaryMax;
  final String? salaryCurrency;
  final bool? isActive;
  final double? latitude;
  final double? longitude;
  final bool clearCoordinates;

  Map<String, dynamic> toJson() {
    final body = <String, dynamic>{};

    if (title != null) body['title'] = title!.trim();
    if (description != null) body['description'] = description!.trim();
    if (location != null) body['location'] = location!.trim();
    if (employmentType != null) {
      body['employment_type'] = employmentType!.trim();
    }
    if (requirements != null) {
      body['requirements'] = _clean(requirements);
    }
    if (salaryMin != null) body['salary_min'] = salaryMin;
    if (salaryMax != null) body['salary_max'] = salaryMax;
    if (salaryCurrency != null) {
      body['salary_currency'] = salaryCurrency!.trim().toUpperCase();
    }
    if (isActive != null) body['is_active'] = isActive;
    if (clearCoordinates) {
      body['latitude'] = null;
      body['longitude'] = null;
    } else if (latitude != null && longitude != null) {
      body['latitude'] = latitude;
      body['longitude'] = longitude;
    }

    return body;
  }
}

String? _clean(String? value) {
  final cleaned = value?.trim();
  return cleaned == null || cleaned.isEmpty ? null : cleaned;
}

abstract interface class EmployerJobRepository {
  Future<List<EmployerJob>> listMine();

  Future<EmployerJob> create(EmployerJobCreateInput input);

  Future<EmployerJob> update(String jobId, EmployerJobUpdateInput input);
}

class EmployerJobServiceException implements Exception {
  const EmployerJobServiceException(this.statusCode, this.message);

  final int? statusCode;
  final String message;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

class EmployerJobService implements EmployerJobRepository {
  EmployerJobService._({
    http.Client? client,
    Future<String?> Function()? tokenReader,
  }) : _client = client ?? http.Client(),
       _tokenReader = tokenReader ?? AuthService.instance.readToken;

  static final instance = EmployerJobService._();

  factory EmployerJobService.forTesting({
    required http.Client client,
    required Future<String?> Function() tokenReader,
  }) {
    return EmployerJobService._(client: client, tokenReader: tokenReader);
  }

  final http.Client _client;
  final Future<String?> Function() _tokenReader;

  Future<Map<String, String>> _headers() async {
    final token = await _tokenReader();

    if (token == null || token.isEmpty) {
      throw const EmployerJobServiceException(
        401,
        'Session expired. Sign in again. / အကောင့်သို့ ပြန်ဝင်ပါ။',
      );
    }

    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  EmployerJobServiceException _responseException(int statusCode) {
    final message = switch (statusCode) {
      401 => 'Session expired. Sign in again. / အကောင့်သို့ ပြန်ဝင်ပါ။',
      403 => 'This account cannot manage jobs. / ဤအကောင့်ဖြင့် အလုပ်ကြော်ငြာကို စီမံ၍မရပါ။',
      404 => 'Job or approved company not found. / အလုပ် သို့မဟုတ် အတည်ပြုထားသော ကုမ္ပဏီကို ရှာမတွေ့ပါ။',
      409 =>
        'This job conflicts with an existing record. / အချက်အလက် ထပ်နေပါသည်။',
      422 => 'Check the job information and salary range. / အလုပ်အချက်အလက်နှင့် လစာကို ပြန်စစ်ပါ။',
      429 =>
        'Too many requests. Please retry later. / ခဏစောင့်ပြီး ပြန်ကြိုးစားပါ။',
      _ => 'Job request failed ($statusCode). / အလုပ်အချက်အလက် ရယူ၍မရပါ။',
    };

    return EmployerJobServiceException(statusCode, message);
  }

  EmployerJobServiceException _networkException() {
    return const EmployerJobServiceException(
      null,
      'Network error. Check your connection and retry. / အင်တာနက်ချိတ်ဆက်မှုကို စစ်ဆေးပါ။',
    );
  }

  @override
  Future<List<EmployerJob>> listMine() async {
    try {
      final response = await _client
          .get(
            Uri.parse('$apiBaseUrl/api/v1/jobs/mine'),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _responseException(response.statusCode);
      }

      final data = jsonDecode(response.body) as List<dynamic>;

      return data
          .map((item) => EmployerJob.fromJson(item as Map<String, dynamic>))
          .toList();
    } on EmployerJobServiceException {
      rethrow;
    } catch (_) {
      throw _networkException();
    }
  }

  @override
  Future<EmployerJob> create(EmployerJobCreateInput input) async {
    try {
      final response = await _client
          .post(
            Uri.parse('$apiBaseUrl/api/v1/jobs'),
            headers: await _headers(),
            body: jsonEncode(input.toJson()),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 201) {
        throw _responseException(response.statusCode);
      }

      return EmployerJob.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on EmployerJobServiceException {
      rethrow;
    } catch (_) {
      throw _networkException();
    }
  }

  @override
  Future<EmployerJob> update(String jobId, EmployerJobUpdateInput input) async {
    try {
      final response = await _client
          .patch(
            Uri.parse('$apiBaseUrl/api/v1/jobs/${Uri.encodeComponent(jobId)}'),
            headers: await _headers(),
            body: jsonEncode(input.toJson()),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _responseException(response.statusCode);
      }

      return EmployerJob.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on EmployerJobServiceException {
      rethrow;
    } catch (_) {
      throw _networkException();
    }
  }
}
