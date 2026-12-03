part of 'manga_reader_screen.dart';

extension ReaderScrollMethods on _MangaReaderScreenState {
  bool _computeWebtoonIsAtEnd({double? scrollOffset}) {
    if (!_scrollController.hasClients ||
        !_scrollController.position.hasContentDimensions) {
      return false;
    }
    final pos = _scrollController.position;
    final offset = scrollOffset ?? pos.pixels;
    final maxExtent = pos.maxScrollExtent;
    final extentAfter = pos.extentAfter;
    return maxExtent > 100 &&
        offset > 50 &&
        (offset >= maxExtent - 40 || extentAfter <= 40);
  }

  // Accurate webtoon scroll tracking using cumulative page heights
  void _onWebtoonScroll() {
    if (_chapterPages == null || _chapterPages!.pages.isEmpty) return;
    if (_isSliderDragging) return;
    if (_webtoonJumpTargetIndex != null) return;
    if (_applyingResume) return;
    if (_resumeToEnd) return;
    if (_resumePending) return;

    final offset = _scrollController.offset;

    // Early exit kalau offset belum berubah (dipanggil ulang karena listener),
    // kecuali posisi sudah di puncak (<= 10px) sementara _currentPageIndex belum 0.
    if ((offset - _lastKnownScrollOffset).abs() < 0.5 &&
        _currentPageIndex > 0 &&
        offset > 10) {
      return;
    }

    // Track scroll direction untuk repinPage guard
    if ((offset - _lastKnownScrollOffset).abs() > 1.0) {
      _webtoonScrollDirection = offset > _lastKnownScrollOffset ? 1.0 : -1.0;
    }

    _lastKnownScrollOffset = offset;
    final pages = _chapterPages!.pages;

    // Jangan panggil _hideControls di sini — ini dipanggil setiap pixel scroll
    // dan menyebabkan setState → rebuild. Sudah ditangani di ScrollStartNotification.

    final isAtEnd = _computeWebtoonIsAtEnd(scrollOffset: offset);
    _isAtEndKnown = isAtEnd;

    int newIndex;
    if (offset <= 10) {
      newIndex = 0;
    } else if (isAtEnd) {
      newIndex = pages.length - 1;
    } else {
      // O(log n) binary search pakai cumulative heights — tidak ada RenderBox traversal.
      newIndex = _pageIndexForOffset(offset, pages.length);

      // Sanity check: kalau banyak halaman di depan posisi saat ini yang belum
      // terukur tingginya (masih pakai estimasi), hasil binary search bisa jauh
      // meleset. Batasi lompatan maksimal agar infobar tidak loncat tidak wajar.
      // Halaman dianggap "terukur" kalau sudah ada di _pageHeights.
      // Batas lompatan: maju max 3 halaman per scroll event kalau ada halaman
      // di antara currentIndex dan newIndex yang belum terukur.
      if (newIndex > _currentPageIndex + 3) {
        final hasUnmeasuredBetween = Iterable.generate(
          newIndex - _currentPageIndex,
          (i) => _currentPageIndex + 1 + i,
        ).any((i) => !_pageHeights.containsKey(i));
        if (hasUnmeasuredBetween) {
          // Clamp ke halaman terukur terakhir yang bisa kita yakini
          int safeLast = _currentPageIndex;
          for (int i = _currentPageIndex + 1; i <= newIndex; i++) {
            if (_pageHeights.containsKey(i)) {
              safeLast = i;
            } else {
              break;
            }
          }
          newIndex = safeLast;
        }
      }
    }

    final pageIndexChanged = newIndex != _currentPageIndex;
    if (pageIndexChanged) {
      _currentPageIndex = newIndex;
      _currentPageNotifier.value = newIndex;
      _scheduleSaveProgress();
    }
  }

  void _onPageHeightMeasured(int index, double height) {
    if (height <= 0) return;

    // Simpan tinggi lama sebelum update untuk repinPage delta.
    final oldHeight = _pageMetrics.hasActualHeight(index)
        ? _pageMetrics.heightFor(index)
        : null;

    // Delegasikan ke PageMetricsCache — ini yang menentukan apakah nilai berubah
    // dan apakah cumulative perlu di-rebuild.
    final changed = _pageMetrics.recordActualHeight(index, height);

    if (!changed) {
      // Nilai sama, tidak ada yang perlu diubah — tapi resume mungkin sedang
      // menunggu halaman ini terukur.
      if (_resumePending) _tryApplyWebtoonResume();
      return;
    }

    // Kotatsu Redo repinPage: saat gambar halaman selesai decode (placeholder →
    // gambar asli), jika halaman itu ada di ATAS viewport, koreksi scroll offset
    // sebesar delta tinggi agar posisi baca tidak melompat.
    if (oldHeight != null &&
        !_repinnedPages.contains(index) &&
        _webtoonScrollDirection > 0 &&
        !_resumePending &&
        !_applyingResume &&
        !_isSliderDragging &&
        !_isUserDragging &&
        _webtoonJumpTargetIndex == null &&
        _scrollController.hasClients &&
        _scrollController.position.hasContentDimensions &&
        _scrollController.offset > 50.0) {
      // getCumulative() akan rebuild karena recordActualHeight sudah null-out cache.
      final cum = _pageMetrics.getCumulative();
      final pageTop = index < cum.length ? cum[index] : 0.0;
      final currentOffset = _scrollController.offset;
      // Hanya koreksi jika halaman ini SEPENUHNYA di atas viewport top.
      if (pageTop + height <= currentOffset) {
        final delta = height - oldHeight;
        if (delta.abs() > 0.5) {
          final maxExtent = _scrollController.position.maxScrollExtent;
          final newOffset = (currentOffset + delta).clamp(0.0, maxExtent);
          // correctBy tidak mem-break fling yang sedang berjalan.
          _scrollController.position.correctBy(newOffset - currentOffset);
          _lastKnownScrollOffset = _scrollController.offset;
        }
      }
    }

    // Tandai halaman ini sudah di-repin agar tidak diproses lagi saat scroll balik.
    _repinnedPages.add(index);

    // Update fallback height dari rata-rata actual heights yang valid.
    final measuredCount = _pageMetrics.measuredCount;
    if (measuredCount > 0) {
      final cum = _pageMetrics.getCumulative();
      final total = cum.isNotEmpty ? cum.last : 0.0;
      if (total > 0) _pageMetrics.updateFallback(total / measuredCount);
    }

    if (_resumePending) {
      _tryApplyWebtoonResume();
    }
    _followResumeAnchor();
    if (_webtoonJumpTargetIndex != null && index <= _webtoonJumpTargetIndex!) {
      _followJumpAnchor();
    }

    // Re-evaluate current page index when page heights settle after scrolling stops
    if (!_resumePending &&
        !_applyingResume &&
        !_resumeToEnd &&
        !_isSliderDragging &&
        _webtoonJumpTargetIndex == null &&
        _scrollController.hasClients &&
        _scrollController.position.hasContentDimensions &&
        _chapterPages != null &&
        _chapterPages!.pages.isNotEmpty) {
      final pages = _chapterPages!.pages;
      final offset = _scrollController.offset;
      final isAtEnd = _computeWebtoonIsAtEnd(scrollOffset: offset);
      _isAtEndKnown = isAtEnd;
      final newIndex = offset <= 10
          ? 0
          : (isAtEnd ? pages.length - 1 : _pageIndexForOffset(offset, pages.length));
      if (newIndex != _currentPageIndex) {
        _currentPageIndex = newIndex;
        _currentPageNotifier.value = newIndex;
        _scheduleSaveProgress();
      }
    }
  }

  void _onPageImageLoaded(int index) {
    if (_loadedPages.add(index)) {
      _prefetchNextPages(index + 1);
      if (_resumePending) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _tryApplyWebtoonResume();
        });
      }
      if (_webtoonJumpTargetIndex != null && index <= _webtoonJumpTargetIndex!) {
        _followJumpAnchor();
      }
    }
  }

  /// Kotatsu-style: Download semua halaman chapter ke disk cache segera setelah
  /// chapter dimuat. Dengan concurrency 4 — cukup agresif tanpa blok UI thread.
  /// Halaman yang sudah di-cache dilewati otomatis oleh CacheManager.
  Future<void> _prefetchAllPages() async {
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) return;

    const concurrency = 4;
    final referer = _chapterPages?.referer;

    // Bagi halaman ke batch berukuran [concurrency]
    for (int i = 0; i < pages.length; i += concurrency) {
      if (!mounted || _isExiting) return;
      final batch = pages.skip(i).take(concurrency).toList();
      await Future.wait(batch.map((page) async {
        if (!mounted || _isExiting) return;
        final url = page.url.trim();
        if (url.isEmpty) return;
        try {
          // Gunakan MangaCoverCacheManager yang sama dengan CachedCover agar
          // saat widget di-build, gambar langsung ambil dari disk cache.
          final headers = {
            ...refererFor(url, source: widget.source),
            if (referer != null && referer.isNotEmpty) 'Referer': referer,
          };
          await MangaCoverCacheManager.instance.downloadFile(
            url,
            authHeaders: headers,
          );
        } catch (_) {
          // Abaikan error prefetch — widget akan handle error sendiri saat di-build
        }
      }));
    }
  }

  /// Binary-search the cumulative heights array to find which page contains
  /// [scrollOffset]. O(log n) — akurat untuk scroll ke atas maupun ke bawah.
  int _pageIndexForOffset(double scrollOffset, int pageCount) {
    if (pageCount <= 0) return 0;
    _pageMetrics.setPageCount(pageCount);
    final pos = _pageMetrics.positionFromOffset(scrollOffset);
    return pos.pageIndex.clamp(0, pageCount - 1);
  }

  /// Downloads and slices the next couple of pages in the background (the same
  /// anticipation Kotatsu's reader does), so scrolling rarely lands on a page
  /// that is still loading.
  void _prefetchNextPages(int start) {
    const lookahead = 5;
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) return;
    final referer = _chapterPages?.referer;
    final end = (start + lookahead).clamp(0, pages.length);
    for (var i = start; i < end; i++) {
      final page = pages[i];
      final url = page.url.trim();
      if (url.isEmpty) return;
      // Prefetch ke disk cache agar widget langsung pakai tanpa download ulang
      Future.microtask(() async {
        try {
          final headers = {
            ...refererFor(url, source: widget.source),
            if (referer != null && referer.isNotEmpty) 'Referer': referer,
          };
          await MangaCoverCacheManager.instance.downloadFile(url, authHeaders: headers);
        } catch (_) {}
      });
    }
  }

  void _precacheSurroundingPages(int currentIndex) {
    if (!mounted) return;
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) return;

    final targets = [
      currentIndex + 1,
      currentIndex - 1,
    ];

    for (final idx in targets) {
      if (idx >= 0 && idx < pages.length) {
        final url = pages[idx].url;
        if (url.trim().isNotEmpty) {
          final refHeaders = refererFor(url, source: widget.source);
          final headers = <String, String>{
            ...refHeaders,
            if (_chapterPages?.referer != null) 'Referer': _chapterPages!.referer!,
          };
          final provider = CachedNetworkImageProvider(
            url,
            headers: headers,
          );
          precacheImage(provider, context);
        }
      }
    }
  }

  double _currentScrollOffset() {
    if (_readerMode != ReaderMode.webtoon) {
      return 0;
    }
    try {
      if (_scrollController.hasClients && _scrollController.position.hasPixels) {
        _lastKnownScrollOffset = _scrollController.offset;
        return _scrollController.offset;
      }
    } catch (_) {}
    return _lastKnownScrollOffset;
  }

  void _scheduleSaveProgress() {
    if (_resumePending || _applyingResume) return;
    _progressSaveDebounce?.cancel();
    _progressSaveDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted && !_resumePending && !_applyingResume) _saveProgress();
    });
  }

  /// Fraction of the target page that was already read when the position was
  /// saved.
  ///
  /// Prefers the stored ratio. Older history entries were saved before that
  /// field existed, so fall back to `savedOffset / savedPageHeight` — the
  /// saved height is what the offset was measured against at save time.
  double? _computeResumeRatio(int pageIndex) {
    final ratio = widget.initialPageOffsetRatio;
    if (ratio != null && ratio > 0) {
      return ratio.clamp(0.0, 1.0);
    }
    // Gunakan savedHeight dari initialPageHeights (yang kini sudah di-import sebagai estimasi)
    // atau dari pageMetrics jika sudah ada actual height.
    final savedHeight = widget.initialPageHeights?[pageIndex] ??
        (_pageMetrics.hasActualHeight(pageIndex) ? _pageMetrics.heightFor(pageIndex) : null);
    if (savedHeight != null && savedHeight > 0 && _resumePageOffset > 0) {
      return (_resumePageOffset / savedHeight).clamp(0.0, 1.0);
    }
    if (pageIndex == 0 && savedHeight != null && savedHeight > 0 && widget.initialScrollOffset > 0) {
      return (widget.initialScrollOffset / savedHeight).clamp(0.0, 1.0);
    }
    return null;
  }

  double _resumeTargetOffset() {
    final totalPages = _chapterPages?.pages.length ?? 0;
    if (totalPages > 0) {
      _pageMetrics.setPageCount(totalPages);
    }
    // Jika target page memiliki tinggi yang diketahui dan ratio tersimpan, sinkronkan offset
    // ke tinggi AKTUAL halaman di layar saat ini.
    if (_pageMetrics.hasActualHeight(_resumePageIndex)) {
      final pageH = _pageMetrics.heightFor(_resumePageIndex);
      final ratio = _resumeRatio;
      if (pageH > 0 && ratio != null && ratio > 0) {
        _resumePageOffset = pageH * ratio;
      }
    }
    return _offsetForPage(_resumePageIndex) + _resumePageOffset;
  }

  void _jumpToResumeOffset(double offset) {
    if (!_scrollController.hasClients || offset <= 0) return;
    _applyingResume = true;
    _scrollController.jumpTo(offset);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _applyingResume = false;
    });
  }

  /// Scrolls so the saved position *inside* the resume page is at the top of
  /// the viewport.
  ///
  /// The in-page offset is recomputed from the page's real height, so neither
  /// estimated heights nor pages that are still growing around it can pull the
  /// reading position back to the start of the page. Returns the applied scroll
  /// offset, or `null` while the page is not laid out yet.
  double? _applyResumeAnchor() {
    if (!_scrollController.hasClients) return null;

    final hasContentDims = _scrollController.position.hasContentDimensions;
    final maxExtent = hasContentDims ? _scrollController.position.maxScrollExtent : 0.0;

    if (maxExtent <= 0 && _resumePageIndex > 0 && !hasContentDims) return null;

    final ratio = _resumeRatio;
    final totalPages = _chapterPages?.pages.length ?? 0;

    // Prioritas 1: gunakan PageMetricsCache (lebih akurat, cache-aware)
    if (totalPages > 0 && _pageMetrics.measuredCount > 0) {
      _pageMetrics.setPageCount(totalPages);
      final cum = _pageMetrics.getCumulative();
      final pageTopIdx = _resumePageIndex.clamp(0, totalPages);
      final pageTop = pageTopIdx < cum.length ? cum[pageTopIdx] : 0.0;

      // Hitung offset dalam halaman berdasarkan ratio menggunakan tinggi AKTUAL.
      final pageH = _pageMetrics.hasActualHeight(_resumePageIndex)
          ? _pageMetrics.heightFor(_resumePageIndex)
          : null;
      if (pageH != null && pageH > 0 && ratio != null && ratio > 0) {
        _resumePageOffset = pageH * ratio;
      }

      final clampMax = maxExtent > 0 ? maxExtent : double.maxFinite;
      final anchor = (pageTop + _resumePageOffset).clamp(0.0, clampMax);
      _jumpToResumeOffset(anchor);
      return anchor;
    }

    // Prioritas 2: RenderBox fallback kalau pageMetrics belum ada
    final box = _pageKeys[_resumePageIndex]?.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || box.size.height <= 0) return null;

    final pageH = box.size.height;
    if (pageH > 0 && ratio != null && ratio > 0) {
      _resumePageOffset = pageH * ratio;
    }

    double offsetFromTop = 0.0;
    for (int i = 0; i < _resumePageIndex; i++) {
      offsetFromTop += _pageMetrics.heightFor(i);
    }
    final clampMax = maxExtent > 0 ? maxExtent : double.maxFinite;
    final anchor = (offsetFromTop + _resumePageOffset).clamp(0.0, clampMax);
    _jumpToResumeOffset(anchor);
    return anchor;
  }

  void _scheduleResumeFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _resumePending) _tryApplyWebtoonResume();
    });
  }

  void _tryApplyWebtoonResume() {
    if (!_resumePending || !mounted) return;
    if (!_scrollController.hasClients || _chapterPages == null) {
      _scheduleResumeFrame();
      return;
    }

    final lastIndex = _chapterPages!.pages.length - 1;
    if (lastIndex <= 0) {
      _resumePending = false;
      _resumeToEnd = false;
      _resumeFrameTries = 0;
      _resumeStableFrames = 0;
      _saveProgress();
      return;
    }
    _resumePageIndex = _resumePageIndex.clamp(0, lastIndex);

    if (_resumeToEnd) {
      // Jangan melawan jari — batalkan segera kalau user mulai menyentuh
      if (_isUserDragging) {
        _resumeToEnd = false;
        _resumePending = false;
        return;
      }

      // Kunci info bar & slider di halaman terakhir selama proses scroll-to-end
      _currentPageIndex = lastIndex;
      _currentPageNotifier.value = lastIndex;
      if (_scrollController.hasClients) {
        final pos = _scrollController.position;
        // Jangan jumpTo kalau sudah di ujung (dalam 1px) — menghindari goIdle()
        // yang membunuh fling yang sedang berjalan
        if (pos.hasContentDimensions && pos.maxScrollExtent > 0 &&
            (pos.maxScrollExtent - pos.pixels).abs() > 1.0) {
          _scrollController.jumpTo(pos.maxScrollExtent);
          _lastKnownScrollOffset = pos.maxScrollExtent;
        }
      }
      _resumeFrameTries++;
      // Anggap halaman target loaded jika gagal dimuat (gambar iklan/error)
      // agar loop tidak terjebak selamanya menunggu halaman yang tidak bisa dimuat
      final isTargetLoaded = _loadedPages.contains(_resumePageIndex) ||
          _failedPageIndices.contains(_resumePageIndex);
      final hasContentDims = _scrollController.hasClients && _scrollController.position.hasContentDimensions;
      final atEnd = hasContentDims && _scrollController.position.extentAfter <= 4.0;

      if (atEnd && isTargetLoaded) {
        _resumeStableFrames++;
      } else {
        _resumeStableFrames = 0;
      }

      // 300 → 90 frame (~1.5 detik pada 60fps) agar tidak terjebak terlalu lama
      if (_resumeStableFrames < 4 && _resumeFrameTries < 90) {
        _scheduleResumeFrame();
        return;
      }

      _resumeToEnd = false;
      _resumeFrameTries = 0;
      _resumeStableFrames = 0;
      _resumePending = false;
      _isAtEndKnown = true;
      // Pastikan tetap di halaman terakhir setelah selesai
      _currentPageIndex = lastIndex;
      _currentPageNotifier.value = lastIndex;
      _onWebtoonScroll();
      return;
    }

    final anchor = _applyResumeAnchor();
    if (anchor == null) {
      // The page is not laid out yet: land near it using the stored heights so
      // the list is forced to build it, then anchor precisely on later frames.
      //
      // Urutan prioritas fallback:
      // 1. _resumeTargetOffset() — dihitung dari tinggi aktual + ratio, akurat.
      // 2. widget.initialScrollOffset — hanya jika tidak ada pageHeights sama sekali
      //    dan offset tersimpan > 10px. JANGAN pakai ini jika ada ratio tersimpan
      //    karena offset dari sesi lama bisa berasal dari ukuran layar yang berbeda.
      final hasRatio = (_resumeRatio ?? 0) > 0;
      final hasPageHeights = _pageHeights.isNotEmpty;
      final canUseInitialOffset = widget.initialScrollOffset > 10.0 &&
          !hasRatio &&
          !hasPageHeights;
      final targetJump = canUseInitialOffset
          ? widget.initialScrollOffset
          : _resumeTargetOffset();
      _jumpToResumeOffset(targetJump);
    }

    _resumeFrameTries++;
    final isTargetLoaded = _loadedPages.contains(_resumePageIndex) ||
        _failedPageIndices.contains(_resumePageIndex);
    final atAnchor = anchor != null &&
        _scrollController.hasClients &&
        (_scrollController.offset - anchor).abs() <= 1;
    final ready = anchor != null && isTargetLoaded && atAnchor;
    _resumeStableFrames = ready ? _resumeStableFrames + 1 : 0;

    // Keep anchoring while the pages around the target settle to their real
    // heights; a late-loading page above the target would otherwise push the
    // viewport away from the saved position. Hard-cap at 300 frames (~5s) so
    // _resumePending can never stay stuck if a page fails or stalls.
    if (_resumeStableFrames < 6 && _resumeFrameTries < 300) {
      _scheduleResumeFrame();
      return;
    }

    _resumeFrameTries = 0;
    _resumeStableFrames = 0;
    _resumeSettleTimer?.cancel();
    _resumeSettleTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || !_resumePending) return;
      _resumePending = false;
      // Neighbouring pages may still finish measuring after the jump; follow
      // the anchor for a short while so the position does not drift.
      _resumeFollowAnchor = true;
      _resumeFollowTimer?.cancel();
      _resumeFollowTimer = Timer(const Duration(seconds: 15), () {
        _resumeFollowAnchor = false;
      });
      _onWebtoonScroll();
    });
  }

  void _followResumeAnchor() {
    if (!_resumeFollowAnchor || !mounted || _resumeAnchorScheduled) return;
    if (_isUserDragging || _isSliderDragging || _webtoonJumpTargetIndex != null) {
      _resumeFollowAnchor = false;
      _resumeFollowTimer?.cancel();
      return;
    }
    _resumeAnchorScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _resumeAnchorScheduled = false;
      if (!mounted || !_resumeFollowAnchor) return;
      if (_isUserDragging || _isSliderDragging || _webtoonJumpTargetIndex != null) {
        _resumeFollowAnchor = false;
        _resumeFollowTimer?.cancel();
        return;
      }
      if (!_scrollController.hasClients) return;
      // Never fight the user.
      if (_scrollController.position.isScrollingNotifier.value) return;
      _applyResumeAnchor();
      // Kalau masih ada halaman di atas target yang belum diketahui heightnya,
      // reset timer agar jendela koreksi tetap terbuka sampai semua halaman settled.
      final pagesAbove = _resumePageIndex;
      if (pagesAbove > 0) {
        final missingAbove = List.generate(pagesAbove, (i) => i)
            .any((i) => !_pageHeights.containsKey(i));
        if (missingAbove) {
          _resumeFollowTimer?.cancel();
          _resumeFollowTimer = Timer(const Duration(seconds: 15), () {
            _resumeFollowAnchor = false;
          });
        }
      }
    });
  }

  void _tryApplyPagedResume() {
    if (!_resumePending || !mounted) return;
    if (_pageController.hasClients) {
      if (_isDualPageActive) {
        final spreads = _currentSpreads;
        final spreadIdx = _spreadIndexForPage(_resumePageIndex, spreads);
        _pageController.jumpToPage(spreadIdx);
      } else {
        _pageController.jumpToPage(_resumePageIndex);
      }
      _resumePending = false;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tryApplyPagedResume();
      });
    }
  }

  double _offsetForPage(int index) {
    if (index <= 0) return 0.0;
    final totalPages = _chapterPages?.pages.length ?? 0;
    if (totalPages > 0) {
      _pageMetrics.setPageCount(totalPages);
      final cum = _pageMetrics.getCumulative();
      return cum[index.clamp(0, totalPages)];
    }
    // Fallback jika belum ada halaman
    double offset = 0.0;
    for (int i = 0; i < index; i++) {
      offset += _pageMetrics.heightFor(i);
    }
    return offset;
  }

  double? _applyJumpAnchor(int targetIndex) {
    if (!_scrollController.hasClients) return null;

    final totalPages = _chapterPages?.pages.length ?? 0;
    if (totalPages > 0 && _pageMetrics.measuredCount > 0) {
      _pageMetrics.setPageCount(totalPages);
      // Gunakan ReaderPosition untuk navigasi yang konsisten dengan sistem posisi.
      final position = ReaderPosition(pageIndex: targetIndex);
      final targetOffset = _pageMetrics.offsetFromPosition(position);

      final maxExtent = _scrollController.position.hasContentDimensions
          ? _scrollController.position.maxScrollExtent
          : double.infinity;
      final clamped = (maxExtent.isFinite && maxExtent > 0)
          ? targetOffset.clamp(0.0, maxExtent)
          : targetOffset.clamp(0.0, double.maxFinite);

      if ((_scrollController.offset - clamped).abs() > 0.5) {
        _scrollController.jumpTo(clamped);
        _lastKnownScrollOffset = clamped;
      }
      _isAtEndKnown = targetIndex == 0 ? false : _computeWebtoonIsAtEnd();
      _currentPageIndex = targetIndex;
      _currentPageNotifier.value = targetIndex;
      return clamped;
    }

    // Fallback: RenderBox
    final ctx = _pageKeys[targetIndex]?.currentContext;
    if (ctx == null) return null;
    final box = ctx.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached || box.size.height <= 0) {
      return null;
    }
    final maxExtent = _scrollController.position.hasContentDimensions
        ? _scrollController.position.maxScrollExtent
        : double.infinity;
    if (maxExtent <= 0 && targetIndex > 0) return null;

    double offsetFromTop = 0.0;
    for (int i = 0; i < targetIndex; i++) {
      offsetFromTop += _pageMetrics.heightFor(i);
    }
    final targetOffset = (maxExtent > 0 && maxExtent.isFinite)
        ? offsetFromTop.clamp(0.0, maxExtent)
        : offsetFromTop;

    if ((_scrollController.offset - targetOffset).abs() > 0.5) {
      _scrollController.jumpTo(targetOffset);
      _lastKnownScrollOffset = targetOffset;
    }
    _isAtEndKnown = targetIndex == 0 ? false : _computeWebtoonIsAtEnd();
    _currentPageIndex = targetIndex;
    _currentPageNotifier.value = targetIndex;
    return targetOffset;
  }

  void _followJumpAnchor() {
    final targetIndex = _webtoonJumpTargetIndex;
    if (targetIndex == null || !mounted || _jumpAnchorScheduled) return;
    if (!_scrollController.hasClients) return;
    if (_isUserDragging || _scrollController.position.isScrollingNotifier.value) return;

    _jumpAnchorScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpAnchorScheduled = false;
      if (!mounted || _webtoonJumpTargetIndex != targetIndex) return;
      if (!_scrollController.hasClients) return;
      if (_isUserDragging || _scrollController.position.isScrollingNotifier.value) return;
      _applyJumpAnchor(targetIndex);
    });
  }

  void _stepScrollToWebtoonPage(int targetIndex, int attempt) {
    if (!mounted || _webtoonJumpTargetIndex != targetIndex) return;
    if (!_scrollController.hasClients) return;

    final clamped = _applyJumpAnchor(targetIndex);

    if (clamped != null) {
      final currentOffset = _scrollController.offset;
      final offsetDiff = (currentOffset - clamped).abs();
      final isPositionStable = offsetDiff <= 2.0;

      if (isPositionStable) {
        _jumpStableFrames++;
      } else {
        _jumpStableFrames = 0;
      }

      // Konverge lebih cepat: 2 frame stabil atau 10 attempt cukup untuk
      // slider jump (akurasi dari cumulative heights, tidak perlu banyak retry)
      if (_jumpStableFrames >= 2 || attempt >= 10) {
        _jumpStableFrames = 0;
        _webtoonJumpFollowTimer?.cancel();
        _webtoonJumpFollowTimer = Timer(const Duration(milliseconds: 150), () {
          if (mounted && _webtoonJumpTargetIndex == targetIndex) {
            _webtoonJumpTargetIndex = null;
            _isSliderDragging = false;
            _isAtEndKnown = targetIndex == 0 ? false : _computeWebtoonIsAtEnd();
            _saveProgress();
          }
        });
        return;
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _webtoonJumpTargetIndex == targetIndex) {
          _stepScrollToWebtoonPage(targetIndex, attempt + 1);
        }
      });
      return;
    }

    if (attempt >= 10) {
      _webtoonJumpTargetIndex = null;
      _isSliderDragging = false; // fallback: pastikan slider unlock jika jump timeout
      _isAtEndKnown = targetIndex == 0 ? false : _computeWebtoonIsAtEnd();
      _onWebtoonScroll();
      return;
    }

    final targetOffset = _offsetForPage(targetIndex);
    _scrollController.jumpTo(targetOffset);
    _lastKnownScrollOffset = targetOffset;
    _isAtEndKnown = targetIndex == 0 ? false : _computeWebtoonIsAtEnd();
    _currentPageIndex = targetIndex;
    _currentPageNotifier.value = targetIndex;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _webtoonJumpTargetIndex == targetIndex) {
        _stepScrollToWebtoonPage(targetIndex, attempt + 1);
      }
    });
  }

  bool _handleWebtoonScrollNotification(ScrollNotification notification) {
    // Saat slider sedang di-drag, abaikan semua scroll notification dari
    // programmatic jumpTo (live preview) agar pull gesture tidak terpicu.
    if (_isSliderDragging &&
        notification is! ScrollEndNotification &&
        notification is! UserScrollNotification) {
      return false;
    }

    if (notification is ScrollStartNotification) {
      // Sembunyikan controls sekali saat scroll dimulai — JANGAN di _onWebtoonScroll
      // karena itu dipanggil setiap pixel dan menyebabkan setState per pixel.
      if (_showControls && !_isSliderDragging && _webtoonJumpTargetIndex == null &&
          !_showAutoScrollPanel && !_applyingResume) {
        _hideControls();
      } else if (!_showControls) {
        _hideStatusBarNow();
      }
      if (notification.dragDetails != null) {
        _isUserDragging = true;
        _isSliderDragging = false;
        _targetScrollOffset = null;
        _targetPageIndex = null;
        _resumeFollowAnchor = false;
        _resumeFollowTimer?.cancel();
        _webtoonJumpTargetIndex = null;
        _webtoonJumpTimer?.cancel();
        _webtoonJumpFollowTimer?.cancel();
        _resumeToEnd = false;
        if (_resumePending) {
          _resumePending = false;
          _resumeSettleTimer?.cancel();
        }
      }
    }

    if (!_pullGestureEnabled || _isWebtoonZoomedNotifier.value) return false;

    if (notification is ScrollUpdateNotification) {
      _lastKnownScrollOffset = notification.metrics.pixels;
      final maxExtent = notification.metrics.maxScrollExtent;
      _isAtEndKnown = maxExtent > 100 &&
          notification.metrics.pixels > 50 &&
          (notification.metrics.pixels >= maxExtent - 40 ||
              notification.metrics.extentAfter <= 40);
      if (_isUserDragging && !_isLoading && !_isChangingChapter) {
        final metrics = notification.metrics;
        final pixels = metrics.pixels;
        final maxExtent = metrics.maxScrollExtent;

        if (pixels < 0) {
          final overscroll = -pixels;
          final progress = (overscroll / _MangaReaderScreenState._pullThreshold).clamp(0.0, 1.2);
          _pullTopNotifier.value = progress;
          _pullBottomNotifier.value = 0.0;
          if (progress >= 1.0 && !_isHapticTriggeredTop) {
            HapticFeedback.lightImpact();
            _isHapticTriggeredTop = true;
          } else if (progress < 1.0) {
            _isHapticTriggeredTop = false;
          }
        } else if (maxExtent > 0 && pixels > maxExtent) {
          final overscroll = pixels - maxExtent;
          final progress = (overscroll / _MangaReaderScreenState._pullThreshold).clamp(0.0, 1.2);
          _pullBottomNotifier.value = progress;
          _pullTopNotifier.value = 0.0;
          if (progress >= 1.0 && !_isHapticTriggeredBottom) {
            HapticFeedback.lightImpact();
            _isHapticTriggeredBottom = true;
          } else if (progress < 1.0) {
            _isHapticTriggeredBottom = false;
          }
        } else if (pixels > 0 && maxExtent > 0 && pixels < maxExtent) {
          // Hanya reset saat posisi scroll benar-benar berada di dalam konten (bukan di batas ujung atas/bawah)
          _accumulatedOverscrollTop = 0.0;
          _accumulatedOverscrollBottom = 0.0;
          if (_pullTopNotifier.value != 0.0) _pullTopNotifier.value = 0.0;
          if (_pullBottomNotifier.value != 0.0) _pullBottomNotifier.value = 0.0;
          _isHapticTriggeredTop = false;
          _isHapticTriggeredBottom = false;
        }
      }
    } else if (notification is OverscrollNotification) {
      if (_isUserDragging && !_isLoading && !_isChangingChapter) {
        if (notification.overscroll < 0) {
          _accumulatedOverscrollTop += -notification.overscroll;
          final progress = (_accumulatedOverscrollTop / _MangaReaderScreenState._pullThreshold).clamp(0.0, 1.2);
          _pullTopNotifier.value = progress;
          _pullBottomNotifier.value = 0.0;
          if (progress >= 1.0 && !_isHapticTriggeredTop) {
            HapticFeedback.lightImpact();
            _isHapticTriggeredTop = true;
          } else if (progress < 1.0) {
            _isHapticTriggeredTop = false;
          }
        } else if (notification.overscroll > 0) {
          _accumulatedOverscrollBottom += notification.overscroll;
          final progress = (_accumulatedOverscrollBottom / _MangaReaderScreenState._pullThreshold).clamp(0.0, 1.2);
          _pullBottomNotifier.value = progress;
          _pullTopNotifier.value = 0.0;
          if (progress >= 1.0 && !_isHapticTriggeredBottom) {
            HapticFeedback.lightImpact();
            _isHapticTriggeredBottom = true;
          } else if (progress < 1.0) {
            _isHapticTriggeredBottom = false;
          }
        }
      }
    } else if (notification is ScrollEndNotification) {
      // Jangan trigger pull release saat slider sedang di-drag —
      // programmatic jumpTo dari onChanged emits ScrollEndNotification
      // yang salah diinterpretasi sebagai user release di ujung list.
      if (!_isUserDragging && !_isSliderDragging) {
        _handlePullRelease();
      }
    }
    return false;
  }

  void _handlePullRelease() {
    final topProg = _pullTopNotifier.value;
    final bottomProg = _pullBottomNotifier.value;

    _resetPullState();

    if (!_isLoading && !_isChangingChapter) {
      if (topProg >= 1.0) {
        if (_hasPreviousChapter) {
          HapticFeedback.mediumImpact();
          _isChangingChapter = true;
          _goToPreviousChapter(startAtEnd: true);
        }
      } else if (bottomProg >= 1.0) {
        if (_hasNextChapter) {
          HapticFeedback.mediumImpact();
          _isChangingChapter = true;
          _goToNextChapter();
        }
      }
    }
  }

  void _resetPullState() {
    _accumulatedOverscrollTop = 0.0;
    _accumulatedOverscrollBottom = 0.0;
    _isHapticTriggeredTop = false;
    _isHapticTriggeredBottom = false;
    if (_pullTopNotifier.value != 0.0) _pullTopNotifier.value = 0.0;
    if (_pullBottomNotifier.value != 0.0) _pullBottomNotifier.value = 0.0;
  }
}
