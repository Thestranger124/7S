import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:cross_file/cross_file.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:seven_stars/services/media_service.dart';

Map<String, dynamic> mediaJson({
  String id = 'media-1',
  String purpose = 'worker_portfolio',
  String status = 'pending',
}) {
  return {
    'id': id,
    'original_filename': 'portfolio.png',
    'mime_type': 'image/png',
    'size_bytes': 2048,
    'purpose': purpose,
    'status': status,
    'created_at': '2026-12-16T10:00:00Z',
  };
}

final class _MemoryPlatformFile extends PlatformFile {
  _MemoryPlatformFile({required this.name, required Uint8List bytes})
    : _bytes = bytes,
      _xFile = XFile.fromData(bytes, name: name);

  @override
  final String name;

  final Uint8List _bytes;
  final XFile _xFile;

  @override
  Uri get uri => Uri.dataFromBytes(_bytes);

  @override
  XFile get xFile => _xFile;

  @override
  int lengthSync() => _bytes.length;

  @override
  Future<int?> length() async => _bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;

  @override
  Stream<Uint8List> readAsByteStream() async* {
    yield _bytes;
  }
}

class _RequestAdapterClient extends http.BaseClient {
  _RequestAdapterClient(this.handler);

  final Future<http.Response> Function(http.Request request) handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bytes = await request.finalize().fold<BytesBuilder>(
      BytesBuilder(),
      (builder, chunk) => builder..add(chunk),
    );
    final adapted = http.Request(request.method, request.url)
      ..headers.addAll(request.headers)
      ..bodyBytes = bytes.takeBytes();

    final response = await handler(adapted);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
      reasonPhrase: response.reasonPhrase,
      request: request,
    );
  }
}

void main() {
  group('MediaService', () {
    late MediaService service;

    MediaService createService(
      Future<http.Response> Function(http.Request request) handler, {
      String? token = 'test-token',
    }) {
      String? pendingUploads;
      service = MediaService.forTesting(
        client: _RequestAdapterClient(handler),
        tokenReader: () async => token,
        accountIdReader: () async => 'test-account-id',
        pendingUploadsReader: (key) async => pendingUploads,
        pendingUploadsWriter: (key, value) async {
          pendingUploads = value;
        },
      );
      return service;
    }

    tearDown(() {
      service.dispose();
    });

    test('listMine requests the signed-in user media', () async {
      createService((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/media/mine');
        expect(request.headers['authorization'], 'Bearer test-token');

        return http.Response(
          jsonEncode([mediaJson()]),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final items = await service.listMine();

      expect(items, hasLength(1));
      expect(items.single.id, 'media-1');
      expect(items.single.filename, 'portfolio.png');
      expect(items.single.purpose, 'worker_portfolio');
      expect(items.single.status, 'pending');
      expect(items.single.sizeBytes, 2048);
    });

    test('listOwnerPending requests pending moderation queue', () async {
      createService((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/owner/media');
        expect(request.url.queryParameters['status'], 'pending');

        return http.Response(jsonEncode([mediaJson()]), 200);
      });

      final items = await service.listOwnerPending();

      expect(items, hasLength(1));
      expect(items.single.status, 'pending');
    });

    test('reviewOwner sends approval status', () async {
      createService((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/api/v1/owner/media/media-1/review');
        expect(request.headers['authorization'], 'Bearer test-token');

        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['status'], 'approved');
        expect(body.containsKey('rejection_reason'), isFalse);

        return http.Response(jsonEncode(mediaJson(status: 'approved')), 200);
      });

      final result = await service.reviewOwner(
        mediaId: 'media-1',
        status: 'approved',
      );

      expect(result.status, 'approved');
    });

    test('reviewOwner trims rejection reason', () async {
      createService((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['status'], 'rejected');
        expect(body['rejection_reason'], 'Blurry image');

        return http.Response(jsonEncode(mediaJson(status: 'rejected')), 200);
      });

      final result = await service.reviewOwner(
        mediaId: 'media-1',
        status: 'rejected',
        rejectionReason: '  Blurry image  ',
      );

      expect(result.status, 'rejected');
    });

    test('reviewOwner rejects invalid status before making request', () async {
      createService((request) async {
        fail('No request should be sent');
      });

      await expectLater(
        service.reviewOwner(mediaId: 'media-1', status: 'pending'),
        throwsA(isA<MediaException>()),
      );
    });

    test('reviewOwner requires a reason when rejecting', () async {
      createService((request) async {
        fail('No request should be sent');
      });

      await expectLater(
        service.reviewOwner(
          mediaId: 'media-1',
          status: 'rejected',
          rejectionReason: '  ',
        ),
        throwsA(isA<MediaException>()),
      );
    });

    test('delete sends DELETE and accepts 204', () async {
      createService((request) async {
        expect(request.method, 'DELETE');
        expect(request.url.path, '/api/v1/media/media-1');
        expect(request.headers['authorization'], 'Bearer test-token');

        return http.Response('', 204);
      });

      await expectLater(service.delete('media-1'), completes);
    });

    test('missing token prevents network request', () async {
      createService((request) async {
        fail('No request should be sent without a token');
      }, token: null);

      await expectLater(service.listMine(), throwsA(isA<MediaException>()));
    });

    test('listMine exposes server detail on non-200 response', () async {
      createService((request) async {
        return http.Response(
          jsonEncode({'detail': 'Media access denied'}),
          403,
        );
      });

      await expectLater(
        service.listMine(),
        throwsA(
          isA<MediaException>().having(
            (error) => error.message,
            'message',
            'Media access denied',
          ),
        ),
      );
    });

    test('delete reports server error on non-204 response', () async {
      createService((request) async {
        return http.Response(jsonEncode({'detail': 'Media not found'}), 404);
      });

      await expectLater(
        service.delete('missing-media'),
        throwsA(
          isA<MediaException>().having(
            (error) => error.message,
            'message',
            'Media not found',
          ),
        ),
      );
    });

    test('upload accepts a valid MP4 using resumable TUS', () async {
      final mp4 = Uint8List.fromList([
        0x00,
        0x00,
        0x00,
        0x18,
        0x66,
        0x74,
        0x79,
        0x70,
        0x69,
        0x73,
        0x6f,
        0x6d,
      ]);
      var uploadedBytes = 0;
      const tusPath = '/api/v1/media/upload/upload-1/tus';

      createService((request) async {
        if (request.url.path == '/api/v1/media/upload/init') {
          expect(request.method, 'POST');
          expect(request.headers['authorization'], 'Bearer test-token');
          return http.Response(
            jsonEncode({
              'upload_id': 'upload-1',
              'tus_endpoint': tusPath,
              'chunk_size': 6291456,
            }),
            201,
          );
        }

        if (request.url.path == tusPath && request.method == 'POST') {
          expect(request.headers['authorization'], 'Bearer test-token');
          expect(request.headers['tus-resumable'], '1.0.0');
          expect(request.headers['upload-length'], '${mp4.length}');
          return http.Response(
            '',
            201,
            headers: {
              'location': request.url.toString(),
              'tus-resumable': '1.0.0',
            },
          );
        }

        if (request.url.path == tusPath && request.method == 'HEAD') {
          expect(request.headers['authorization'], 'Bearer test-token');
          return http.Response(
            '',
            200,
            headers: {
              'tus-resumable': '1.0.0',
              'upload-offset': '$uploadedBytes',
              'upload-length': '${mp4.length}',
            },
          );
        }

        if (request.url.path == tusPath && request.method == 'PATCH') {
          expect(request.headers['authorization'], 'Bearer test-token');
          uploadedBytes += request.bodyBytes.length;
          return http.Response(
            '',
            204,
            headers: {
              'tus-resumable': '1.0.0',
              'upload-offset': '$uploadedBytes',
            },
          );
        }

        if (request.url.path == '/api/v1/media/upload/finalize') {
          expect(request.headers['authorization'], 'Bearer test-token');
          return http.Response(
            jsonEncode({
              'id': 'video-1',
              'original_filename': 'intro.mp4',
              'mime_type': 'video/mp4',
              'size_bytes': mp4.length,
              'purpose': 'worker_video',
              'status': 'pending',
              'created_at': '2026-12-16T10:00:00Z',
            }),
            200,
          );
        }

        fail('Unexpected request: ${request.method} ${request.url}');
      });

      final asset = await service.upload(
        file: _MemoryPlatformFile(name: 'intro.mp4', bytes: mp4),
        purpose: 'worker_video',
      );

      expect(uploadedBytes, mp4.length);
      expect(asset.id, 'video-1');
      expect(asset.mimeType, 'video/mp4');
      expect(asset.purpose, 'worker_video');
      expect(asset.status, 'pending');
    });

    test(
      'upload rejects invalid MP4 signature before network request',
      () async {
        createService((request) async {
          fail('No request should be sent for an invalid MP4.');
        });

        final invalid = Uint8List.fromList(List.filled(16, 0x41));

        await expectLater(
          service.upload(
            file: _MemoryPlatformFile(name: 'invalid.mp4', bytes: invalid),
            purpose: 'worker_video',
          ),
          throwsA(
            isA<MediaException>().having(
              (error) => error.message,
              'message',
              'Invalid MP4 file signature.',
            ),
          ),
        );
      },
    );
  });
}
