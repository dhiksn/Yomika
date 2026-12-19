import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import '../../../core/storage/cover_cache_manager.dart';
import '../../../shared/models/chapter_pages.dart';
import '../../../shared/widgets/cached_cover.dart';

/// Prefetches upcoming page files to disk (8 ahead) and precaches nearby bitmaps to RAM (4 ahead)
/// with bounded concurrency and per-chapter cleanup.
class ReaderImagePrefetcher {
  final String source;
  final Set<String> _inFlightOrDone = {};
  bool _disposed = false;
  int _epoch = 0;

  ReaderImagePrefetcher({required this.source});

  static const int diskLookahead = 8;
  static const int ramLookahead = 4;
  static const int maxConcurrentDownloads = 2;

  void reset() {
    _epoch++;
    _inFlightOrDone.clear();
  }

  void dispose() {
    _disposed = true;
    _epoch++;
    _inFlightOrDone.clear();
  }

  static String? resolvePrimaryUrl(MangaPage page) {
    final raw = page.url.trim().isNotEmpty ? page.url : (page.directUrl ?? '');
    return CachedCover.normalizeUrl(raw);
  }

  static Map<String, String> buildHeaders(
    String url, {
    required String source,
    String? chapterReferer,
  }) {
    final base = refererFor(url, source: source);
    if (chapterReferer != null && chapterReferer.isNotEmpty) {
      return {...base, 'Referer': chapterReferer};
    }
    return base;
  }

  void scheduleAround(
    BuildContext context, {
    required ChapterPages chapterPages,
    required int currentIndex,
    required int memCacheWidth,
    bool isWebtoon = true,
  }) {
    if (_disposed || chapterPages.pages.isEmpty) return;

    final pages = chapterPages.pages;
    final start = (currentIndex - 1).clamp(0, pages.length - 1);
    final diskEnd = (currentIndex + diskLookahead).clamp(0, pages.length);

    final toDownload = <MangaPage>[];
    for (int i = start; i < diskEnd; i++) {
      final url = resolvePrimaryUrl(pages[i]);
      if (url != null && url.isNotEmpty && _inFlightOrDone.add(url)) {
        toDownload.add(pages[i]);
      }
    }

    if (toDownload.isNotEmpty) {
      unawaited(_downloadBatch(toDownload, chapterPages.referer, _epoch));
    }

    // Precache 4 pages ahead + 1 behind into Flutter's ImageCache
    final ramEnd = (currentIndex + ramLookahead + 1).clamp(0, pages.length);
    for (int i = start; i < ramEnd; i++) {
      if (i == currentIndex) continue;
      final url = resolvePrimaryUrl(pages[i]);
      if (url == null || url.isEmpty) continue;

      final provider = CachedNetworkImageProvider(
        url,
        cacheManager: MangaCoverCacheManager.instance,
        headers: buildHeaders(
          url,
          source: source,
          chapterReferer: chapterPages.referer,
        ),
      );
      final sizedProvider = ResizeImage.resizeIfNeeded(
        memCacheWidth > 0 ? memCacheWidth : null,
        null,
        provider,
      );
      unawaited(
        precacheImage(
          sizedProvider,
          context,
          onError: (_, _) {},
        ),
      );
    }
  }

  Future<void> _downloadBatch(
    List<MangaPage> pages,
    String? chapterReferer,
    int epoch,
  ) async {
    int cursor = 0;
    Future<void> worker() async {
      while (!_disposed && epoch == _epoch && cursor < pages.length) {
        final page = pages[cursor++];
        await _downloadSingle(page, chapterReferer, epoch);
      }
    }

    final workers = List.generate(
      pages.length < maxConcurrentDownloads ? pages.length : maxConcurrentDownloads,
      (_) => worker(),
    );
    await Future.wait(workers);
  }

  Future<void> _downloadSingle(
    MangaPage page,
    String? chapterReferer,
    int epoch,
  ) async {
    if (_disposed || epoch != _epoch) return;
    final url = resolvePrimaryUrl(page);
    if (url == null || url.isEmpty) return;

    try {
      final existing = await MangaCoverCacheManager.instance.getFileFromCache(url);
      if (existing != null && existing.file.existsSync()) return;
      if (_disposed || epoch != _epoch) return;

      await MangaCoverCacheManager.instance.downloadFile(
        url,
        authHeaders: buildHeaders(
          url,
          source: source,
          chapterReferer: chapterReferer,
        ),
      );
    } catch (_) {
      final directRaw = page.directUrl?.trim() ?? '';
      final directNorm = CachedCover.normalizeUrl(directRaw);
      if (directNorm != null && directNorm.isNotEmpty && directNorm != url) {
        try {
          final existing =
              await MangaCoverCacheManager.instance.getFileFromCache(directNorm);
          if (existing == null || !existing.file.existsSync()) {
            if (!_disposed && epoch == _epoch) {
              await MangaCoverCacheManager.instance.downloadFile(
                directNorm,
                authHeaders: buildHeaders(
                  directNorm,
                  source: source,
                  chapterReferer: chapterReferer,
                ),
              );
            }
          }
          return;
        } catch (_) {}
      }
      _inFlightOrDone.remove(url);
    }
  }
}
