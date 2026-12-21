import 'dart:ui' show Size;
import '../../../core/services/sync_service.dart';
import '../../../shared/models/chapter.dart';

/// Computes webtoon placeholder height preserving original image aspect ratio.
double webtoonPlaceholderHeight({
  required double displayWidth,
  required double fallbackHeight,
  Size? pixelSize,
}) {
  if (displayWidth > 0 &&
      pixelSize != null &&
      pixelSize.width > 0 &&
      pixelSize.height > 0) {
    return displayWidth * (pixelSize.height / pixelSize.width);
  }
  return fallbackHeight;
}

/// Pure utility helpers for chapter matching, progress calculation, and page indexing.
class ReaderProgressHelper {
  ReaderProgressHelper._();

  static String cleanSlug(String slug) {
    return slug
        .trim()
        .replaceAll(RegExp(r'^/+|/+$'), '')
        .replaceFirst(RegExp(r'^manga/', caseSensitive: false), '')
        .replaceAll(RegExp(r'^/+|/+$'), '');
  }

  static int findChapterIndex(List<Chapter> chapters, Chapter target) {
    if (chapters.isEmpty) return -1;
    final cleanTargetSlug = target.slug.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final cleanTargetChapter =
        target.chapter.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final targetHash = SyncService.hashSlug(target.slug).toString();
    final isNumericTarget =
        cleanTargetSlug.isNotEmpty && int.tryParse(cleanTargetSlug) != null;

    for (int i = 0; i < chapters.length; i++) {
      final c = chapters[i];
      final cleanCSlug = c.slug.trim().replaceAll(RegExp(r'^/+|/+$'), '');
      final cleanCChapter = c.chapter.trim().replaceAll(RegExp(r'^/+|/+$'), '');
      if (c.slug == target.slug ||
          c.chapter == target.chapter ||
          (cleanTargetSlug.isNotEmpty && cleanCSlug == cleanTargetSlug) ||
          (cleanTargetChapter.isNotEmpty && cleanCChapter == cleanTargetChapter) ||
          (isNumericTarget &&
              (SyncService.hashSlug(c.slug).toString() == cleanTargetSlug ||
                  SyncService.hashSlug(c.chapter).toString() ==
                      cleanTargetSlug)) ||
          SyncService.hashSlug(c.slug).toString() == targetHash) {
        return i;
      }
    }
    return -1;
  }

  static bool isChapterHashOrInvalid(Chapter chapter) {
    final s = chapter.slug.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    return s.isEmpty || s == '0' || (s.length >= 6 && int.tryParse(s) != null);
  }

  static bool doesHistoryMatchChapter(
    Chapter chapter,
    Map<String, dynamic> historyItem,
  ) {
    final histChSlug = historyItem['chapterSlug']?.toString().trim() ?? '';
    final cleanHist = histChSlug.replaceAll(RegExp(r'^/+|/+$'), '');
    final cleanCurSlug = chapter.slug.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final cleanCurCh = chapter.chapter.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final isHashSlug = cleanHist.length >= 8 && int.tryParse(cleanHist) != null;

    if (histChSlug.isNotEmpty) {
      if (chapter.slug == histChSlug ||
          chapter.chapter == histChSlug ||
          cleanCurSlug == cleanHist ||
          cleanCurCh == cleanHist) {
        return true;
      }
      if (isHashSlug &&
          (SyncService.hashSlug(chapter.slug).toString() == cleanHist ||
              SyncService.hashSlug(chapter.chapter).toString() == cleanHist)) {
        return true;
      }
    }

    final canFallback = histChSlug.isEmpty || isHashSlug;
    if (!canFallback) return false;

    final histNum = (historyItem['chapterNumber'] as num?)?.toDouble();
    final curNum = chapter.chapterNumber;
    if (histNum != null && curNum != null && (histNum - curNum).abs() < 0.01) {
      return true;
    }

    final histTitle = historyItem['chapterTitle']?.toString().trim().toLowerCase();
    if (histTitle != null &&
        histTitle.isNotEmpty &&
        chapter.title.trim().toLowerCase() == histTitle) {
      return true;
    }

    return false;
  }

  /// Computes overall manga reading progress in [0.0, 1.0].
  static double? computeMangaProgress({
    required int chapterIndex,
    required int totalChapters,
    required int pageIndex,
    required int totalPages,
    required bool markAsCompleted,
    double? scrollProgress,
  }) {
    if (totalChapters <= 0 || chapterIndex < 0) return null;

    final isLastCh = chapterIndex == totalChapters - 1;
    final pageFrac = totalPages > 0 ? (pageIndex + 1) / totalPages : 0.0;
    final raw = ((chapterIndex + pageFrac) / totalChapters).clamp(0.0, 1.0);
    final remaining = totalChapters - (chapterIndex + 1);

    final atEndOfLastChapter = isLastCh &&
        totalPages > 0 &&
        (pageIndex + 1 >= totalPages ||
            (scrollProgress != null && scrollProgress >= 0.985));

    if (markAsCompleted || atEndOfLastChapter) {
      return 1.0;
    }
    if (remaining >= 2) {
      return raw.clamp(0.0, remaining >= 3 ? 0.97 : 0.98);
    }
    return raw.clamp(0.0, 0.99);
  }
}
