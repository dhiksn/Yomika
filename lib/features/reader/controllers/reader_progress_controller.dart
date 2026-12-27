import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../../core/services/sync_service.dart';
import '../../../core/storage/local_storage.dart';
import '../../../shared/models/chapter.dart';
import '../../../shared/models/chapter_pages.dart';
import '../utils/reader_progress_helper.dart';

/// Handles debounced & exit progress persistence, active reader session tracking,
/// read/unread chapter synchronization, and reading statistics.
class ReaderProgressController {
  final String mangaSlug;
  final String mangaTitle;
  final String source;
  final String? cover;
  final String origin;
  final String detailsOrigin;
  final String? sourceName;

  Timer? _saveDebounce;
  String? _lastSyncedReadKey;
  DateTime _sessionStartTime = DateTime.now();
  int _sessionInitialPage = 0;

  ReaderProgressController({
    required this.mangaSlug,
    required this.mangaTitle,
    required this.source,
    required this.cover,
    required this.origin,
    required this.detailsOrigin,
    required this.sourceName,
  });

  void resetSessionAnchor(int currentPageIndex) {
    _sessionStartTime = DateTime.now();
    _sessionInitialPage = currentPageIndex;
  }

  void scheduleDebouncedSave(VoidCallback onSave) {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 450), onSave);
  }

  void cancelPendingSave() {
    _saveDebounce?.cancel();
  }

  Future<void> saveProgress({
    required Chapter currentChapter,
    required List<Chapter> chapters,
    required ChapterPages? chapterPages,
    required int currentPageIndex,
    required double scrollProgress,
    double? intraPageRatio,
    bool markAsCompleted = false,
  }) async {
    if (chapterPages == null) return;

    final totalPages = chapterPages.pages.isNotEmpty
        ? chapterPages.pages.length
        : chapterPages.totalPages;
    final safePageIdx =
        totalPages > 0 ? currentPageIndex.clamp(0, totalPages - 1) : 0;
    final chIdx = ReaderProgressHelper.findChapterIndex(chapters, currentChapter);
    final totalChs = chapters.length;

    final effectiveCompleted = markAsCompleted ||
        (chIdx >= 0 &&
            chIdx == totalChs - 1 &&
            totalPages > 0 &&
            (safePageIdx >= totalPages - 1 || scrollProgress >= 0.985));

    final resolvedPageIdx =
        (effectiveCompleted && totalPages > 0) ? totalPages - 1 : safePageIdx;
    final double resolvedRatio = effectiveCompleted
        ? 1.0
        : (intraPageRatio ?? scrollProgress).clamp(0.0, 1.0);

    final totalProgress = ReaderProgressHelper.computeMangaProgress(
      chapterIndex: chIdx,
      totalChapters: totalChs,
      pageIndex: resolvedPageIdx,
      totalPages: totalPages,
      markAsCompleted: effectiveCompleted,
      scrollProgress: scrollProgress,
    );

    try {
      await LocalStorage.saveHistory(
        slug: mangaSlug,
        title: mangaTitle,
        cover: cover,
        source: source,
        chapterSlug: currentChapter.slug,
        chapterTitle: currentChapter.title,
        page: resolvedPageIdx + 1,
        totalPages: totalPages > 0 ? totalPages : 1,
        pageOffset: 0,
        pageOffsetRatio: resolvedRatio,
        scrollOffset: 0,
        percent: totalProgress,
        totalChapters: totalChs > 0 ? totalChs : null,
        chapterNumber: chIdx >= 0
            ? (chIdx + 1).toDouble()
            : (currentChapter.chapterNumber ?? 1.0),
        pageHeights: null,
      );
    } catch (e) {
      debugPrint('[ReaderProgressController] saveHistory error: $e');
    }

    await _syncReadChapters(
      chapters: chapters,
      chIdx: chIdx,
      isCompleted: totalProgress != null && totalProgress >= 0.999,
      currentChapterSlug: currentChapter.slug,
    );
  }

  Future<void> _syncReadChapters({
    required List<Chapter> chapters,
    required int chIdx,
    required bool isCompleted,
    required String currentChapterSlug,
  }) async {
    if (chapters.isEmpty || chIdx < 0) return;
    final syncKey = '$chIdx|$isCompleted|${chapters.length}';
    if (_lastSyncedReadKey == syncKey) return;
    _lastSyncedReadKey = syncKey;

    final endIdx = isCompleted ? chapters.length : chIdx + 1;
    final toMarkRead = <String>[];
    for (int i = 0; i < endIdx; i++) {
      final c = chapters[i];
      if (c.slug.isNotEmpty) {
        toMarkRead.add(c.slug);
        toMarkRead.add(SyncService.hashSlug(c.slug).toString());
      }
      if (c.chapter.isNotEmpty) {
        toMarkRead.add(c.chapter);
        toMarkRead.add(SyncService.hashSlug(c.chapter).toString());
      }
      if (c.title.isNotEmpty) {
        toMarkRead.add(c.title);
        toMarkRead.add(SyncService.hashSlug(c.title).toString());
      }
    }
    if (toMarkRead.isNotEmpty) {
      try {
        await LocalStorage.markChaptersAsRead(
          mangaSlug,
          toMarkRead,
          source: source,
        );
      } catch (_) {}
    }

    if (!isCompleted && chIdx < chapters.length - 1) {
      final toMarkUnread = <String>[];
      for (int i = chIdx + 1; i < chapters.length; i++) {
        final c = chapters[i];
        if (c.slug.isNotEmpty) {
          toMarkUnread.add(c.slug);
          toMarkUnread.add(SyncService.hashSlug(c.slug).toString());
        }
        if (c.chapter.isNotEmpty) {
          toMarkUnread.add(c.chapter);
          toMarkUnread.add(SyncService.hashSlug(c.chapter).toString());
        }
      }
      if (toMarkUnread.isNotEmpty) {
        try {
          await LocalStorage.markChaptersAsUnread(
            mangaSlug,
            toMarkUnread,
            source: source,
          );
        } catch (_) {}
      }
    }

    // Ensure current chapter slug hash is always marked
    if (currentChapterSlug.isNotEmpty) {
      try {
        await LocalStorage.markChaptersAsRead(
          mangaSlug,
          [
            currentChapterSlug,
            SyncService.hashSlug(currentChapterSlug).toString(),
          ],
          source: source,
        );
      } catch (_) {}
    }
  }

  Future<void> saveActiveSession({
    required Chapter currentChapter,
    required List<Chapter> chapters,
    required int currentPageIndex,
    required double scrollProgress,
    double? intraPageRatio,
  }) async {
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final resolvedRatio = (intraPageRatio ?? scrollProgress).clamp(0.0, 1.0);
      await LocalStorage.saveActiveReaderSession({
        'isOpen': true,
        'mangaSlug': mangaSlug,
        'mangaTitle': mangaTitle,
        'source': source,
        'cover': cover,
        'chapter': currentChapter.toJson(),
        'chapters': chapters.map((c) => c.toJson()).toList(),
        'page': currentPageIndex + 1,
        'pageOffset': 0.0,
        'scrollOffset': 0.0,
        'pageOffsetRatio': resolvedRatio,
        'origin': origin,
        'detailsOrigin': detailsOrigin,
        'sourceName': sourceName,
        'timestamp': now,
        'updatedAt': now,
      });
    } catch (_) {}
  }

  Future<void> clearActiveSession() async {
    try {
      await LocalStorage.clearActiveReaderSession();
    } catch (_) {}
  }

  void recordSessionStats(int currentPageIndex, {bool chapterCompleted = false}) {
    try {
      if (!LocalStorage.isReadingStatsEnabled()) return;
      final now = DateTime.now();
      final durationSeconds = now.difference(_sessionStartTime).inSeconds;
      final pagesRead = (currentPageIndex - _sessionInitialPage).abs();

      if (durationSeconds >= 2 || pagesRead > 0 || chapterCompleted) {
        LocalStorage.recordReadingStats(
          slug: mangaSlug,
          title: mangaTitle,
          seconds: durationSeconds,
          pages: pagesRead > 0 ? pagesRead : 1,
          chapterCompleted: chapterCompleted,
        );
      }
      _sessionStartTime = now;
      _sessionInitialPage = currentPageIndex;
    } catch (_) {}
  }

  void dispose() {
    _saveDebounce?.cancel();
  }
}
