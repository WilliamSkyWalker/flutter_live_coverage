import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aws_common/aws_common.dart';
import 'package:aws_signature_v4/aws_signature_v4.dart';
import 'package:path/path.dart' as p;

import 's3_config.dart';

/// S3 Uploader
class S3Uploader {
  final S3Config config;
  late final AWSSigV4Signer _signer;

  S3Uploader(this.config) {
    final credentials = AWSCredentials(
      config.accessKeyId,
      config.secretAccessKey,
      config.sessionToken,
    );
    _signer = AWSSigV4Signer(
      credentialsProvider: AWSCredentialsProvider(credentials),
    );
  }

  /// Upload file to S3
  Future<S3UploadResult> uploadFile(
    File file, {
    String? customKey,
    String? contentType,
    Map<String, String>? metadata,
  }) async {
    final content = await file.readAsBytes();
    final key = customKey ?? _generateKey(p.basename(file.path));

    return uploadBytes(
      content,
      key: key,
      contentType: contentType ?? _guessContentType(file.path),
      metadata: metadata,
    );
  }

  /// Upload string content to S3
  Future<S3UploadResult> uploadString(
    String content, {
    required String key,
    String contentType = 'text/plain; charset=utf-8',
    Map<String, String>? metadata,
  }) async {
    return uploadBytes(
      utf8.encode(content),
      key: key,
      contentType: contentType,
      metadata: metadata,
    );
  }

  /// Upload byte data to S3
  Future<S3UploadResult> uploadBytes(
    List<int> content, {
    required String key,
    String contentType = 'application/octet-stream',
    Map<String, String>? metadata,
  }) async {
    final fullKey = config.prefix != null ? '${config.prefix}/$key' : key;

    try {
      final scope = AWSCredentialScope(
        region: config.region,
        service: AWSService.s3,
      );

      final host = config.endpoint != null
          ? Uri.parse(config.endpoint!).host
          : '${config.bucket}.s3.${config.region}.amazonaws.com';

      final uri = _buildUri(fullKey);

      final headers = <String, String>{
        AWSHeaders.host: host,
        AWSHeaders.contentType: contentType,
        AWSHeaders.contentLength: content.length.toString(),
      };

      // Add custom metadata
      if (metadata != null) {
        metadata.forEach((k, v) {
          headers['x-amz-meta-$k'] = v;
        });
      }

      final request = AWSHttpRequest(
        method: AWSHttpMethod.put,
        uri: uri,
        headers: headers,
        body: content,
      );

      final signedRequest = await _signer.sign(
        request,
        credentialScope: scope,
      );

      final client = HttpClient();
      try {
        final httpRequest = await client.openUrl('PUT', signedRequest.uri);

        signedRequest.headers.forEach((key, value) {
          httpRequest.headers.set(key, value);
        });

        httpRequest.add(Uint8List.fromList(content));

        final response = await httpRequest.close();
        final statusCode = response.statusCode;

        if (statusCode == 200 || statusCode == 201) {
          return S3UploadResult(
            success: true,
            key: fullKey,
            url: config.getObjectUrl(key),
            etag: response.headers.value('etag'),
          );
        } else {
          final responseBody = await response.transform(utf8.decoder).join();
          return S3UploadResult(
            success: false,
            key: fullKey,
            error: 'Upload failed with status $statusCode: $responseBody',
            statusCode: statusCode,
          );
        }
      } finally {
        client.close();
      }
    } catch (e, stackTrace) {
      return S3UploadResult(
        success: false,
        key: fullKey,
        error: 'Upload error: $e',
        stackTrace: stackTrace,
      );
    }
  }

  /// Upload coverage data to S3
  Future<S3UploadResult> uploadCoverageData(
    String lcovContent, {
    String? key,
    String? testName,
    Map<String, String>? additionalMetadata,
  }) async {
    final finalKey =
        key ?? 'coverage/${DateTime.now().millisecondsSinceEpoch}.lcov';

    final metadata = <String, String>{
      'coverage-type': 'lcov',
      'timestamp': DateTime.now().toIso8601String(),
      if (testName != null) 'test-name': testName,
      ...?additionalMetadata,
    };

    return uploadString(
      lcovContent,
      key: finalKey,
      contentType: 'text/plain; charset=utf-8',
      metadata: metadata,
    );
  }

  /// Build S3 request URI
  Uri _buildUri(String key) {
    if (config.endpoint != null) {
      final baseUri = Uri.parse(config.endpoint!);
      if (config.usePathStyle) {
        return baseUri.replace(
          pathSegments: [config.bucket, ...key.split('/')],
        );
      }
      return baseUri.replace(pathSegments: key.split('/'));
    }

    return Uri.https(
      '${config.bucket}.s3.${config.region}.amazonaws.com',
      '/$key',
    );
  }

  /// Generate unique S3 key
  String _generateKey(String fileName) {
    final timestamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    return 'coverage/$timestamp/$fileName';
  }

  /// Guess Content-Type from file extension
  String _guessContentType(String filePath) {
    final ext = filePath.split('.').last.toLowerCase();
    switch (ext) {
      case 'lcov':
        return 'text/plain; charset=utf-8';
      case 'json':
        return 'application/json; charset=utf-8';
      case 'xml':
        return 'application/xml; charset=utf-8';
      case 'html':
        return 'text/html; charset=utf-8';
      default:
        return 'application/octet-stream';
    }
  }
}

/// S3 upload result
class S3UploadResult {
  final bool success;
  final String? key;
  final String? url;
  final String? etag;
  final String? error;
  final int? statusCode;
  final StackTrace? stackTrace;

  S3UploadResult({
    required this.success,
    this.key,
    this.url,
    this.etag,
    this.error,
    this.statusCode,
    this.stackTrace,
  });

  Map<String, dynamic> toJson() => {
        'success': success,
        if (key != null) 'key': key,
        if (url != null) 'url': url,
        if (etag != null) 'etag': etag,
        if (error != null) 'error': error,
        if (statusCode != null) 'statusCode': statusCode,
      };

  @override
  String toString() {
    if (success) {
      return 'S3UploadResult(success: true, url: $url)';
    }
    return 'S3UploadResult(success: false, error: $error)';
  }
}
