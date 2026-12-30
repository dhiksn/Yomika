import 'package:flutter/foundation.dart';
import 'package:manga_page_view/manga_page_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import '../../../core/storage/local_storage.dart';
import '../../../shared/models/chapter_pages.dart';
import '../models/reader_mode.dart';
import '../utils/reader_image_prefetcher.dart';
import '../utils/reader_progress_helper.dart';
import 'reader_chapter_toast.dart';
import 'reader_page_item.dart';

/// Unified reader view supporting two selectable engines:
/// - `useLegacyEngine == false`: CustomScrollView + SuperSliverList / PageView.builder
/// - `useLegacyEngine == true`: legacy `manga_page_view` package
class ReaderPageView extends StatefulWidget {
  final String chapterSlug;
  final String source;
  final ChapterPages chapterPages;
  final ReaderMode readerMode;
  final dynamic controller; // ReaderPageController
  final bool useLegacyEngine;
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
    this.useLegacyEngine = false,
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

  @override
  State<ReaderPageView> createState() => _ReaderPageViewState();
}

class _ReaderPageViewState extends State<ReaderPageView>
    with SingleTickerProviderStateMixin {
  late final ScrollController _scrollController;
  late final ListController _listController;
  late final PageController _pageController;
  late final TransformationController _transformationController;
  late final AnimationController _zoomAnimationController;
  Animation<Matrix4>? _zoomAnimation;
  bool _isZoomed = false;

  static const double _minZoomScale = 1.0;
  static const double _maxZoomScale = 3.5;
  static const double _doubleTapZoomScale = 2.2;

  static const double _pagedChapterSwipeThreshold = 48.0;
  double _pagedOverscroll = 0.0;
  bool _pagedSwipeTriggered = false;

  static const double _webtoonChapterSwipeThreshold = 72.0;
  double _webtoonOverscroll = 0.0;
  bool _webtoonSwipeTriggered = false;

  int _lastReportedWebtoonPage = -1;
  double _lastReportedWebtoonProgress = -1.0;

  String? _cachedMetaChapterSlug;
  double _cachedMetaWidth = -1.0;
  int _cachedMetaPageCount = -1;
  List<String> _cachedPageKeys = const [];
  List<double> _cachedEstimatedHeights = const [];

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _scrollController = c.scrollController as ScrollController;
    _listController = c.listController as ListController;
    _pageController = c.pageController as PageController;
    _transformationController = TransformationController();
    _transformationController.addListener(_onTransformationChanged);
    _zoomAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        final anim = _zoomAnimation;
        if (anim != null) {
          _transformationController.value = anim.value;
        }
      });
    c.attachZoomHandlers(
      onToggleDoubleTapZoom: _handleDoubleTapZoom,
      onResetZoom: _resetZoom,
    );
    _scrollController.addListener(_onWebtoonScroll);
  }

  @override
  void didUpdateWidget(covariant ReaderPageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapterSlug != widget.chapterSlug ||
        oldWidget.readerMode != widget.readerMode) {
      _pagedOverscroll = 0.0;
      _pagedSwipeTriggered = false;
      _webtoonOverscroll = 0.0;
      _webtoonSwipeTriggered = false;
      _lastReportedWebtoonPage = -1;
      _lastReportedWebtoonProgress = -1.0;
      _cachedMetaChapterSlug = null;
      _resetZoom();
    }
  }

  @override
  void dispose() {
    widget.controller.detachZoomHandlers();
    _scrollController.removeListener(_onWebtoonScroll);
    _transformationController.removeListener(_onTransformationChanged);
    _zoomAnimationController.dispose();
    _transformationController.dispose();
    super.dispose();
  }

  void _onTransformationChanged() {
    final scale = _transformationController.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.01;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  void _animateZoomTo(Matrix4 endMatrix) {
    _zoomAnimationController.stop();
    _zoomAnimation = Matrix4Tween(
      begin: _transformationController.value.clone(),
      end: endMatrix,
    ).animate(CurvedAnimation(
      parent: _zoomAnimationController,
      curve: Curves.easeOutCubic,
    ));
    _zoomAnimationController.forward(from: 0.0);
  }

  void _resetZoom() {
    _zoomAnimationController.stop();
    if (_transformationController.value != Matrix4.identity()) {
      _transformationController.value = Matrix4.identity();
    }
    if (_isZoomed && mounted) {
      setState(() => _isZoomed = false);
    }
  }

  void _handleDoubleTapZoom(Offset localPosition) {
    if (!mounted) return;
    final currentScale = _transformationController.value.getMaxScaleOnAxis();
    if (currentScale > 1.05) {
      _animateZoomTo(Matrix4.identity());
      return;
    }
    final size = context.size ?? MediaQuery.sizeOf(context);
    const targetScale = _doubleTapZoomScale;
    final dx = (-localPosition.dx * (targetScale - 1.0))
        .clamp(-size.width * (targetScale - 1.0), 0.0);
    final dy = (-localPosition.dy * (targetScale - 1.0))
        .clamp(-size.height * (targetScale - 1.0), 0.0);
    final endMatrix = Matrix4.identity()
      ..translateByDouble(dx, dy, 0.0, 1.0)
      ..scaleByDouble(targetScale, targetScale, 1.0, 1.0);
    _animateZoomTo(endMatrix);
  }

  void _onZoomInteractionEnd(ScaleEndDetails details) {
    final scale = _transformationController.value.getMaxScaleOnAxis();
    if (scale > 1.0 && scale < 1.02) {
      _animateZoomTo(Matrix4.identity());
    }
  }

  Widget _wrapWithZoom(Widget child) {
    return InteractiveViewer(
      transformationController: _transformationController,
      minScale: _minZoomScale,
      maxScale: _maxZoomScale,
      panEnabled: _isZoomed,
      scaleEnabled: true,
      boundaryMargin: EdgeInsets.zero,
      clipBehavior: Clip.hardEdge,
      onInteractionStart: (_) => _zoomAnimationController.stop(),
      onInteractionEnd: _onZoomInteractionEnd,
      child: child,
    );
  }

  bool get _isWebtoon => widget.readerMode.isWebtoon;
  bool get _isVerticalPager => widget.readerMode == ReaderMode.verticalPager;

  int _memCacheWidth(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final logicalWidth = MediaQuery.orientationOf(context) == Orientation.landscape && size.width > 720 ? 720.0 : size.width;
    return (logicalWidth * 1.5).round().clamp(360, 720);
  }

  double _webtoonWidth(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return MediaQuery.orientationOf(context) == Orientation.landscape && size.width > 720 ? 720.0 : size.width;
  }

  void _ensureWebtoonMetaCache(
    List<MangaPage> pages,
    double webtoonWidth,
    double fallbackHeight,
  ) {
    if (_cachedMetaChapterSlug == widget.chapterSlug &&
        _cachedMetaWidth == webtoonWidth &&
        _cachedMetaPageCount == pages.length) {
      return;
    }
    _cachedMetaChapterSlug = widget.chapterSlug;
    _cachedMetaWidth = webtoonWidth;
    _cachedMetaPageCount = pages.length;
    _cachedPageKeys = List<String>.generate(
      pages.length,
      (i) => ReaderImagePrefetcher.resolvePrimaryUrl(pages[i]) ??
          pages[i].url.trim(),
      growable: false,
    );
    _cachedEstimatedHeights = List<double>.generate(
      pages.length,
      (i) {
        final pixelSize = LocalStorage.getPagePixelSize(_cachedPageKeys[i]);
        final height = webtoonPlaceholderHeight(
          displayWidth: webtoonWidth,
          fallbackHeight: fallbackHeight,
          pixelSize: pixelSize,
        );
        return height.isFinite && height > 0 ? height : fallbackHeight;
      },
      growable: false,
    );
  }

  double _resolveEstimatedHeight(
    int index,
    double webtoonWidth,
    double fallbackHeight,
  ) {
    if (index < 0 || index >= _cachedEstimatedHeights.length) {
      return 280.0;
    }
    final cached = _cachedEstimatedHeights[index];
    // Refresh from LocalStorage if prefetcher has since decoded real dimensions.
    if (cached == fallbackHeight && index < _cachedPageKeys.length) {
      final pixelSize = LocalStorage.getPagePixelSize(_cachedPageKeys[index]);
      if (pixelSize != null) {
        final resolved = webtoonPlaceholderHeight(
          displayWidth: webtoonWidth,
          fallbackHeight: fallbackHeight,
          pixelSize: pixelSize,
        );
        if (resolved.isFinite && resolved > 0) {
          _cachedEstimatedHeights[index] = resolved;
          return resolved;
        }
      }
    }
    return cached;
  }

  void _onWebtoonScroll() {
    if (!_isWebtoon || !mounted) return;
    final sc = _scrollController;
    if (!sc.hasClients) return;
    final offset = sc.offset;
    final max = sc.position.maxScrollExtent;
    final progress = max > 0 ? (offset / max).clamp(0.0, 1.0) : 0.0;

    int idx = 0;
    try {
      if (_listController.isAttached) {
        final range = _listController.visibleRange;
        if (range != null) idx = range.$1;
      }
    } catch (_) {}
    final total = widget.chapterPages.pages.length;
    if (total > 0) idx = idx.clamp(0, total - 1);

    widget.controller.recordEnginePage(idx);

    if (idx != _lastReportedWebtoonPage) {
      _lastReportedWebtoonPage = idx;
      widget.onPageChanged(idx);
    }
    if ((progress - _lastReportedWebtoonProgress).abs() >= 0.002 ||
        progress == 0.0 ||
        progress == 1.0) {
      _lastReportedWebtoonProgress = progress;
      widget.onProgressChanged(progress);
    }
  }

  bool _onWebtoonScrollNotification(ScrollNotification notification) {
    if (!widget.pullGestureEnabled || _isZoomed) return false;
    if (notification.depth != 0) return false;
    if (notification.metrics.axis != Axis.vertical) return false;

    if (notification is ScrollStartNotification) {
      _webtoonOverscroll = 0.0;
      // Hanya reset latch saat user mulai gesture drag baru (bukan momentum fling).
      if (notification.dragDetails != null) {
        _webtoonSwipeTriggered = false;
      }
    } else if (notification is ScrollEndNotification) {
      _webtoonOverscroll = 0.0;
      widget.controller.refreshIntraPageRatio();
    } else if (notification is OverscrollNotification) {
      if (notification.dragDetails == null || _webtoonSwipeTriggered) {
        return false;
      }
      final metrics = notification.metrics;
      if (notification.overscroll > 0 &&
          metrics.pixels >= metrics.maxScrollExtent - 0.5) {
        _webtoonOverscroll += notification.overscroll;
        _checkWebtoonSwipe(forward: true);
      } else if (notification.overscroll < 0 &&
          metrics.pixels <= metrics.minScrollExtent + 0.5) {
        _webtoonOverscroll += notification.overscroll;
        _checkWebtoonSwipe(forward: false);
      }
    } else if (notification is ScrollUpdateNotification) {
      if (notification.dragDetails == null || _webtoonSwipeTriggered) {
        return false;
      }
      final metrics = notification.metrics;
      final over = metrics.pixels - metrics.maxScrollExtent;
      final under = metrics.minScrollExtent - metrics.pixels;
      if (over > 0) {
        _webtoonOverscroll = over;
        _checkWebtoonSwipe(forward: true);
      } else if (under > 0) {
        _webtoonOverscroll = -under;
        _checkWebtoonSwipe(forward: false);
      } else {
        _webtoonOverscroll = 0.0;
      }
    }
    return false;
  }

  void _checkWebtoonSwipe({required bool forward}) {
    if (_webtoonSwipeTriggered) return;
    if (forward) {
      if (_webtoonOverscroll >= _webtoonChapterSwipeThreshold &&
          widget.hasNextChapter) {
        _webtoonSwipeTriggered = true;
        _webtoonOverscroll = 0.0;
        widget.onNextChapter();
      }
    } else {
      if (_webtoonOverscroll <= -_webtoonChapterSwipeThreshold &&
          widget.hasPreviousChapter) {
        _webtoonSwipeTriggered = true;
        _webtoonOverscroll = 0.0;
        widget.onPreviousChapter();
      }
    }
  }

  bool _onPagedScrollNotification(ScrollNotification notification) {
    if (!widget.pullGestureEnabled) return false;
    if (notification.depth != 0) return false;
    if (!_pageController.hasClients) return false;
    final expectedAxis = _isVerticalPager ? Axis.vertical : Axis.horizontal;
    if (notification.metrics.axis != expectedAxis) return false;

    if (notification is ScrollStartNotification) {
      _pagedOverscroll = 0.0;
      _pagedSwipeTriggered = false;
    } else if (notification is ScrollEndNotification) {
      _pagedOverscroll = 0.0;
    } else if (notification is OverscrollNotification) {
      final metrics = notification.metrics;
      if (notification.overscroll > 0 &&
          metrics.pixels >= metrics.maxScrollExtent - 0.5) {
        _pagedOverscroll += notification.overscroll;
        _checkPagedSwipe(forward: true);
      } else if (notification.overscroll < 0 &&
          metrics.pixels <= metrics.minScrollExtent + 0.5) {
        _pagedOverscroll += notification.overscroll;
        _checkPagedSwipe(forward: false);
      }
    } else if (notification is ScrollUpdateNotification) {
      final metrics = notification.metrics;
      final over = metrics.pixels - metrics.maxScrollExtent;
      final under = metrics.minScrollExtent - metrics.pixels;
      if (over > 0) {
        _pagedOverscroll = over;
        _checkPagedSwipe(forward: true);
      } else if (under > 0) {
        _pagedOverscroll = -under;
        _checkPagedSwipe(forward: false);
      } else {
        _pagedOverscroll = 0.0;
      }
    }
    return false;
  }

  void _checkPagedSwipe({required bool forward}) {
    if (_pagedSwipeTriggered) return;
    if (forward) {
      if (_pagedOverscroll >= _pagedChapterSwipeThreshold &&
          widget.hasNextChapter) {
        _pagedSwipeTriggered = true;
        widget.onNextChapter();
      }
    } else {
      if (_pagedOverscroll <= -_pagedChapterSwipeThreshold &&
          widget.hasPreviousChapter) {
        _pagedSwipeTriggered = true;
        widget.onPreviousChapter();
      }
    }
  }

  Widget _buildPageItem(BuildContext context, int index, bool isWebtoon) {
    final pages = widget.chapterPages.pages;
    final page = pages[index];
    final memCacheWidth = _memCacheWidth(context);
    final webtoonWidth = _webtoonWidth(context);
    final fallbackPlaceholderHeight = webtoonWidth > 0 ? webtoonWidth * 2.8 : MediaQuery.sizeOf(context).width * 2.8;
    final double placeholderHeight;
    if (isWebtoon && _cachedMetaChapterSlug == widget.chapterSlug) {
      placeholderHeight = _resolveEstimatedHeight(
        index,
        webtoonWidth,
        fallbackPlaceholderHeight,
      );
    } else if (isWebtoon) {
      final pageCacheKey = ReaderImagePrefetcher.resolvePrimaryUrl(page) ?? page.url.trim();
      final cachedPixelSize = LocalStorage.getPagePixelSize(pageCacheKey);
      placeholderHeight = webtoonPlaceholderHeight(
        displayWidth: webtoonWidth,
        fallbackHeight: fallbackPlaceholderHeight,
        pixelSize: cachedPixelSize,
      );
    } else {
      placeholderHeight = fallbackPlaceholderHeight;
    }

    return ReaderPageItem(
      key: ValueKey('reader_page_${widget.chapterSlug}_${index}_${widget.pageRetryCounters[index] ?? 0}'),
      page: page,
      pageIndex: index,
      chapterSlug: widget.chapterSlug,
      source: widget.source,
      chapterReferer: widget.chapterPages.referer,
      isWebtoon: isWebtoon,
      retryCount: widget.pageRetryCounters[index] ?? 0,
      memCacheWidth: memCacheWidth,
      placeholderHeight: placeholderHeight,
      isScrolling: isWebtoon ? widget.scrollingNotifier : null,
      onRetry: () => widget.onRetryPage(index),
      onLoaded: () => widget.onPageLoaded(index),
      onFailed: () => widget.onPageFailed(index),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = widget.chapterPages.pages;
    if (pages.isEmpty) {
      return const Center(child: Text('Tidak ada gambar pada bab ini.', style: TextStyle(color: Colors.white70)));
    }

    final isWebtoon = _isWebtoon;
    final isPagedVertical = _isVerticalPager;

    if (widget.useLegacyEngine) {
      return _buildLegacyMangaPageView(context, pages, isWebtoon);
    }

    if (isWebtoon) {
      final showEndBanner = !widget.hasNextChapter;
      final itemCount = pages.length + (showEndBanner ? 1 : 0);
      final webtoonWidth = _webtoonWidth(context);
      final fallbackHeight = webtoonWidth > 0
          ? webtoonWidth * 2.8
          : MediaQuery.sizeOf(context).width * 2.8;
      _ensureWebtoonMetaCache(pages, webtoonWidth, fallbackHeight);
      return _wrapWithZoom(
        NotificationListener<ScrollNotification>(
          onNotification: _onWebtoonScrollNotification,
          child: CustomScrollView(
            controller: _scrollController,
            physics: _isZoomed
                ? const NeverScrollableScrollPhysics()
                : const BouncingScrollPhysics(),
            slivers: [
              SuperSliverList.builder(
                listController: _listController,
                itemCount: itemCount,
                addAutomaticKeepAlives: false,
                addRepaintBoundaries: false,
                extentEstimation: (index, _) {
                  if (index == null) return 0.0;
                  return _resolveEstimatedHeight(
                    index,
                    webtoonWidth,
                    fallbackHeight,
                  );
                },
                itemBuilder: (ctx, index) {
                  if (index >= pages.length) {
                    return const _ChapterEndBanner();
                  }
                  final isLandscape = MediaQuery.orientationOf(ctx) == Orientation.landscape;
                  final item = _buildPageItem(ctx, index, true);
                  return Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: isLandscape ? 720 : double.infinity),
                      child: item,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      );
    }

    // Paged modes
    final scrollDir = isPagedVertical ? Axis.vertical : Axis.horizontal;
    return _wrapWithZoom(
      NotificationListener<ScrollNotification>(
        onNotification: _onPagedScrollNotification,
        child: PageView.builder(
          controller: _pageController,
          scrollDirection: scrollDir,
          reverse: widget.readerMode.isRtl,
          physics: _isZoomed ? const NeverScrollableScrollPhysics() : null,
          itemCount: pages.length,
          onPageChanged: (i) {
            widget.controller.recordEnginePage(i);
            widget.onPageChanged(i);
            final total = pages.length;
            final progress = total > 1 ? (i / (total - 1)).clamp(0.0, 1.0) : (total == 1 ? 1.0 : 0.0);
            widget.onProgressChanged(progress);
          },
          itemBuilder: (ctx, index) {
            final isLast = index == pages.length - 1 && !widget.hasNextChapter;
            final item = _buildPageItem(ctx, index, false);
            final content = isLast
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [item, const _ChapterEndBanner()],
                  )
                : item;
            return ColoredBox(
              color: Colors.black,
              child: SingleChildScrollView(
                physics: _isZoomed ? const NeverScrollableScrollPhysics() : null,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: MediaQuery.sizeOf(ctx).height),
                  child: content,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLegacyMangaPageView(
    BuildContext context,
    List<MangaPage> pages,
    bool isWebtoon,
  ) {
    final screenSize = MediaQuery.sizeOf(context);
    final webtoonWidth = _webtoonWidth(context);
    final fallbackPlaceholderHeight =
        webtoonWidth > 0 ? webtoonWidth * 2.8 : screenSize.width * 2.8;
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final enablePrevDrag = widget.pullGestureEnabled && widget.hasPreviousChapter;
    final enableNextDrag = widget.pullGestureEnabled && widget.hasNextChapter;

    return MangaPageView(
      key: ValueKey('mpv_${widget.chapterSlug}_${widget.readerMode.storageValue}'),
      controller: widget.controller.engineController as MangaPageViewController,
      mode: widget.readerMode.engineMode,
      direction: widget.readerMode.engineDirection,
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
      pageBuilder: (ctx, index) {
        final item = _buildPageItem(ctx, index, isWebtoon);
        final isLastOfLatest = index == pages.length - 1 && !widget.hasNextChapter;

        if (!isWebtoon) {
          if (!isLastOfLatest) return item;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              item,
              const _ChapterEndBanner(),
            ],
          );
        }

        final webtoonItem = Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isLandscape ? 720 : double.infinity,
            ),
            child: item,
          ),
        );

        if (!isLastOfLatest) return webtoonItem;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            webtoonItem,
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isLandscape ? 720 : double.infinity,
                ),
                child: const _ChapterEndBanner(),
              ),
            ),
          ],
        );
      },
      onPageChange: widget.onPageChanged,
      onProgressChange: widget.onProgressChanged,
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
      onStartEdgeDrag: enablePrevDrag ? widget.onPreviousChapter : null,
      onEndEdgeDrag: enableNextDrag ? widget.onNextChapter : null,
    );
  }
}

class _ChapterEndBanner extends StatelessWidget {
  const _ChapterEndBanner();
  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.viewPaddingOf(context).bottom;
    return Container(
      width: double.infinity,
      color: Colors.black,
      padding: EdgeInsets.fromLTRB(24, 36, 24, bottomPad + 44),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(child: Divider(color: Color(0xFF262A33), thickness: 1)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('BAB TERBARU SELESAI', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1.6, color: const Color(0xFF8B93A4))),
              ),
              const Expanded(child: Divider(color: Color(0xFF262A33), thickness: 1)),
            ],
          ),
          const SizedBox(height: 16),
          Builder(builder: (context) {
            final style = LocalStorage.getEndBannerFontStyle();
            return Text(
              'END',
              style: TextStyle(
                fontFamily: 'AnimeAce',
                fontSize: 42,
                height: 1.0,
                fontWeight: style == 'bold' ? FontWeight.w700 : FontWeight.w400,
                fontStyle: style == 'italic' ? FontStyle.italic : FontStyle.normal,
                letterSpacing: 2.0,
                color: const Color(0xFFF2F4F8),
              ),
            );
          }),
        ],
      ),
    );
  }
}
