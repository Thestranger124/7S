import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_service.dart';

class Job {
  const Job({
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
  final DateTime createdAt;
  final double? latitude;
  final double? longitude;

  factory Job.fromJson(Map<String, dynamic> json) => Job(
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
    createdAt: DateTime.parse(json['created_at'] as String),
    latitude: (json['latitude'] as num?)?.toDouble(),
    longitude: (json['longitude'] as num?)?.toDouble(),
  );
}

abstract interface class JobRepository {
  Future<List<Job>> list();
  Future<Job> get(String id);
}

abstract interface class NearbyJobRepository {
  Future<List<Job>> listNearby({
    required double latitude,
    required double longitude,
    double radiusKm = 25,
  });
}

class JobService implements JobRepository, NearbyJobRepository {
  JobService._({http.Client? client}) : _client = client ?? http.Client();

  factory JobService.forTesting({required http.Client client}) =>
      JobService._(client: client);

  static final instance = JobService._();
  final http.Client _client;

  @override
  Future<List<Job>> list() async {
    final response = await _client
        .get(Uri.parse('$apiBaseUrl/api/v1/jobs'))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('Jobs could not be loaded (${response.statusCode}).');
    }
    return (jsonDecode(response.body) as List)
        .map((item) => Job.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<Job>> listNearby({
    required double latitude,
    required double longitude,
    double radiusKm = 25,
  }) async {
    final uri = Uri.parse('$apiBaseUrl/api/v1/jobs').replace(
      queryParameters: {
        'latitude': latitude.toString(),
        'longitude': longitude.toString(),
        'radius_km': radiusKm.toString(),
      },
    );
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 20));

    if (response.statusCode != 200) {
      throw Exception(
        'Nearby jobs could not be loaded (${response.statusCode}).',
      );
    }

    return (jsonDecode(response.body) as List)
        .map((item) => Job.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<Job> get(String id) async {
    final response = await _client
        .get(Uri.parse('$apiBaseUrl/api/v1/jobs/$id'))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('Job could not be loaded (${response.statusCode}).');
    }
    return Job.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }
}
