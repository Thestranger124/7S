import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:url_launcher/url_launcher.dart';

import 'auth_service.dart';

class MediaException implements Exception {
  const MediaException(this.message);

  final String message;

  @override
  String toString() => message;
}

class MediaAsset {
  const MediaAsset({
    required this.id,
    required this.filename,
    required this.mimeType,
    required this.sizeBytes,
    required this.purpose,
    required this.status,
    required this.createdAt,
    this.companyId,
  });

  final String id;
  final String filename;
  final String mimeType;
  final int sizeBytes;
  final String purpose;
  final String status;
  final DateTime createdAt;
  final String? companyId;

  factory MediaAsset.fromJson(Map<String, dynamic> json) {
    return MediaAsset(
      id: json['id'] as String,
      filename: json['original_filename'] as String,
      mimeType: json['mime_type'] as String,
      sizeBytes: json['size_bytes'] as int,
      purpose: json['purpose'] as String,
      status: json['status'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      companyId: json['company_id'] as String?,
    );
  }
}

class MediaService {
  MediaService._({http.Client? client, Future<String?> Function()? tokenReader})
    : _client = client ?? http.Client(),
      _tokenReader = tokenReader ?? AuthService.instance.readToken;

  factory MediaService.forTesting({
    required http.Client client,
    required Future<String?> Function() tokenReader,
  }) {
    return MediaService._(client: client, tokenReader: tokenReader);
  }

  static final MediaService instance = MediaService._();

  final http.Client _client;
  final Future<String?> Function() _tokenReader;

  void dispose() => _client.close();

  Uri _uri(String path) => Uri.parse('$apiBaseUrl$path');

  Future<String> _token() async {
    final token = await _tokenReader();
    if (token == null || token.isEmpty) {
      throw const MediaException('Please log in again.');
    }
    return token;
  }

  String _errorMessage(String body) {
    try {
      final data = jsonDecode(body);
      final detail = data['detail'];
      if (detail is String) return detail;
    } catch (_) {}
    return 'Media server returned an error.';
  }

  Future<MediaAsset> upload({
    required PlatformFile file,
    required String purpose,
    String? companyId,
  }) async {
    final bytes = await file.xFile.readAsBytes();

    if (bytes.isEmpty) {
      throw const MediaException('The selected file is empty.');
    }

    final extension = file.name.toLowerCase().split('.').last;
    final mimeType = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'pdf' => 'application/pdf',
      'mp4' => 'video/mp4',
      _ => null,
    };

    if (mimeType == null) {
      throw const MediaException(
        'Unsupported file type. Please select JPG, PNG, WebP or PDF.',
      );
    }

    if (purpose == 'resume' && mimeType != 'application/pdf') {
      throw const MediaException('Resume must be a PDF file.');
    }

    if (purpose == 'worker_video' && mimeType != 'video/mp4') {
      throw const MediaException('Worker videos must be MP4 files.');
    }

    if (mimeType == 'video/mp4' && purpose != 'worker_video') {
      throw const MediaException('MP4 is only supported for worker videos.');
    }

    if (purpose != 'resume' &&
        purpose != 'worker_video' &&
        mimeType == 'application/pdf') {
      throw const MediaException('Please select an image file.');
    }

    final maxBytes = mimeType == 'video/mp4'
        ? 25 * 1024 * 1024
        : 10 * 1024 * 1024;
    if (bytes.length > maxBytes) {
      throw MediaException(
        mimeType == 'video/mp4'
            ? 'The video exceeds the 25 MB size limit.'
            : 'The file exceeds the 10 MB size limit.',
      );
    }

    if (mimeType == 'video/mp4' &&
        (bytes.length < 12 ||
            bytes[4] != 0x66 ||
            bytes[5] != 0x74 ||
            bytes[6] != 0x79 ||
            bytes[7] != 0x70)) {
      throw const MediaException('Invalid MP4 file signature.');
    }

    final token = await _token();
    final request = http.MultipartRequest('POST', _uri('/api/v1/media/upload'));

    request.headers['Authorization'] = 'Bearer $token';
    request.fields['purpose'] = purpose;
    if (companyId != null) request.fields['company_id'] = companyId;
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: file.name,
        contentType: MediaType.parse(mimeType),
      ),
    );

    try {
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 90));
      final response = await http.Response.fromStream(streamed);

      if (response.statusCode != 201) {
        throw MediaException(_errorMessage(response.body));
      }

      return MediaAsset.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on MediaException {
      rethrow;
    } catch (_) {
      throw const MediaException(
        'Upload failed. Check your internet connection and server.',
      );
    }
  }

  Future<List<MediaAsset>> listMine() async {
    final token = await _token();

    try {
      final response = await _client
          .get(
            _uri('/api/v1/media/mine'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw MediaException(_errorMessage(response.body));
      }

      final items = jsonDecode(response.body) as List<dynamic>;
      return items
          .map((item) => MediaAsset.fromJson(item as Map<String, dynamic>))
          .toList();
    } on MediaException {
      rethrow;
    } catch (_) {
      throw const MediaException('Could not retrieve media list.');
    }
  }

  Future<List<MediaAsset>> listOwnerPending() async {
    final token = await _token();

    try {
      final response = await _client
          .get(
            _uri('/api/v1/owner/media?status=pending'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw MediaException(_errorMessage(response.body));
      }

      final items = jsonDecode(response.body) as List<dynamic>;
      return items
          .map((item) => MediaAsset.fromJson(item as Map<String, dynamic>))
          .toList();
    } on MediaException {
      rethrow;
    } catch (_) {
      throw const MediaException('Could not retrieve pending media.');
    }
  }

  Future<void> previewOwner(String mediaId) async {
    final token = await _token();

    try {
      final response = await _client
          .get(
            _uri('/api/v1/owner/media/$mediaId/preview'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw MediaException(_errorMessage(response.body));
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final signedUrl = data['signed_url'];

      if (signedUrl is! String || signedUrl.isEmpty) {
        throw const MediaException('Invalid preview URL returned by server.');
      }

      final uri = Uri.tryParse(signedUrl);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw const MediaException('The preview URL is not secure.');
      }

      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) {
        throw const MediaException('Could not open this file on your device.');
      }
    } on MediaException {
      rethrow;
    } catch (_) {
      throw const MediaException('Owner preview failed.');
    }
  }

  Future<MediaAsset> reviewOwner({
    required String mediaId,
    required String status,
    String? rejectionReason,
  }) async {
    if (status != 'approved' && status != 'rejected') {
      throw const MediaException('Invalid media review status.');
    }
    if (status == 'rejected' &&
        (rejectionReason == null || rejectionReason.trim().isEmpty)) {
      throw const MediaException('A rejection reason is required.');
    }

    final token = await _token();

    try {
      final response = await _client
          .patch(
            _uri('/api/v1/owner/media/$mediaId/review'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'status': status,
              if (status == 'rejected')
                'rejection_reason': rejectionReason!.trim(),
            }),
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw MediaException(_errorMessage(response.body));
      }

      return MediaAsset.fromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
    } on MediaException {
      rethrow;
    } catch (_) {
      throw const MediaException('Could not review this media.');
    }
  }

  Future<Uri> previewUrl(String mediaId) async {
    final token = await _token();

    try {
      final response = await _client
          .get(
            _uri('/api/v1/media/$mediaId/preview'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw MediaException(_errorMessage(response.body));
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final uri = _validatedSignedUrl(data['signed_url']);
      return uri;
    } on MediaException {
      rethrow;
    } catch (_) {
      throw const MediaException(
        'Preview failed. Check your internet connection and try again.',
      );
    }
  }

  Uri _validatedSignedUrl(dynamic signedUrl) {
    if (signedUrl is! String || signedUrl.isEmpty) {
      throw const MediaException('Invalid preview URL returned by server.');
    }
    final uri = Uri.tryParse(signedUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const MediaException('The preview URL is not secure.');
    }
    return uri;
  }

  Future<void> preview(String mediaId) async {
    try {
      final uri = await previewUrl(mediaId);

      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);

      if (!opened) {
        throw const MediaException('Could not open this file on your device.');
      }
    } on MediaException {
      rethrow;
    } catch (_) {
      throw const MediaException(
        'Preview failed. Check your internet connection and try again.',
      );
    }
  }

  Future<void> delete(String mediaId) async {
    final token = await _token();

    try {
      final response = await _client
          .delete(
            _uri('/api/v1/media/$mediaId'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 204) {
        throw MediaException(_errorMessage(response.body));
      }
    } on MediaException {
      rethrow;
    } catch (_) {
      throw const MediaException('Could not delete the file.');
    }
  }
}
