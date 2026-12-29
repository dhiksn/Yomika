import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:manga_page_view/manga_page_view.dart';
import '../../../core/storage/local_storage.dart';
import '../../../shared/models/chapter_pages.dart';
import '../models/reader_mode.dart';
import '../utils/reader_image_prefetcher.dart';
import '../utils/reader_progress_helper.dart';
import 'reader_chapter_toast.dart';
import 'reader_page_item.dart';

/// Wraps the official [MangaPageView] package widget for all 4 reader modes
/// (`webtoon`, `pagedLtr`, `pagedRtl`, `verticalPager`).
class ReaderPageView extends StatelessWidget {
  final String chapterSlug;
  final String source;
  final ChapterPages chapterPages;
  final ReaderMode readerMode;
  final MangaPageViewController controller;
  final bool pullGestureEnabled;
  final bool hasPreviousChapter;
  final bool hasNextChapter;
  final Map<int, int> pageRetryCounters;
  final ValueListenable<bool> scrollingNotifier;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<double> onProgressChanged;
  final VoidCallback onPreviousChapter;
  final VoidCallback onNextChapter;
  final ValueChanged<int> onRetryPage;
  final ValueChanged<int> onPageLoaded;
  final ValueChanged<int> onPageFailed;

  const ReaderPageView({
    super.key,
    required this.chapterSlug,
    required this.source,
    required this.chapterPages,
    required this.readerMode,
    required this.controller,
    required this.pullGestureEnabled,
    required this.hasPreviousChapter,
    required this.hasNextChapter,
    required this.pageRetryCounters,
    required this.scrollingNotifier,
    required this.onPageChanged,
    required this.onProgressChanged,
    required this.onPreviousChapter,
    required this.onNextChapter,
    required this.onRetryPage,
    required this.onPageLoaded,
    required this.onPageFailed,
  });

  int _computeMemCacheWidth(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final logicalWidth = isLandscape && size.width > 720 ? 720.0 : size.width;
    return (logicalWidth * 1.5).round().clamp(360, 720);
  }

  double _computeWebtoonWidth(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    return (isLandscape && size.width > 720) ? 720.0 : size.width;
  }

  @override
  Widget build(BuildContext context) {
    final pages = chapterPages.pages;
    if (pages.isEmpty) {
      return const Center(
        child: Text(
          'Tidak ada gambar pada bab ini.',
          style: TextStyle(color: Colors.white70),
        ),
      );
    }

    final screenSize = MediaQuery.sizeOf(context);
    final isWebtoon = readerMode.isWebtoon;
    final webtoonWidth = _computeWebtoonWidth(context);
    final fallbackPlaceholderHeight =
        webtoonWidth > 0 ? webtoonWidth * 3.0 : screenSize.width * 3.0;
    final memCacheWidth = _computeMemCacheWidth(context);
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    final enablePrevDrag = pullGestureEnabled && hasPreviousChapter;
    final enableNextDrag = pullGestureEnabled && hasNextChapter;

    return MangaPageView(
      key: ValueKey('mpv_${chapterSlug}_${readerMode.storageValue}'),
      controller: controller,
      mode: readerMode.engineMode,
      direction: readerMode.engineDirection,
      pageCount: pages.length,
      options: MangaPageViewOptions(
        initialPageSize: isWebtoon
            ? Size(webtoonWidth, fallbackPlaceholderHeight)
            : screenSize,
        precacheAhead: isWebtoon ? 5 : 6,
        precacheBehind: isWebtoon ? 4 : 5,
        mainAxisOverscroll: isWebtoon || enablePrevDrag || enableNextDrag,
        crossAxisOverscroll: false,
        spacing: 0.0,
        padding: EdgeInsets.zero,
        minZoomLevel: 1.0,
        maxZoomLevel: 3.5,
        presetZoomLevels: const [1.0, 2.2],
        initialFadeInDuration: Duration.zero,
        edgeIndicatorContainerSize: 100.0,
      ),
      pageBuilder: (context, index) {
        final page = pages[index];
        final pageCacheKey =
            ReaderImagePrefetcher.resolvePrimaryUrl(page) ?? page.url.trim();
        final cachedPixelSize = isWebtoon
            ? LocalStorage.getPagePixelSize(pageCacheKey)
            : null;
        final pagePlaceholderHeight = isWebtoon
            ? webtoonPlaceholderHeight(
                displayWidth: webtoonWidth,
                fallbackHeight: fallbackPlaceholderHeight,
                pixelSize: cachedPixelSize,
              )
            : fallbackPlaceholderHeight;
        final item = ReaderPageItem(
          page: page,
          pageIndex: index,
          chapterSlug: chapterSlug,
          source: source,
          chapterReferer: chapterPages.referer,
          isWebtoon: isWebtoon,
          retryCount: pageRetryCounters[index] ?? 0,
          memCacheWidth: memCacheWidth,
          placeholderHeight: pagePlaceholderHeight,
          isScrolling: isWebtoon ? scrollingNotifier : null,
          onRetry: () => onRetryPage(index),
          onLoaded: () => onPageLoaded(index),
          onFailed: () => onPageFailed(index),
        );

        if (!isWebtoon) return item;

        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isLandscape ? 720 : double.infinity,
            ),
            child: item,
          ),
        );
      },
      onPageChange: onPageChanged,
      onProgressChange: onProgressChanged,
      startEdgeDragIndicatorBuilder: enablePrevDrag
          ? (ctx, info) => ReaderEdgeDragPill(
                info: info,
                readyLabel: 'Lepas untuk bab sebelumnya',
                idleLabel: 'Tarik untuk bab sebelumnya',
                icon: Icons.arrow_upward_rounded,
              )
          : null,
      endEdgeDragIndicatorBuilder: enableNextDrag
          ? (ctx, info) => ReaderEdgeDragPill(
                info: info,
                readyLabel: 'Lepas untuk bab berikutnya',
                idleLabel: 'Tarik untuk bab berikutnya',
                icon: Icons.arrow_downward_rounded,
              )
          : null,
      onStartEdgeDrag: enablePrevDrag ? onPreviousChapter : null,
      onEndEdgeDrag: enableNextDrag ? onNextChapter : null,
    );
  }
}
