part of 'manga_reader_screen.dart';

extension _ReaderPageBuilders on _MangaReaderScreenState {
  void _onConnectivityChanged() async {
    if (!mounted) return;
    final isConnected = NetworkService.isConnectedNotifier.value;
    if (isConnected) {
      // Debounce sebentar agar interface jaringan stabil
      await Future.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;

      final hasInternet = await NetworkService.checkConnection();
      if (!mounted || !hasInternet) return;

      _messengerKey.currentState?.hideCurrentSnackBar();

      if (_error != null || _chapterPages == null) {
        _loadChapterPages();
      } else if (_failedPageIndices.isNotEmpty) {
        _retryAllFailedPages();
      }
    }
  }

  void _evictPageCache(String url) {
    if (url.trim().isEmpty) return;
    _prefetchedUrls.remove(url);
    final normalized = CachedCover.normalizeUrl(url);
    if (normalized != null) {
      _prefetchedUrls.remove(normalized);
      CachedNetworkImage.evictFromCache(normalized, cacheManager: MangaCoverCacheManager.instance);
    }
    PageSliceCache.instance.invalidate(url);
    CachedNetworkImage.evictFromCache(url, cacheManager: MangaCoverCacheManager.instance);
    CachedNetworkImage.evictFromCache(url);
    PaintingBinding.instance.imageCache.evict(NetworkImage(url));

    final dimRegex = RegExp(r'-\d+x\d+(?=\.[a-zA-Z0-9]+$)');
    final cleanMaster = url.replaceFirst(dimRegex, '');
    final wsrv = 'https://wsrv.nl/?url=${Uri.encodeComponent(cleanMaster)}&we';
    CachedNetworkImage.evictFromCache(wsrv);
    PaintingBinding.instance.imageCache.evict(NetworkImage(wsrv));
  }

  void _retryPage(MangaPage page, {int? pageIndex}) {
    _evictPageCache(page.url);
    if (page.directUrl != null && page.directUrl!.trim().isNotEmpty) {
      _evictPageCache(page.directUrl!);
    }
    if (pageIndex != null) {
      _loadedPages.remove(pageIndex);
      _failedPageIndices.remove(pageIndex);
      _pageRetryCounters[pageIndex] = (_pageRetryCounters[pageIndex] ?? 0) + 1;
    }
    _globalRetryCounter++;
    _retryTriggerNotifier.value++;
    _update(() {});
  }

  void _retryAllFailedPages() {
    if (_failedPageIndices.isEmpty) return;
    final pages = _chapterPages?.pages;
    for (final idx in _failedPageIndices.toList()) {
      _loadedPages.remove(idx);
      if (pages != null && idx < pages.length) {
        _evictPageCache(pages[idx].url);
        if (pages[idx].directUrl != null && pages[idx].directUrl!.trim().isNotEmpty) {
          _evictPageCache(pages[idx].directUrl!);
        }
      }
      _pageRetryCounters[idx] = (_pageRetryCounters[idx] ?? 0) + 1;
    }
    _failedPageIndices.clear();
    _globalRetryCounter++;
    _retryTriggerNotifier.value++;
    _update(() {});
  }

  // Webtoon page builder — MangaPageView sudah handle layout & scroll-nya
  Widget _buildWebtoonPageImage(MangaPage page, int index) {
    // Estimasi tinggi placeholder = 3x lebar, hanya dipakai sebagai last resort
    // kalau ukuran gambar aslinya belum diketahui.
    final displayWidth = _webtoonDisplayWidth(context);
    final defaultPlaceholderH = displayWidth > 0 ? displayWidth * 3.0 : 1200.0;
    final initialPlaceholderH = _webtoonPlaceholderHeight(index, defaultPlaceholderH);
    _knownPageHeights.putIfAbsent(index, () => initialPlaceholderH);
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;

    // Baca header file-nya di background supaya placeholder bisa memakai rasio
    // asli halaman (mencegah layout shift saat gambar selesai dimuat).
    final pageUrl = _resolvedPageUrl(page);
    if (pageUrl != null) unawaited(_ensurePagePixelSize(pageUrl));

    final pageContent = NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        if (_resumeFollowAnchor && !_isExiting && (index <= _resumePageIndex + 2 || _resumeToEnd)) {
          _lastResumeObservedTop = null;
          _lastResumeAppliedDelta = null;
          _scheduleWebtoonResumeAnchor();
        } else if (!_resumeFollowAnchor &&
            !_applyingResume &&
            !_isLoading &&
            !_isSliderDragging &&
            !_isExiting) {
          _onWebtoonPageResized(index, initialPlaceholderH);
        }
        return false;
      },
      child: SizeChangedLayoutNotifier(
        child: KeyedSubtree(
          key: _pageKeys[index],
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isLandscape ? 720 : double.infinity,
              ),
              child: _WebtoonWindowPage(
                key: ValueKey('wt_win_${_currentChapter.slug}_$index'),
                index: index,
                currentPageListenable: _currentPageNotifier,
                shouldKeepMounted: () => _resumeFollowAnchor || _applyingResume,
                windowRadius: 6,
                builder: (_, knownHeight) => _buildPageImage(
                  page,
                  pageIndex: index,
                  placeholderHeight: _webtoonPlaceholderHeight(
                    index,
                    knownHeight ?? initialPlaceholderH,
                    preferFallbackOverSibling: knownHeight != null && knownHeight > 0,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Saat user masih menggulir, bekukan ticker di dalam halaman (spinner
    // placeholder, animasi fade). Spinner yang berputar terukur ~1.1-1.3 ms per
    // event scroll — biaya terbesar pada momen gambar sedang dimuat. Zona
    // auto-scroll dikecualikan karena user memang menonton prosesnya.
    // Nilai TickerMode dibaca lewat notifier, bukan parameter yang di-capture:
    // widget halaman ini di-cache oleh PageStrip dan tidak dibangun ulang.
    return ValueListenableBuilder<bool>(
      valueListenable: _scrollingNotifier,
      builder: (context, scrolling, child) => TickerMode(
        enabled: !(scrolling && !_autoScrollEnabled),
        child: child!,
      ),
      child: pageContent,
    );
  }

  Widget _buildPageImage(
    MangaPage page, {
    int? pageIndex,
    double placeholderHeight = 700.0,
  }) {
    // Gunakan proxyUrl sebagai URL utama, directUrl sebagai fallback
    // kalau proxyUrl dan semua retry-nya gagal.
    final primaryUrl = (page.url.trim().isNotEmpty) ? page.url : (page.directUrl ?? '');
    final fallbackUrl = (page.directUrl != null &&
            page.directUrl!.trim().isNotEmpty &&
            page.directUrl!.trim() != primaryUrl.trim())
        ? page.directUrl!.trim()
        : null;

    // ValueListenableBuilder memastikan tombol "Coba Lagi" di dalam
    // MangaPageView (PageStrip / PageCarousel) tetap memicu rebuild CachedCover
    // meskipun widget halaman di-cache oleh MangaPageView.
    final imageWidget = ListenableBuilder(
      listenable: _retryTriggerNotifier,
      builder: (context, _) {
        final retry = (_pageRetryCounters[pageIndex] ?? 0) + _globalRetryCounter;
        return _buildLegacyPageImage(
          page,
          pageIndex: pageIndex,
          retryCount: retry,
          fallbackUrl: fallbackUrl,
          placeholderHeight: placeholderHeight,
        );
      },
    );

    return ReaderPageTranslatorWrapper(
      pageUrl: primaryUrl,
      pageKey: '${_currentChapter.slug}_p${pageIndex ?? page.page}',
      fit: BoxFit.fitWidth,
      child: imageWidget,
    );
  }

  Widget _buildLegacyPageImage(
    MangaPage page, {
    int? pageIndex,
    int retryCount = 0,
    String? fallbackUrl,
    double placeholderHeight = 700.0,
  }) {
    final primaryUrl = (page.url.trim().isNotEmpty) ? page.url : (page.directUrl ?? '');
    return CachedCover(
      key: ValueKey('cover_${primaryUrl}_$retryCount'),
      imageUrl: primaryUrl,
      fallbackImageUrl: fallbackUrl,
      source: widget.source,
      extraHeaders: _chapterPages?.referer != null ? {'Referer': _chapterPages!.referer!} : null,
      fit: BoxFit.fitWidth,
      width: double.infinity,
      memCacheWidth: _readerMemCacheWidth(context),
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      filterQuality: FilterQuality.low,
      imageBuilder: (context, imageProvider) {
        if (pageIndex != null) {
          _failedPageIndices.remove(pageIndex);
        }
        return WebtoonSafeImage(
          imageProvider: imageProvider,
          fit: BoxFit.fitWidth,
          width: double.infinity,
          placeholderHeight: placeholderHeight,
          isScrolling: _scrollingNotifier,
          onImageSize: pageIndex != null
              ? (size) => _onPageImageSizeKnown(page, pageIndex, size)
              : null,
          onReady: pageIndex != null ? () {
            if (mounted) _onPageImageLoaded(pageIndex);
          } : null,
        );
      },
      progressIndicatorBuilder: (context, url, progress) {
        final percent = progress.progress != null
            ? (progress.progress! * 100).round()
            : null;
        return _buildPageLoading(
          percent: percent,
          pageIndex: pageIndex,
          placeholderHeight: placeholderHeight,
        );
      },
      errorWidget: (context, url, error) {
        if (pageIndex != null) {
          _failedPageIndices.add(pageIndex);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _resumeFollowAnchor && !_isExiting) {
              _scheduleWebtoonResumeAnchor();
            }
          });
        }
        return _buildPageError(page, pageIndex: pageIndex);
      },
    );
  }

  Widget _buildPageLoading({
    int? percent,
    int? pageIndex,
    double placeholderHeight = 1200.0,
  }) {
    final pageLabel = pageIndex != null ? ' hal. ${pageIndex + 1}' : '';
    // Halaman webtoon bisa sangat tinggi (belasan ribu px). Kalau indikator
    // ditaruh di tengah container setinggi itu, ia berada jauh di luar layar
    // dan pengguna hanya melihat kotak gelap ("hitam") sampai gambar selesai
    // di-decode. Batasi area indikator ke satu layar pertama supaya selalu
    // terlihat selama halaman masih dimuat.
    final double viewportHeight = MediaQuery.sizeOf(context).height;
    final double indicatorAreaHeight =
        (placeholderHeight.isFinite &&
                placeholderHeight > 0 &&
                placeholderHeight < viewportHeight)
            ? placeholderHeight
            : viewportHeight;
    return Container(
      height: placeholderHeight,
      color: const Color(0xFF101010),
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: indicatorAreaHeight,
          child: Center(
            child: RepaintBoundary(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: CircularProgressIndicator(
                      value: percent != null ? percent / 100.0 : null,
                      strokeWidth: 3,
                      color: Colors.white70,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    percent != null ? 'Memuat$pageLabel... $percent%' : 'Memuat$pageLabel...',
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPageError(MangaPage page, {int? pageIndex}) {
    return SizedBox(
      height: 280,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.broken_image_outlined, color: Colors.white38, size: 40),
              const SizedBox(height: 12),
              Text(
                'Gagal memuat hal. ${page.page}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white54, fontSize: 13),
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: () => _retryPage(page, pageIndex: pageIndex),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2E2E2E),
                  foregroundColor: Colors.white70,
                ),
                child: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStandardPageImage(MangaPage page, {int? pageIndex}) {
    final primaryUrl = (page.url.trim().isNotEmpty) ? page.url : (page.directUrl ?? '');
    final fallbackUrl = (page.directUrl != null &&
            page.directUrl!.trim().isNotEmpty &&
            page.directUrl!.trim() != primaryUrl.trim())
        ? page.directUrl!.trim()
        : null;
    final refHeaders = refererFor(primaryUrl, source: widget.source);
    final headers = <String, String>{
      ...refHeaders,
      if (_chapterPages?.referer != null) 'Referer': _chapterPages!.referer!,
    };
    final pageWidget = ValueListenableBuilder<int>(
      valueListenable: _retryTriggerNotifier,
      builder: (context, _, _) {
        final retry = (_pageRetryCounters[pageIndex] ?? 0) + _globalRetryCounter;
        return CachedCover(
          key: ValueKey('std_page_${primaryUrl}_$retry'),
          imageUrl: primaryUrl,
          fallbackImageUrl: fallbackUrl,
          source: widget.source,
          extraHeaders: headers.isNotEmpty ? headers : null,
          fit: BoxFit.contain,
          width: double.infinity,
          height: double.infinity,
          memCacheWidth: _readerMemCacheWidth(context),
          fadeInDuration: Duration.zero,
          fadeOutDuration: Duration.zero,
          filterQuality: FilterQuality.low,
          imageBuilder: (context, imageProvider) {
            if (pageIndex != null) {
              _failedPageIndices.remove(pageIndex);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _onPageImageLoaded(pageIndex);
              });
            }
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
            final percent = progress.progress != null
                ? (progress.progress! * 100).round()
                : null;
            return Center(
              child: RepaintBoundary(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: CircularProgressIndicator(
                        value: percent != null ? percent / 100.0 : null,
                        strokeWidth: 3,
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      percent != null ? '$percent%' : 'Memuat...',
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
          errorWidget: (context, url, error) {
            if (pageIndex != null) {
              _failedPageIndices.add(pageIndex);
            }
            return _buildPageError(page, pageIndex: pageIndex);
          },
        );
      },
    );

    return ReaderPageTranslatorWrapper(
      pageUrl: page.url,
      pageKey: '${_currentChapter.slug}_p${pageIndex ?? page.page}',
      fit: BoxFit.contain,
      child: pageWidget,
    );
  }
}
