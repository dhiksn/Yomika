import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/network/parser_channel.dart';
import '../../../core/storage/local_storage.dart';
import '../../../shared/models/chapter_pages.dart';
import '../../../shared/widgets/cached_cover.dart';
import '../../../shared/widgets/webtoon_safe_image.dart';
import '../../translator/widgets/reader_page_translator_wrapper.dart';
import '../utils/reader_image_prefetcher.dart';
import 'reader_page_error.dart';

/// Renders a single manga page for either Webtoon (continuous) or Paged mode
/// with individual retry support, translation wrapper, and cached loading.
class ReaderPageItem extends StatefulWidget {
  final MangaPage page;
  final int pageIndex;
  final String chapterSlug;
  final String source;
  final String? chapterReferer;
  final bool isWebtoon;
  final int retryCount;
  final int memCacheWidth;
  final double placeholderHeight;
  final ValueListenable<bool>? isScrolling;
  final VoidCallback onRetry;
  final VoidCallback? onLoaded;
  final VoidCallback? onFailed;

  const ReaderPageItem({
    super.key,
    required this.page,
    required this.pageIndex,
    required this.chapterSlug,
    required this.source,
    this.chapterReferer,
    required this.isWebtoon,
    required this.retryCount,
    required this.memCacheWidth,
    required this.placeholderHeight,
    this.isScrolling,
    required this.onRetry,
    this.onLoaded,
    this.onFailed,
  });

  @override
  State<ReaderPageItem> createState() => _ReaderPageItemState();
}

class _ReaderPageItemState extends State<ReaderPageItem> {
  final GlobalKey _webtoonImageKey = GlobalKey();
  int _localRetry = 0;
  Future<String?>? _descrambledFuture;
  String? _descrambledUrl;
  int _descrambledRetryKey = -1;

  void _handleRetry() {
    final primaryUrl = widget.page.url.trim().isNotEmpty
        ? widget.page.url
        : (widget.page.directUrl ?? '');
    if (primaryUrl.isNotEmpty) {
      ParserChannel.invalidateDescrambledPath(primaryUrl);
    }
    setState(() {
      _localRetry++;
      _descrambledFuture = null;
    });
    widget.onRetry();
  }

  Widget _buildDescrambledContent({
    required String filePath,
    required int memCacheWidth,
    required bool isWebtoon,
    required double placeholderHeight,
    required ValueListenable<bool>? isScrolling,
    required VoidCallback? onLoaded,
    required String pageCacheKey,
  }) {
    final imageProvider = ResizeImage.resizeIfNeeded(
      memCacheWidth > 0 ? memCacheWidth : null,
      null,
      FileImage(File(filePath)),
    );
    if (isWebtoon) {
      return WebtoonSafeImage(
        key: _webtoonImageKey,
        imageProvider: imageProvider,
        fit: BoxFit.fitWidth,
        width: double.infinity,
        placeholderHeight: placeholderHeight,
        isScrolling: isScrolling,
        onReady: onLoaded,
        onImageSize: (size) {
          if (size.width <= 0 || size.height <= 0) return;
          if (LocalStorage.getPagePixelSize(pageCacheKey) != null) return;
          unawaited(
            LocalStorage.savePagePixelSize(
              pageCacheKey,
              size.width,
              size.height,
            ),
          );
        },
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      onLoaded?.call();
    });
    return Image(
      image: imageProvider,
      fit: BoxFit.contain,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      filterQuality: FilterQuality.low,
    );
  }

  Future<String?> _ensureDescrambledFuture(
    String url,
    String? referer,
    int retryKey,
  ) {
    if (_descrambledFuture == null ||
        _descrambledUrl != url ||
        _descrambledRetryKey != retryKey) {
      _descrambledUrl = url;
      _descrambledRetryKey = retryKey;
      _descrambledFuture = ParserChannel.fetchDescrambledImage(
        url,
        referer: referer,
      );
    }
    return _descrambledFuture!;
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final chapterSlug = widget.chapterSlug;
    final pageIndex = widget.pageIndex;
    final source = widget.source;
    final chapterReferer = widget.chapterReferer;
    final isWebtoon = widget.isWebtoon;
    final retryCount = widget.retryCount + _localRetry;
    final memCacheWidth = widget.memCacheWidth;
    final placeholderHeight = widget.placeholderHeight;
    final isScrolling = widget.isScrolling;
    final onLoaded = widget.onLoaded;
    final onFailed = widget.onFailed;
    final onRetry = _handleRetry;
    final primaryUrl =
        page.url.trim().isNotEmpty ? page.url : (page.directUrl ?? '');
    final pageCacheKey =
        ReaderImagePrefetcher.resolvePrimaryUrl(page) ?? primaryUrl.trim();
    final fallbackUrl = (page.directUrl != null &&
            page.directUrl!.trim().isNotEmpty &&
            page.directUrl!.trim() != primaryUrl.trim())
        ? page.directUrl!.trim()
        : null;
    final extraHeaders =
        (chapterReferer != null && chapterReferer.isNotEmpty)
            ? {'Referer': chapterReferer}
            : null;

    final fit = isWebtoon ? BoxFit.fitWidth : BoxFit.contain;

    final Widget imageWidget;
    if (ParserChannel.hasScrambleParam(primaryUrl)) {
      final cachedPath = ParserChannel.getCachedDescrambledPath(primaryUrl);
      if (cachedPath != null && cachedPath.isNotEmpty) {
        imageWidget = _buildDescrambledContent(
          filePath: cachedPath,
          memCacheWidth: memCacheWidth,
          isWebtoon: isWebtoon,
          placeholderHeight: placeholderHeight,
          isScrolling: isScrolling,
          onLoaded: onLoaded,
          pageCacheKey: pageCacheKey,
        );
      } else {
        final future = _ensureDescrambledFuture(
          primaryUrl,
          chapterReferer,
          retryCount,
        );
        imageWidget = FutureBuilder<String?>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return _PageLoadingPlaceholder(
                pageNumber: page.page,
                percent: null,
                height: isWebtoon ? placeholderHeight : null,
                isScrolling: isScrolling,
              );
            }
            final filePath = snapshot.data;
            if (filePath == null || filePath.isEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                onFailed?.call();
              });
              return ReaderPageError(
                pageNumber: page.page,
                height: isWebtoon ? 280.0 : null,
                onRetry: onRetry,
              );
            }
            return _buildDescrambledContent(
              filePath: filePath,
              memCacheWidth: memCacheWidth,
              isWebtoon: isWebtoon,
              placeholderHeight: placeholderHeight,
              isScrolling: isScrolling,
              onLoaded: onLoaded,
              pageCacheKey: pageCacheKey,
            );
          },
        );
      }
    } else {
      imageWidget = CachedCover(
      key: ValueKey('reader_page_${chapterSlug}_${pageIndex}_$retryCount'),
      imageUrl: primaryUrl,
      fallbackImageUrl: fallbackUrl,
      source: source,
      extraHeaders: extraHeaders,
      fit: fit,
      width: double.infinity,
      height: isWebtoon ? null : double.infinity,
      memCacheWidth: memCacheWidth > 0 ? memCacheWidth : null,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      filterQuality: FilterQuality.low,
      imageBuilder: (context, imageProvider) {
        if (isWebtoon) {
          return WebtoonSafeImage(
            key: _webtoonImageKey,
            imageProvider: imageProvider,
            fit: BoxFit.fitWidth,
            width: double.infinity,
            placeholderHeight: placeholderHeight,
            isScrolling: isScrolling,
            onReady: onLoaded,
            onImageSize: (size) {
              if (!isWebtoon || size.width <= 0 || size.height <= 0) return;
              if (LocalStorage.getPagePixelSize(pageCacheKey) != null) return;
              unawaited(
                LocalStorage.savePagePixelSize(
                  pageCacheKey,
                  size.width,
                  size.height,
                ),
              );
            },
          );
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          onLoaded?.call();
        });
        return Image(
          image: imageProvider,
          fit: BoxFit.contain,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
        );
      },
      progressIndicatorBuilder: (context, url, progress) {
        final pct = progress.progress != null
            ? (progress.progress! * 100).round()
            : null;
        return _PageLoadingPlaceholder(
          pageNumber: page.page,
          percent: pct,
          height: isWebtoon ? placeholderHeight : null,
          isScrolling: isScrolling,
        );
      },
      errorWidget: (context, url, error) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          onFailed?.call();
        });
        return ReaderPageError(
          pageNumber: page.page,
          height: isWebtoon ? 280.0 : null,
          onRetry: onRetry,
        );
      },
    );
    }

    final wrapped = ReaderPageTranslatorWrapper(
      pageUrl: primaryUrl,
      pageKey: '${chapterSlug}_p${page.page}',
      fit: fit,
      child: imageWidget,
    );

    if (isWebtoon) {
      return wrapped;
    }

    return Container(
      color: Colors.black,
      width: double.infinity,
      height: double.infinity,
      child: wrapped,
    );
  }
}

class _PageLoadingPlaceholder extends StatelessWidget {
  final int pageNumber;
  final int? percent;
  final double? height;
  final ValueListenable<bool>? isScrolling;

  const _PageLoadingPlaceholder({
    required this.pageNumber,
    this.percent,
    this.height,
    this.isScrolling,
  });

  @override
  Widget build(BuildContext context) {
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final boxHeight = height;
    final indicatorAreaHeight = (boxHeight != null &&
            boxHeight.isFinite &&
            boxHeight > 0 &&
            boxHeight < viewportHeight)
        ? boxHeight
        : viewportHeight;

    final spinner = SizedBox(
      width: 34,
      height: 34,
      child: CircularProgressIndicator(
        value: percent != null ? percent! / 100.0 : null,
        strokeWidth: 2.8,
        color: Colors.white70,
      ),
    );

    final gatedSpinner = isScrolling == null
        ? spinner
        : ValueListenableBuilder<bool>(
            valueListenable: isScrolling!,
            builder: (context, scrolling, child) => TickerMode(
              enabled: !scrolling,
              child: child!,
            ),
            child: spinner,
          );

    final indicator = RepaintBoundary(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          gatedSpinner,
          const SizedBox(height: 10),
          Text(
            percent != null
                ? 'Memuat hal. $pageNumber... $percent%'
                : 'Memuat hal. $pageNumber...',
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );

    if (boxHeight != null) {
      return Container(
        height: boxHeight,
        width: double.infinity,
        color: const Color(0xFF0E0E0E),
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: indicatorAreaHeight,
            child: Center(child: indicator),
          ),
        ),
      );
    }

    return Container(
      color: Colors.black,
      child: Center(child: indicator),
    );
  }
}
