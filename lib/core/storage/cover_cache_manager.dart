import 'dart:async';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Wraps [HttpFileService] with bounded concurrency and per-chunk inactivity
/// timeouts so stalled CDN streams fail fast and fall back to retry mirrors
/// instead of hanging indefinitely mid-download.
class _BoundedTimeoutFileService extends FileService {
  static const Duration _responseTimeout = Duration(seconds: 15);
  static const Duration _chunkTimeout = Duration(seconds: 12);

  final HttpFileService _inner = HttpFileService();

  _BoundedTimeoutFileService() {
    concurrentFetches = 4;
  }

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final res = await _inner.get(url, headers: headers).timeout(_responseTimeout);
    return _TimeoutFileServiceResponse(res, chunkTimeout: _chunkTimeout);
  }
}

class _TimeoutFileServiceResponse implements FileServiceResponse {
  final FileServiceResponse _inner;
  final Duration chunkTimeout;

  _TimeoutFileServiceResponse(this._inner, {required this.chunkTimeout});

  @override
  Stream<List<int>> get content => _inner.content.timeout(chunkTimeout);

  @override
  int? get contentLength => _inner.contentLength;

  @override
  int get statusCode => _inner.statusCode;

  @override
  DateTime get validTill => _inner.validTill;

  @override
  String? get eTag => _inner.eTag;

  @override
  String get fileExtension => _inner.fileExtension;
}

class MangaCoverCacheManager {
  static const key = 'manga_cover_cache_v2';

  static final CacheManager instance = CacheManager(
    Config(
      key,
      stalePeriod: const Duration(days: 365 * 3), // Simpan cache gambar hingga 3 tahun
      maxNrOfCacheObjects: 10000, // Kapasitas 10.000 cover & gambar
      repo: JsonCacheInfoRepository(databaseName: key),
      fileService: _BoundedTimeoutFileService(),
    ),
  );
}
