import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_service.dart';

class Company {
  const Company({
    required this.id,
    required this.name,
    required this.businessType,
    required this.address,
    this.phone,
    this.contactEmail,
    required this.description,
    required this.logoUrl,
    required this.createdAt,
    this.status,
    this.rejectionReason,
  });

  final String id;
  final String name;
  final String businessType;
  final String address;
  final String? phone;
  final String? contactEmail;
  final String? description;
  final String? logoUrl;
  final DateTime createdAt;
  final String? status;
  final String? rejectionReason;

  factory Company.fromJson(Map<String, dynamic> json) => Company(
    id: json['id'] as String,
    name: json['name'] as String,
    businessType: json['business_type'] as String,
    address: json['address'] as String,
    phone: json['phone'] as String?,
    contactEmail: json['contact_email'] as String?,
    description: json['description'] as String?,
    logoUrl: json['logo_url'] as String?,
    createdAt: DateTime.parse(json['created_at'] as String),
    status: json['status'] as String?,
    rejectionReason: json['rejection_reason'] as String?,
  );
}

abstract interface class CompanyRepository {
  Future<List<Company>> list();
}

abstract interface class EmployerCompanyRepository {
  Future<List<Company>> listMine();
  Future<Company> createMine(CompanyCreateInput input);
  Future<Company> updateMine(String companyId, CompanyUpdateInput input);
}

class CompanyCreateInput {
  const CompanyCreateInput({
    required this.name,
    required this.businessType,
    required this.address,
    required this.phone,
    required this.contactEmail,
    required this.description,
    required this.logoUrl,
  });

  final String name;
  final String businessType;
  final String address;
  final String phone;
  final String contactEmail;
  final String description;
  final String logoUrl;

  Map<String, dynamic> toJson() => {
    'name': name,
    'business_type': businessType,
    'address': address,
    'phone': phone,
    'contact_email': contactEmail,
    'description': description.isEmpty ? null : description,
    'logo_url': logoUrl.isEmpty ? null : logoUrl,
  };
}

class CompanyUpdateInput {
  const CompanyUpdateInput({
    required this.name,
    required this.businessType,
    required this.address,
    required this.phone,
    required this.contactEmail,
    required this.description,
    required this.logoUrl,
  });

  final String name;
  final String businessType;
  final String address;
  final String phone;
  final String contactEmail;
  final String description;
  final String logoUrl;

  Map<String, dynamic> toJson() => {
    'name': name,
    'business_type': businessType,
    'address': address,
    'phone': phone,
    'contact_email': contactEmail,
    'description': description.isEmpty ? null : description,
    'logo_url': logoUrl.isEmpty ? null : logoUrl,
  };
}

class CompanyServiceException implements Exception {
  const CompanyServiceException(this.statusCode, this.message);

  final int? statusCode;
  final String message;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

class CompanyService implements CompanyRepository, EmployerCompanyRepository {
  CompanyService._();
  static final instance = CompanyService._();
  final _client = http.Client();

  @override
  Future<List<Company>> list() async {
    final response = await _client
        .get(Uri.parse('$apiBaseUrl/api/v1/companies'))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception(
        'Companies could not be loaded (${response.statusCode}).',
      );
    }
    return (jsonDecode(response.body) as List)
        .map((item) => Company.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, String>> _authenticatedHeaders() async {
    final token = await AuthService.instance.readToken();
    if (token == null || token.isEmpty) {
      throw const CompanyServiceException(
        401,
        'Session expired. Sign in again. / သင့်အကောင့်သို့ ပြန်ဝင်ပါ။',
      );
    }
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  CompanyServiceException _responseException(int statusCode) {
    final message = switch (statusCode) {
      401 => 'Session expired. Sign in again. / သင့်အကောင့်သို့ ပြန်ဝင်ပါ။',
      403 => 'This account cannot manage companies. / ဤအကောင့်ဖြင့် ကုမ္ပဏီကို စီမံ၍မရပါ။',
      404 => 'Company not found. / ကုမ္ပဏီကို ရှာမတွေ့ပါ။',
      422 => 'Check the company information and try again. / ကုမ္ပဏီအချက်အလက်ကို စစ်ဆေးပြီး ပြန်ကြိုးစားပါ။',
      _ => 'Company request failed ($statusCode). / ကုမ္ပဏီအချက်အလက် ရယူ၍မရပါ။',
    };
    return CompanyServiceException(statusCode, message);
  }

  CompanyServiceException _networkException() => const CompanyServiceException(
    null,
    'Network error. Check your connection and retry. / အင်တာနက်ချိတ်ဆက်မှုကို စစ်ဆေးပြီး ပြန်ကြိုးစားပါ။',
  );

  @override
  Future<List<Company>> listMine() async {
    try {
      final response = await _client
          .get(
            Uri.parse('$apiBaseUrl/api/v1/companies/me'),
            headers: await _authenticatedHeaders(),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw _responseException(response.statusCode);
      }
      return (jsonDecode(response.body) as List)
          .map((item) => Company.fromJson(item as Map<String, dynamic>))
          .toList();
    } on CompanyServiceException {
      rethrow;
    } catch (_) {
      throw _networkException();
    }
  }

  @override
  Future<Company> createMine(CompanyCreateInput input) async {
    try {
      final response = await _client
          .post(
            Uri.parse('$apiBaseUrl/api/v1/companies'),
            headers: await _authenticatedHeaders(),
            body: jsonEncode(input.toJson()),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 201) {
        throw _responseException(response.statusCode);
      }
      return Company.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on CompanyServiceException {
      rethrow;
    } catch (_) {
      throw _networkException();
    }
  }

  @override
  Future<Company> updateMine(String companyId, CompanyUpdateInput input) async {
    try {
      final response = await _client
          .patch(
            Uri.parse(
              '$apiBaseUrl/api/v1/companies/${Uri.encodeComponent(companyId)}',
            ),
            headers: await _authenticatedHeaders(),
            body: jsonEncode(input.toJson()),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw _responseException(response.statusCode);
      }
      return Company.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on CompanyServiceException {
      rethrow;
    } catch (_) {
      throw _networkException();
    }
  }
}
