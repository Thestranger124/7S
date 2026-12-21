import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tusc/tusc.dart';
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
  MediaService._({
    http.Client? client,
    Future<String?> Function()? tokenReader,
    this._tusCache,
    Future<String?> Function()? accountIdReader,
    this._pendingUploadsReader,
    this._pendingUploadsWriter,
  }) : _client = client ?? http.Client(),
       _tokenReader = tokenReader ?? AuthService.instance.readToken,
       _accountIdReader = accountIdReader ?? _defaultAccountId;

  factory MediaService.forTesting({
    required http.Client client,
    required Future<String?> Function() tokenReader,
    TusCache? tusCache,
    Future<String?> Function()? accountIdReader,
    Future<String?> Function(String key)? pendingUploadsReader,
    Future<void> Function(String key, String value)? pendingUploadsWriter,
  }) {
    return MediaService._(
      client: client,
      tokenReader: tokenReader,
      tusCache: tusCache ?? TusMemoryCache(),
      accountIdReader: accountIdReader,
      pendingUploadsReader: pendingUploadsReader,
      pendingUploadsWriter: pendingUploadsWriter,
    );
  }

  final http.Client _client;
  final Future<String?> Function() _tokenReader;
  final TusCache? _tusCache;
  final Future<String?> Function() _accountIdReader;
  final Future<String?> Function(String key)? _pendingUploadsReader;
  final Future<void> Function(String key, String value)? _pendingUploadsWriter;
  TusCache? _persistentTusCache;

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _pendingUploadsKey = '7stars_pending_media_uploads_v1';

  static Future<String?> _defaultAccountId() async {
    final user = await AuthService.instance.restoreSession();
    return user?.id;
  }

  Future<TusCache> _cache() async {
    if (_tusCache != null) return _tusCache;
    return _persistentTusCache ??= TusPersistentCache(
      (await getApplicationSupportDirectory()).path,
    );
  }

  void dispose() => _client.close();

  Uri _uri(String path) => Uri.parse('$apiBaseUrl$path');

  static final MediaService instance = MediaService._();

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

  Future<Map<String, dynamic>> _postJson(
    String path,
    String token,
    Map<String, dynamic> body,
  ) async {
    final response = await _client
        .post(
          _uri(path),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw MediaException(_errorMessage(response.body));
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> _pendingUploads() async {
    final raw = _pendingUploadsReader != null
        ? await _pendingUploadsReader(_pendingUploadsKey)
        : await _secureStorage.read(key: _pendingUploadsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _savePendingUploads(List<Map<String, dynamic>> uploads) async {
    final value = jsonEncode(uploads);
    if (_pendingUploadsWriter != null) {
      await _pendingUploadsWriter(_pendingUploadsKey, value);
    } else {
      await _secureStorage.write(key: _pendingUploadsKey, value: value);
    }
  }

  Future<MediaAsset> upload({
    required PlatformFile file,
    required String purpose,
    String? companyId,
  }) async {
    final source = file.xFile;
    final size = await source.length();
    if (size == 0) {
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
        'Unsupported file type. Please select JPG, PNG, WebP, PDF or MP4.',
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
        ? 150 * 1024 * 1024
        : mimeType == 'application/pdf'
        ? 10 * 1024 * 1024
        : 50 * 1024 * 1024;
    if (size > maxBytes) {
      throw MediaException(
        mimeType == 'video/mp4'
            ? 'The video exceeds the 150 MB size limit.'
            : mimeType == 'application/pdf'
            ? 'The PDF exceeds the 10 MB size limit.'
            : 'The image exceeds the 50 MB size limit.',
      );
    }

    if (mimeType == 'video/mp4') {
      final prefix = <int>[];
      await for (final chunk in source.openRead(0, 12)) {
        prefix.addAll(chunk);
      }
      if (prefix.length < 12 ||
          prefix[4] != 0x66 ||
          prefix[5] != 0x74 ||
          prefix[6] != 0x79 ||
          prefix[7] != 0x70) {
        throw const MediaException('Invalid MP4 file signature.');
      }
    }

    final token = await _token();
    final accountId = await _accountIdReader();
    if (accountId == null || accountId.isEmpty) {
      throw const MediaException('Please log in again.');
    }

    try {
      final pending = await _pendingUploads();
      final matchIndex = pending.indexWhere(
        (item) =>
            item['owner_id'] == accountId &&
            item['filename'] == file.name &&
            item['size'] == size &&
            item['purpose'] == purpose &&
            item['company_id'] == companyId &&
            item['mime_type'] == mimeType,
      );

      Map<String, dynamic> session;
      String uploadId;
      if (matchIndex >= 0) {
        final saved = pending[matchIndex];
        uploadId = saved['upload_id'] as String;
        try {
          session = await _postJson(
            '/api/v1/media/upload/$uploadId/resume',
            token,
            {},
          );
        } on MediaException {
          pending.removeAt(matchIndex);
          await _savePendingUploads(pending);
          rethrow;
        }
      } else {
        session = await _postJson('/api/v1/media/upload/init', token, {
          'original_filename': file.name,
          'size_bytes': size,
          'mime_type': mimeType,
          'purpose': purpose,
          'company_id': ?companyId,
        });
        uploadId = session['upload_id'] as String;
        pending.add({
          'owner_id': accountId,
          'filename': file.name,
          'size': size,
          'purpose': purpose,
          'company_id': companyId,
          'mime_type': mimeType,
          'upload_id': uploadId,
        });
        await _savePendingUploads(pending);
      }

      final tus = _SevenStarsTusClient(
        file: source,
        url: _uri(session['tus_endpoint'] as String).toString(),
        chunkSize: session['chunk_size'] as int,
        cache: await _cache(),
        headers: {'Authorization': 'Bearer $token'},
        metadata: {},
        uploadId: uploadId,
        httpClient: _client,
      );
      await tus.startUpload();

      final finalized = await _postJson(
        '/api/v1/media/upload/finalize',
        token,
        {'upload_id': uploadId},
      );

      pending.removeWhere((item) => item['upload_id'] == uploadId);
      await _savePendingUploads(pending);
      return MediaAsset.fromJson(finalized);
    } on MediaException {
      rethrow;
    } on ProtocolException catch (error) {
      final response = error.response;
      final status = response?.statusCode ?? 0;
      final body = response?.body ?? '';
      String detail = '${error.message} (HTTP $status)';
      final trimmedBody = body.trim();
      if (trimmedBody.isNotEmpty) {
        try {
          final data = jsonDecode(trimmedBody);
          if (data is Map) {
            final fields = [
              for (final key in [
                'statusCode',
                'error',
                'message',
                'code',
                'details',
              ])
                if (data[key] != null) '$key: ${data[key]}',
            ];
            detail = [
              error.message,
              'HTTP $status',
              ...fields,
              if (fields.isEmpty)
                trimmedBody.substring(
                  0,
                  trimmedBody.length > 500 ? 500 : trimmedBody.length,
                ),
            ].join(', ');
          } else {
            detail =
                '$detail: ${trimmedBody.substring(0, trimmedBody.length > 500 ? 500 : trimmedBody.length)}';
          }
        } catch (_) {
          detail =
              '$detail: ${trimmedBody.substring(0, trimmedBody.length > 500 ? 500 : trimmedBody.length)}';
        }
      }
      throw MediaException('TUS upload rejected ($detail).');
    } catch (_) {
      throw const MediaException(
        'Upload failed or was interrupted. Select the same file again to resume.',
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

  Future<AuthUser> selectProfilePhoto(String mediaId) async {
    final token = await _token();

    try {
      final response = await _client
          .patch(
            _uri('/api/v1/media/profile-photo/$mediaId'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw MediaException(_errorMessage(response.body));
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return AuthUser.fromJson(data);
    } on MediaException {
      rethrow;
    } catch (_) {
      throw const MediaException(
        'Could not select this profile photo. Please try again.',
      );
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

/// Keeps the TUS cache fingerprint stable for a 7*Stars upload session.
class _SevenStarsTusClient extends TusClient {
  _SevenStarsTusClient({
    required super.file,
    required super.url,
    required super.chunkSize,
    required super.cache,
    required super.headers,
    required super.metadata,
    required super.httpClient,
    required this.uploadId,
  });

  final String uploadId;

  @override
  String generateFingerprint() => '7stars_$uploadId';
}
