import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_service.dart';
import 'company_service.dart';

abstract interface class OwnerCompanyReviewRepository {
  Future<List<Company>> listPending();
  Future<void> review(
    String companyId,
    String status, {
    String? rejectionReason,
  });
}

class OwnerCompanyReviewException implements Exception {
  const OwnerCompanyReviewException(this.statusCode, this.message);

  final int? statusCode;
  final String message;

  @override
  String toString() => message;
}

class OwnerCompanyReviewService implements OwnerCompanyReviewRepository {
  OwnerCompanyReviewService._({
    http.Client? client,
    Future<String?> Function()? tokenReader,
  }) : _client = client ?? http.Client(),
       _tokenReader = tokenReader ?? AuthService.instance.readToken;

  static final instance = OwnerCompanyReviewService._();

  factory OwnerCompanyReviewService.forTesting({
    required http.Client client,
    required Future<String?> Function() tokenReader,
  }) {
    return OwnerCompanyReviewService._(
      client: client,
      tokenReader: tokenReader,
    );
  }

  final http.Client _client;
  final Future<String?> Function() _tokenReader;

  Future<Map<String, String>> _headers() async {
    final token = await _tokenReader();
    if (token == null || token.trim().isEmpty) {
      throw const OwnerCompanyReviewException(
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

  OwnerCompanyReviewException _responseError(int status) {
    switch (status) {
      case 401:
        return const OwnerCompanyReviewException(
          401, 'Session သက်တမ်းကုန်ဆုံးပါပြီ။ ပြန်ဝင်ပါ။',
        );
      case 403:
        return const OwnerCompanyReviewException(
          403, 'Owner ခွင့်ပြုချက် မရှိပါ။',
        );
      case 404:
        return const OwnerCompanyReviewException(
          404, 'ကုမ္ပဏီကို ရှာမတွေ့ပါ။',
        );
      case 409:
        return const OwnerCompanyReviewException(
          409, 'ဤကုမ္ပဏီကို ပြန်လည်စစ်ဆေး၍မရတော့ပါ။',
        );
      case 422:
        return const OwnerCompanyReviewException(
          422, 'ထည့်သွင်းထားသော အချက်အလက်များကို စစ်ဆေးပါ။',
        );
      default:
        return OwnerCompanyReviewException(
          status, 'Server တုံ့ပြန်မှု မအောင်မြင်ပါ ($status)။',
        );
    }
  }

  @override
  Future<List<Company>> listPending() async {
    try {
      final response = await _client.get(
        Uri.parse(
          '$apiBaseUrl/api/v1/owner/companies?status=pending&skip=0&limit=100',
        ),
        headers: await _headers(),
      ).timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _responseError(response.statusCode);
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List) {
        throw const FormatException('Invalid company list');
      }

      return decoded.map((item) {
        if (item is! Map<String, dynamic>) {
          throw const FormatException('Invalid company item');
        }
        return Company.fromJson(item);
      }).toList();
    } on OwnerCompanyReviewException {
      rethrow;
    } on FormatException {
      throw const OwnerCompanyReviewException(
        null, 'Server မှရရှိသော ကုမ္ပဏီအချက်အလက် မမှန်ကန်ပါ။',
      );
    } catch (_) {
      throw const OwnerCompanyReviewException(
        null, 'ကုမ္ပဏီစာရင်းရယူရာတွင် အမှားဖြစ်ပွားခဲ့ပါသည်။',
      );
    }
  }

  @override
  Future<void> review(
    String companyId,
    String status, {
    String? rejectionReason,
  }) async {
    final id = companyId.trim();
    final reason = rejectionReason?.trim();

    if (id.isEmpty || (status != 'approved' && status != 'rejected')) {
      throw const OwnerCompanyReviewException(
        null, 'Review အချက်အလက် မမှန်ကန်ပါ။',
      );
    }
    if (status == 'rejected' &&
        (reason == null || reason.length < 3 || reason.length > 2000)) {
      throw const OwnerCompanyReviewException(
        null, 'Reject အကြောင်းပြချက် အနည်းဆုံး ၃ လုံး ရေးပေးပါ။',
      );
    }

    try {
      final body = <String, dynamic>{'status': status};
      if (status == 'rejected') {
        body['rejection_reason'] = reason;
      }

      final response = await _client.patch(
        Uri.parse(
          '$apiBaseUrl/api/v1/owner/companies/${Uri.encodeComponent(id)}/review',
        ),
        headers: await _headers(),
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        throw _responseError(response.statusCode);
      }
    } on OwnerCompanyReviewException {
      rethrow;
    } catch (_) {
      throw const OwnerCompanyReviewException(
        null, 'Company Review လုပ်ဆောင်ရာတွင် အမှားဖြစ်ပွားခဲ့ပါသည်။',
      );
    }
  }
}
