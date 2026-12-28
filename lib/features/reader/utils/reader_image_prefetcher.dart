import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../../../core/network/parser_channel.dart';
import '../../../core/storage/cover_cache_manager.dart';
import '../../../core/storage/local_storage.dart';
import '../../../shared/models/chapter_pages.dart';
import '../../../shared/widgets/cached_cover.dart';

class _DiskPrefetchTask {
  final int index;
  final MangaPage page;
  final String url;
  final String? chapterReferer;
  final int epoch;

  const _DiskPrefetchTask({
    required this.index,
    required this.page,
    required this.url,
    required this.chapterReferer,
    required this.epoch,
  });
}

class _RamPrefetchTask {
  final int index;
  final String url;
  final int epoch;

  const _RamPrefetchTask({
    required this.index,
    required this.url,
    required this.epoch,
  });
}

/// Prefetches upcoming page files to disk (8 ahead) and precaches nearby
/// bitmaps to RAM (4 ahead) with a single global bounded-concurrency queue.
class ReaderImagePrefetcher {
  final String source;
  final BaseCacheManager? _cacheManagerOverride;
  BaseCacheManager get _cacheManager =>
      _cacheManagerOverride ?? MangaCoverCacheManager.instance;

  final List<_DiskPrefetchTask> _diskQueue = [];
  final Set<String> _diskActive = {};
  final Set<String> _diskDone = {};
  int _activeDownloads = 0;

  final List<_RamPrefetchTask> _precacheQueue = [];
  final Set<String> _precachedUrls = {};
  bool _isPrecaching = false;

  BuildContext? _precacheContext;
  int _currentIndex = 0;
  int _memCacheWidth = 0;
  String? _chapterReferer;
  bool _isWebtoon = true;
  bool _disposed = false;
  int _epoch = 0;

  ReaderImagePrefetcher({
    required this.source,
    BaseCacheManager? cacheManager,
  }) : _cacheManagerOverride = cacheManager;

  static const int diskLookahead = 8;
  static const int ramLookahead = 4;
  static const int pagedRamLookahead = 6;
  static const int pagedRamLookbehind = 4;
  static const int maxConcurrentDownloads = 2;

  @visibleForTesting
  static List<int> computeDiskAheadIndices(int currentIndex, int pageCount) {
    if (pageCount <= 0) return const [];
    final start = (currentIndex + 1).clamp(0, pageCount);
    final end = (currentIndex + 1 + diskLookahead).clamp(0, pageCount);
    return [for (int i = start; i < end; i++) i];
  }

  @visibleForTesting
  static List<int> computeRamAheadIndices(int currentIndex, int pageCount) {
    if (pageCount <= 0) return const [];
    final start = (currentIndex + 1).clamp(0, pageCount);
    final end = (currentIndex + 1 + ramLookahead).clamp(0, pageCount);
    return [for (int i = start; i < end; i++) i];
  }

  bool _isInRamWindow(int index) {
    final behind = _isWebtoon ? 0 : pagedRamLookbehind;
    final ahead = _isWebtoon ? ramLookahead : pagedRamLookahead;
    final minIndex = _isWebtoon ? _currentIndex + 1 : _currentIndex - behind;
    final maxIndex = _currentIndex + ahead;
    return index >= minIndex && index <= maxIndex;
  }

  List<int> _computeRamWindowIndices(int currentIndex, int pageCount) {
    if (pageCount <= 0) return const [];
    final behind = _isWebtoon ? 0 : pagedRamLookbehind;
    final ahead = _isWebtoon ? ramLookahead : pagedRamLookahead;
    final start = _isWebtoon
        ? (currentIndex + 1).clamp(0, pageCount)
        : (currentIndex - behind).clamp(0, pageCount);
    final end = (currentIndex + 1 + ahead).clamp(0, pageCount);
    return [for (int i = start; i < end; i++) if (i != currentIndex) i];
  }

  int get _currentDownloads => _activeDownloads;

  @visibleForTesting
  int get debugActiveDownloads => _currentDownloads;

  void reset() {
    _epoch++;
    _diskQueue.clear();
    _diskDone.clear();
    _precacheQueue.clear();
    _precachedUrls.clear();
    _isPrecaching = false;
    _precacheContext = null;
  }

  void dispose() {
    _disposed = true;
    _epoch++;
    _diskQueue.clear();
    _diskDone.clear();
    _precacheQueue.clear();
    _precachedUrls.clear();
    _precacheContext = null;
    _isPrecaching = false;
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
    final clampedCurrent = currentIndex.clamp(0, pages.length - 1);
    _currentIndex = clampedCurrent;
    _precacheContext = context;
    _memCacheWidth = memCacheWidth;
    _chapterReferer = chapterPages.referer;
    _isWebtoon = isWebtoon;

    final diskIndices = computeDiskAheadIndices(clampedCurrent, pages.length);
    final desiredDiskUrls = <String>{};
    final desiredDiskQueue = <_DiskPrefetchTask>[];

    for (final i in diskIndices) {
      final url = resolvePrimaryUrl(pages[i]);
      if (url == null || url.isEmpty) continue;
      desiredDiskUrls.add(url);
      if (_diskDone.contains(url) || _diskActive.contains(url)) continue;

      final existingIndex = _diskQueue.indexWhere((t) => t.url == url);
      if (existingIndex >= 0) {
        final existing = _diskQueue.removeAt(existingIndex);
        desiredDiskQueue.add(existing);
      } else {
        desiredDiskQueue.add(
          _DiskPrefetchTask(
            index: i,
            page: pages[i],
            url: url,
            chapterReferer: chapterPages.referer,
            epoch: _epoch,
          ),
        );
      }
    }

    // Keep only tasks that are still in the forward lookahead.
    _diskQueue
      ..clear()
      ..addAll(desiredDiskQueue);

    final ramIndices = _computeRamWindowIndices(clampedCurrent, pages.length);
    final desiredRamUrls = <String>{};
    for (final i in ramIndices) {
      final url = resolvePrimaryUrl(pages[i]);
      if (url != null && url.isNotEmpty) desiredRamUrls.add(url);
    }
    // Remove queued RAM tasks outside the current window.
    _precacheQueue.removeWhere((task) {
      if (task.epoch == _epoch && desiredRamUrls.contains(task.url)) {
        return false;
      }
      _precachedUrls.remove(task.url);
      return true;
    });

    _pumpDiskQueue();

    // Pages already on disk (or descrambled in cache) can go straight to RAM precache.
    for (final i in ramIndices) {
      final url = resolvePrimaryUrl(pages[i]);
      if (url == null || url.isEmpty) continue;
      final hasCachedDescrambled = ParserChannel.hasScrambleParam(url) &&
          ParserChannel.getCachedDescrambledPath(url) != null;
      if (_diskDone.contains(url) || hasCachedDescrambled) {
        _enqueuePrecache(i, url, _epoch);
      }
    }
  }

  void _pumpDiskQueue() {
    if (_disposed) return;
    while (_activeDownloads < maxConcurrentDownloads && _diskQueue.isNotEmpty) {
      final task = _diskQueue.removeAt(0);
      if (_diskDone.contains(task.url) || _diskActive.contains(task.url)) {
        continue;
      }
      _diskActive.add(task.url);
      _activeDownloads++;
      unawaited(_runDiskTask(task));
    }
  }

  Future<void> _runDiskTask(_DiskPrefetchTask task) async {
    final taskEpoch = task.epoch;
    var ok = false;
    try {
      if (_disposed || taskEpoch != _epoch) return;
      ok = await _downloadSingle(task);
    } finally {
      _diskActive.remove(task.url);
      if (_activeDownloads > 0) _activeDownloads--;
      if (ok && !_disposed && taskEpoch == _epoch) {
        _diskDone.add(task.url);
        if (_isInRamWindow(task.index)) {
          _enqueuePrecache(task.index, task.url, taskEpoch);
        }
      }
      if (!_disposed) _pumpDiskQueue();
    }
  }

  Future<bool> _downloadSingle(_DiskPrefetchTask task) async {
    if (_disposed || task.epoch != _epoch) return false;
    final page = task.page;
    final url = task.url;

    // Scrambled pages (e.g. Luvyaa ?sc=...) are downloaded and descrambled natively.
    if (ParserChannel.hasScrambleParam(url)) {
      final path = await ParserChannel.fetchDescrambledImage(
        url,
        referer: task.chapterReferer,
      );
      if (path != null && path.isNotEmpty) {
        final file = File(path);
        if (file.existsSync()) {
          await _savePageDimensions(url, file);
          return true;
        }
      }
      return false;
    }

    try {
      final existing = await _cacheManager.getFileFromCache(url);
      final File file;
      if (existing != null && existing.file.existsSync()) {
        file = existing.file;
      } else {
        if (_disposed || task.epoch != _epoch) return false;
        final info = await _cacheManager.downloadFile(
          url,
          authHeaders: buildHeaders(
            url,
            source: source,
            chapterReferer: task.chapterReferer,
          ),
        );
        file = info.file;
      }
      if (file.existsSync()) {
        await _savePageDimensions(url, file);
      }
      return true;
    } catch (_) {
      final directRaw = page.directUrl?.trim() ?? '';
      final directNorm = CachedCover.normalizeUrl(directRaw);
      if (directNorm != null && directNorm.isNotEmpty && directNorm != url) {
        try {
          final existing = await _cacheManager.getFileFromCache(directNorm);
          File? file;
          if (existing != null && existing.file.existsSync()) {
            file = existing.file;
          } else if (!_disposed && task.epoch == _epoch) {
            final info = await _cacheManager.downloadFile(
              directNorm,
              authHeaders: buildHeaders(
                directNorm,
                source: source,
                chapterReferer: task.chapterReferer,
              ),
            );
            file = info.file;
          }
          if (file != null && file.existsSync()) {
            await _savePageDimensions(url, file);
            return true;
          }
        } catch (_) {}
      }
      return false;
    }
  }

  Future<void> _savePageDimensions(String cacheKey, File file) async {
    try {
      if (LocalStorage.getPagePixelSize(cacheKey) != null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          final width = descriptor.width;
          final height = descriptor.height;
          if (width > 0 && height > 0) {
            await LocalStorage.savePagePixelSize(
              cacheKey,
              width.toDouble(),
              height.toDouble(),
            );
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } catch (_) {
      // Dimensions are an optimization; ignore failures.
    }
  }

  void _enqueuePrecache(int index, String url, int epoch) {
    if (_disposed || epoch != _epoch) return;
    if (!_isInRamWindow(index)) return;
    if (!_precachedUrls.add(url)) return;
    _precacheQueue.add(_RamPrefetchTask(index: index, url: url, epoch: epoch));
    _precacheQueue.sort((a, b) {
      final distA = (a.index - _currentIndex).abs();
      final distB = (b.index - _currentIndex).abs();
      return distA.compareTo(distB);
    });
    _pumpPrecache();
  }

  void _pumpPrecache() {
    if (_disposed || _isPrecaching || _precacheQueue.isEmpty) return;
    final context = _precacheContext;
    if (context == null || !context.mounted) {
      _precacheQueue.clear();
      _precachedUrls.clear();
      return;
    }
    _isPrecaching = true;
    unawaited(_drainPrecache(_epoch));
  }

  Future<void> _drainPrecache(int epoch) async {
    try {
      while (!_disposed && epoch == _epoch) {
        final context = _precacheContext;
        if (context == null || !context.mounted) {
          _precacheQueue.clear();
          _precachedUrls.clear();
          break;
        }
        while (_precacheQueue.isNotEmpty) {
          final next = _precacheQueue.first;
          if (next.epoch != epoch) {
            _precacheQueue.removeAt(0);
            continue;
          }
          if (!_isInRamWindow(next.index)) {
            _precacheQueue.removeAt(0);
            _precachedUrls.remove(next.url);
            continue;
          }
          break;
        }
        if (_precacheQueue.isEmpty) break;
        final task = _precacheQueue.removeAt(0);
        final url = task.url;
        final ImageProvider<Object> provider;
        if (ParserChannel.hasScrambleParam(url)) {
          final cachedPath = ParserChannel.getCachedDescrambledPath(url) ??
              await ParserChannel.fetchDescrambledImage(
                url,
                referer: _chapterReferer,
              );
          if (cachedPath == null || cachedPath.isEmpty) {
            _precachedUrls.remove(url);
            continue;
          }
          provider = FileImage(File(cachedPath));
        } else {
          provider = CachedNetworkImageProvider(
            url,
            cacheManager: _cacheManager,
            headers: buildHeaders(
              url,
              source: source,
              chapterReferer: _chapterReferer,
            ),
          );
        }
        if (!context.mounted || _disposed || epoch != _epoch) {
          _precachedUrls.remove(url);
          break;
        }
        final sizedProvider = ResizeImage.resizeIfNeeded(
          _memCacheWidth > 0 ? _memCacheWidth : null,
          null,
          provider,
        );
        var failed = false;
        try {
          await precacheImage(
            sizedProvider,
            context,
            onError: (_, _) {
              failed = true;
            },
          );
          if (failed) {
            _precachedUrls.remove(url);
          }
        } catch (_) {
          _precachedUrls.remove(url);
        }
      }
    } finally {
      if (epoch == _epoch) {
        _isPrecaching = false;
        if (_precacheQueue.isNotEmpty) _pumpPrecache();
      }
    }
  }
}
