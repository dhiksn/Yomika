part of 'manga_reader_screen.dart';

extension ReaderChapterMethods on _MangaReaderScreenState {
  bool _isHashOrInvalidChapter(Chapter ch) {
    final s = ch.slug.trim();
    if (s.isEmpty) return true;
    // Kotatsu 64-bit integer hash ID (contoh: 6516582176887332904)
    if (int.tryParse(s) != null && s.length >= 8) return true;
    final c = ch.chapter.trim();
    if (int.tryParse(c) != null && c.length >= 8) return true;
    return false;
  }

  Future<void> _fetchFullChapterList() async {
    try {
      final cleanSlug = widget.mangaSlug.trim().replaceAll(RegExp(r'^/+|/+$'), '').replaceFirst(RegExp(r'^manga/', caseSensitive: false), '').replaceAll(RegExp(r'^/+|/+$'), '');
      final effectiveMangaSlug = cleanSlug.isNotEmpty ? cleanSlug : widget.mangaSlug;
      final api = ref.read(parserChannelProvider);
      final details = await api.getDetails(widget.source, effectiveMangaSlug);
      if (!mounted) return;
      if (details.chapters.isNotEmpty) {
        final sorted = Chapter.sortChronological(details.chapters);
        _chapters = sorted;
        final idx = _findChapterIndex(_currentChapter);
        if (idx != -1) {
          _currentChapter = sorted[idx];
        } else {
          // Jika chapter hash tidak cocok, cocokkan berdasarkan riwayat baca lokal / sinkronisasi
          final hist = LocalStorage.getHistoryItem(effectiveMangaSlug, source: widget.source) ?? LocalStorage.getHistoryItem(widget.mangaSlug, source: widget.source);
          final percent = (hist?['percent'] as num?)?.toDouble() ?? 0.0;
          if (percent >= 0.999) {
            _currentChapter = sorted.last;
          } else if (percent > 0) {
            final targetIdx = (percent * sorted.length).floor().clamp(0, sorted.length - 1);
            _currentChapter = sorted[targetIdx];
          } else {
            _currentChapter = sorted.first;
          }
        }
        // Perbarui riwayat lokal dengan slug bab sebenarnya agar pembacaan berikutnya langsung tepat
        final hist = LocalStorage.getHistoryItem(effectiveMangaSlug, source: widget.source) ?? LocalStorage.getHistoryItem(widget.mangaSlug, source: widget.source);
        final histChSlug = hist?['chapterSlug']?.toString().trim() ?? '';
        final cleanHist = histChSlug.replaceAll(RegExp(r'^/+|/+$'), '');
        final cleanCurSlug = _currentChapter.slug.trim().replaceAll(RegExp(r'^/+|/+$'), '');
        final cleanCurCh = _currentChapter.chapter.trim().replaceAll(RegExp(r'^/+|/+$'), '');
        final histTitle = hist?['chapterTitle']?.toString() ?? '';
        final histNum = (hist?['chapterNumber'] as num?)?.toDouble() ??
            double.tryParse(RegExp(r'(?:Chapter|Bab|Ch\.?|Episode|Ep\.?)\s*([0-9.]+)', caseSensitive: false).firstMatch(histTitle)?.group(1) ?? '') ??
            double.tryParse(RegExp(r'([0-9.]+)').firstMatch(histTitle)?.group(1) ?? '');
        final curNum = _currentChapter.chapterNumber ??
            double.tryParse(RegExp(r'(?:Chapter|Bab|Ch\.?|Episode|Ep\.?)\s*([0-9.]+)', caseSensitive: false).firstMatch(_currentChapter.title)?.group(1) ?? '') ??
            double.tryParse(RegExp(r'([0-9.]+)').firstMatch(_currentChapter.title)?.group(1) ?? '') ??
            double.tryParse(RegExp(r'([0-9.]+)').firstMatch(_currentChapter.chapter)?.group(1) ?? '');
        final sameNumber = histNum != null && curNum != null && (histNum - curNum).abs() < 0.01;
        final sameTitle = histTitle.isNotEmpty && _currentChapter.title.trim().toLowerCase() == histTitle.trim().toLowerCase();
        final isHashSlug = cleanHist.length >= 8 && int.tryParse(cleanHist) != null;
        final isHashMatch = isHashSlug && (
          SyncService.hashSlug(_currentChapter.slug).toString() == cleanHist ||
          SyncService.hashSlug(_currentChapter.chapter).toString() == cleanHist
        );

        final isSameChapter = (histChSlug.isNotEmpty && (
          _currentChapter.slug == histChSlug ||
          _currentChapter.chapter == histChSlug ||
          cleanCurSlug == cleanHist ||
          cleanCurCh == cleanHist ||
          isHashMatch
        )) || sameNumber || sameTitle;

        final curIdx = _chapters.isNotEmpty ? _findChapterIndex(_currentChapter) : -1;
        final isLastCh = _chapters.isNotEmpty && curIdx == _chapters.length - 1;
        final histPct = (hist?['percent'] as num?)?.toDouble() ?? 0.0;
        final isCompleted = isSameChapter && isLastCh && histPct >= 0.999;

        final savedPage = isSameChapter
            ? (widget.initialPage > 0 ? widget.initialPage : (hist?['page'] as num?)?.toInt() ?? 1)
            : (widget.initialPage > 0 ? widget.initialPage : 1);
        final savedTotalPages = isSameChapter ? ((hist?['totalPages'] as num?)?.toInt() ?? 1) : 1;
        final savedOffset = isSameChapter
            ? (widget.initialPageOffset > 0 ? widget.initialPageOffset : (hist?['pageOffset'] as num?)?.toDouble() ?? 0)
            : (widget.initialPageOffset > 0 ? widget.initialPageOffset : 0.0);
        final savedScroll = isSameChapter
            ? (widget.initialScrollOffset > 0 ? widget.initialScrollOffset : (hist?['scrollOffset'] as num?)?.toDouble() ?? 0)
            : (widget.initialScrollOffset > 0 ? widget.initialScrollOffset : 0.0);
        final savedHeights = isSameChapter
            ? (widget.initialPageHeights ?? (hist?['pageHeights'] is Map ? (hist!['pageHeights'] as Map).map((k, v) => MapEntry(int.tryParse(k.toString()) ?? 0, (v as num).toDouble())) : null))
            : widget.initialPageHeights;
        final savedRatio = isSameChapter
            ? (widget.initialPageOffsetRatio ?? (hist?['pageOffsetRatio'] as num?)?.toDouble())
            : widget.initialPageOffsetRatio;
        final savedPercent = isSameChapter ? (hist?['percent'] as num?)?.toDouble() : null;

        LocalStorage.saveHistory(
          slug: effectiveMangaSlug,
          title: widget.mangaTitle,
          cover: widget.cover,
          source: widget.source,
          chapterSlug: _currentChapter.slug,
          chapterTitle: _currentChapter.title,
          page: savedPage,
          totalPages: savedTotalPages,
          pageOffset: savedOffset,
          scrollOffset: savedScroll,
          pageHeights: savedHeights,
          pageOffsetRatio: savedRatio,
          percent: savedPercent,
          totalChapters: _chapters.isNotEmpty ? _chapters.length : null,
        );
        if (_chapters.isNotEmpty && curIdx >= 0) {
          final endIdx = isCompleted ? _chapters.length : curIdx;

          final toMarkRead = <String>[];
          for (int i = 0; i < endIdx; i++) {
            final c = _chapters[i];
            if (c.slug.isNotEmpty) {
              toMarkRead.add(c.slug);
              toMarkRead.add(SyncService.hashSlug(c.slug).toString());
            }
            if (c.chapter.isNotEmpty) {
              toMarkRead.add(c.chapter);
              toMarkRead.add(SyncService.hashSlug(c.chapter).toString());
            }
          }

          final toMarkUnread = <String>[];
          if (!isCompleted) {
            for (int i = curIdx + 1; i < _chapters.length; i++) {
              final c = _chapters[i];
              if (c.slug.isNotEmpty) {
                toMarkUnread.add(c.slug);
                toMarkUnread.add(SyncService.hashSlug(c.slug).toString());
              }
              if (c.chapter.isNotEmpty) {
                toMarkUnread.add(c.chapter);
                toMarkUnread.add(SyncService.hashSlug(c.chapter).toString());
              }
            }
          }

          if (toMarkRead.isNotEmpty || toMarkUnread.isNotEmpty) {
            LocalStorage.setReadChaptersUpTo(
              mangaSlug: effectiveMangaSlug,
              readSlugs: toMarkRead,
              unreadSlugs: toMarkUnread,
              source: widget.source,
            );
          }
        }
        _update(() {});
      }
    } catch (e) {
      debugPrint('[MangaReader] Error fetching full chapter list: $e');
    }
  }

  int _findChapterIndex(Chapter target) {
    if (_chapters.isEmpty) return -1;
    // 1. Berdasarkan slug persis
    int idx = _chapters.indexWhere((c) => c.slug.isNotEmpty && c.slug == target.slug);
    if (idx != -1) return idx;

    // 2. Berdasarkan slug bersih (hapus trailing / leading slash)
    final cleanTarget = target.slug.replaceAll(RegExp(r'^/+|/+$'), '');
    if (cleanTarget.isNotEmpty) {
      idx = _chapters.indexWhere((c) => c.slug.replaceAll(RegExp(r'^/+|/+$'), '') == cleanTarget);
      if (idx != -1) return idx;
    }

    // 3. Berdasarkan string chapter
    if (target.chapter.isNotEmpty) {
      idx = _chapters.indexWhere((c) => c.chapter == target.chapter);
      if (idx != -1) return idx;
    }

    // 4. Berdasarkan FNV-1a Hash ID dari Kotatsu Sync (angka murni panjang)
    final targetSlugTrim = target.slug.trim();
    if (int.tryParse(targetSlugTrim) != null && targetSlugTrim.length >= 8) {
      idx = _chapters.indexWhere((c) {
        final hash1 = SyncService.hashSlug(c.slug).toString();
        final hash2 = SyncService.hashSlug(c.chapter).toString();
        return hash1 == targetSlugTrim || hash2 == targetSlugTrim;
      });
      if (idx != -1) return idx;
    }

    // 5. Berdasarkan nilai numerik chapterNumber (abaikan jika angka hash besar)
    final targetNum = target.chapterNumber;
    if (targetNum != null && targetNum < 100000) {
      idx = _chapters.indexWhere((c) => c.chapterNumber == targetNum);
      if (idx != -1) return idx;
    }

    // 6. Berdasarkan title jika sama persis
    if (target.title.trim().isNotEmpty) {
      final t = target.title.trim().toLowerCase();
      idx = _chapters.indexWhere((c) => c.title.trim().toLowerCase() == t);
      if (idx != -1) return idx;
    }

    // 7. Berdasarkan nomor chapter dari title (Kotatsu findSameChapter regex)
    final match = RegExp(r'(?:chapter|ch\.?|bab)\s*([0-9.]+)', caseSensitive: false).firstMatch(target.title);
    if (match != null) {
      final numVal = double.tryParse(match.group(1)!);
      if (numVal != null && numVal > 0 && numVal < 100000) {
        idx = _chapters.indexWhere((c) => c.chapterNumber == numVal);
        if (idx != -1) return idx;
      }
    }

    return -1;
  }

  bool get _hasNextChapter {
    final idx = _findChapterIndex(_currentChapter);
    return idx != -1 && idx < _chapters.length - 1;
  }

  bool get _hasPreviousChapter {
    final idx = _findChapterIndex(_currentChapter);
    return idx > 0;
  }

  Chapter? get _nextChapter {
    final idx = _findChapterIndex(_currentChapter);
    if (idx != -1 && idx < _chapters.length - 1) {
      return _chapters[idx + 1];
    }
    return null;
  }

  Chapter? get _previousChapter {
    final idx = _findChapterIndex(_currentChapter);
    if (idx > 0) {
      return _chapters[idx - 1];
    }
    return null;
  }

  Future<void> _loadChapterPages({bool isInitial = false}) async {
    _pageMetrics.clear();
    _loadedPages.clear();
    _pageKeys.clear();
    _failedPageIndices.clear();
    _pageRetryCounters.clear();
    _repinnedPages.clear();
    _resumeFollowAnchor = false;
    _resumeFollowTimer?.cancel();
    _webtoonJumpTargetIndex = null;
    _webtoonJumpTimer?.cancel();
    _webtoonJumpFollowTimer?.cancel();
    _jumpStableFrames = 0;
    _isSliderDragging = false;
    _resumePending = false;
    _resumeToEnd = false;
    _resumePageOffset = 0;
    _resumeRatio = null;
    _resumeFrameTries = 0;
    _resumeStableFrames = 0;
    _applyingResume = false;
    _lastKnownScrollOffset = 0.0;
    _isAtEndKnown = false;
    if (isInitial && widget.initialPageHeights != null && widget.initialPageHeights!.isNotEmpty) {
      // Import sebagai estimasi (bukan actual) karena bisa dari layar berbeda.
      _pageMetrics.importHistoricalHeights(widget.initialPageHeights!);
    }
    _update(() {
      _isLoading = true;
      _error = null;
      _currentPageIndex = 0;
      _currentPageNotifier.value = 0;
    });

    try {
      final cleanMangaSlug = widget.mangaSlug.trim().replaceAll(RegExp(r'^/+|/+$'), '').replaceFirst(RegExp(r'^manga/', caseSensitive: false), '').replaceAll(RegExp(r'^/+|/+$'), '');
      final effectiveMangaSlug = cleanMangaSlug.isNotEmpty ? cleanMangaSlug : widget.mangaSlug;

      // Jika bab belum lengkap atau slug bab saat ini adalah ID hash Kotatsu Sync:
      if (_chapters.length <= 1 || _isHashOrInvalidChapter(_currentChapter)) {
        await _fetchFullChapterList();
      }

      final isSoftkomik = widget.source.trim().toLowerCase() == 'softkomik';
      final isShinigami = widget.source.trim().toLowerCase() == 'shinigami';
      final api = ref.read(parserChannelProvider);
      final pages = await api.getPages(
        widget.source,
        effectiveMangaSlug,
        _currentChapter.chapter,
        cdn: isSoftkomik ? _activeCdn : null,
        server: isShinigami ? _activeServer : null,
      );

      if (!mounted) return;
      _pageKeys.clear();
      for (int i = 0; i < pages.pages.length; i++) {
        _pageKeys[i] = GlobalKey();
      }
      _pageMetrics.setPageCount(pages.pages.length);
      if (_pageMetrics.measuredCount == 0) {
        final defaultH = _readerMode == ReaderMode.webtoon
            ? MediaQuery.sizeOf(context).width * 3.5
            : MediaQuery.sizeOf(context).width * 1.45;
        _pageMetrics.updateFallback(defaultH);
      }

      _update(() {
        _chapterPages = pages;
        _isLoading = false;
        _isChangingChapter = false;
      });

      _showChapterToast(_currentChapter.title);

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!isInitial && !_targetInitialPageAtEnd) {
          if (_readerMode == ReaderMode.webtoon) {
            if (_scrollController.hasClients) _scrollController.jumpTo(0);
          } else {
            if (_pageController.hasClients) _pageController.jumpToPage(0);
          }
        }
      });

      int initPage = widget.initialPage;
      double initPageOffset = widget.initialPageOffset;
      double initScrollOffset = widget.initialScrollOffset;
      double? initRatio = widget.initialPageOffsetRatio;

      // Fallback: jika reader dibuka tanpa initialPage/initialScrollOffset tapi chapter saat ini cocok dengan riwayat baca
      if (!_targetInitialPageAtEnd && isInitial && initPage <= 0 && initScrollOffset <= 0) {
        final hist = LocalStorage.getHistoryItem(effectiveMangaSlug, source: widget.source) ?? LocalStorage.getHistoryItem(widget.mangaSlug, source: widget.source);
        if (hist != null) {
          final histChSlug = hist['chapterSlug']?.toString().trim() ?? '';
          final cleanHist = histChSlug.replaceAll(RegExp(r'^/+|/+$'), '');
          final cleanCurSlug = _currentChapter.slug.trim().replaceAll(RegExp(r'^/+|/+$'), '');
          final cleanCurCh = _currentChapter.chapter.trim().replaceAll(RegExp(r'^/+|/+$'), '');
          final isHashSlug = cleanHist.length >= 8 && int.tryParse(cleanHist) != null;
          final slugMatch = histChSlug.isNotEmpty && (
              _currentChapter.slug == histChSlug ||
              _currentChapter.chapter == histChSlug ||
              cleanCurSlug == cleanHist ||
              cleanCurCh == cleanHist ||
              (isHashSlug && (
                  SyncService.hashSlug(_currentChapter.slug).toString() == cleanHist ||
                  SyncService.hashSlug(_currentChapter.chapter).toString() == cleanHist
              ))
          );
          final canFallbackMatch = histChSlug.isEmpty || isHashSlug;
          final histNum = (hist['chapterNumber'] as num?)?.toDouble();
          final curNum = _currentChapter.chapterNumber;
          final sameNumber = canFallbackMatch &&
              histNum != null &&
              curNum != null &&
              (histNum - curNum).abs() < 0.01;
          final sameTitle = canFallbackMatch &&
              hist['chapterTitle'] != null &&
              hist['chapterTitle'].toString().trim().isNotEmpty &&
              _currentChapter.title.trim().toLowerCase() ==
                  hist['chapterTitle'].toString().trim().toLowerCase();
          final isMatch = slugMatch || sameNumber || sameTitle;
          if (isMatch) {
            final histPage = (hist['page'] as num?)?.toInt() ?? 1;
            final histTotalPages = (hist['totalPages'] as num?)?.toInt() ?? 1;
            // Cek apakah chapter ini sudah selesai berdasarkan halaman, bukan percent manga.
            // percent >= 0.999 adalah progress MANGA keseluruhan — tidak tepat untuk
            // menentukan apakah chapter ini selesai.
            final chapterDone = histTotalPages > 1 && histPage >= histTotalPages;
            final chIdx = _findChapterIndex(_currentChapter);
            // isLastCh harus berdasarkan total chapter yang sudah di-fetch lengkap,
            // bukan dari _chapters yang saat ini mungkin hanya berisi 1 chapter.
            final isLastCh = _chapters.length > 1 && chIdx == _chapters.length - 1;
            if (chapterDone && isLastCh) {
              _targetInitialPageAtEnd = true;
            } else {
              initPage = (hist['page'] as num?)?.toInt() ?? 1;
              initPageOffset = (hist['pageOffset'] as num?)?.toDouble() ?? 0;
              initScrollOffset = (hist['scrollOffset'] as num?)?.toDouble() ?? 0;
              initRatio = (hist['pageOffsetRatio'] as num?)?.toDouble();
              final rawH = hist['pageHeights'];
              if (rawH is Map) {
                final heightsMap = <int, double>{};
                rawH.forEach((k, v) {
                  final idx = int.tryParse(k.toString());
                  final h = (v as num?)?.toDouble();
                  if (idx != null && h != null) heightsMap[idx] = h;
                });
                // Import sebagai estimasi (dari sesi sebelumnya, mungkin layar berbeda)
                _pageMetrics.importHistoricalHeights(heightsMap);
              }
            }
          }
        }
      }

      if (!_targetInitialPageAtEnd && isInitial && (initPage > 0 || initScrollOffset > 0)) {
        final targetIndex = (initPage > 0 ? initPage - 1 : 0)
            .clamp(0, pages.pages.length - 1);
        _resumePageIndex = targetIndex;
        _resumePageOffset = initPageOffset.clamp(0.0, double.infinity);
        if (_resumePageOffset <= 0 && initScrollOffset > 0) {
          if (targetIndex == 0 && initScrollOffset > 10.0) {
            _resumePageOffset = initScrollOffset;
          } else {
            final pageStart = _offsetForPage(targetIndex);
            if (initScrollOffset > pageStart) {
              _resumePageOffset = initScrollOffset - pageStart;
            }
          }
        }
        _resumeRatio = initRatio ?? _computeResumeRatio(targetIndex);

        _resumeFrameTries = 0;
        _resumePending = true;
        _currentPageIndex = targetIndex;
        _currentPageNotifier.value = targetIndex;
        _update(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (_readerMode == ReaderMode.webtoon) {
            _tryApplyWebtoonResume();
          } else {
            _tryApplyPagedResume();
          }
        });
      }

      if (_targetInitialPageAtEnd && pages.pages.isNotEmpty) {
        _targetInitialPageAtEnd = false;
        final lastIdx = pages.pages.length - 1;
        _resumePageIndex = lastIdx;
        _resumeRatio = 1.0;
        _currentPageIndex = lastIdx;
        _currentPageNotifier.value = lastIdx;
        if (_readerMode == ReaderMode.webtoon) {
          // _resumeToEnd terus jump ke maxScrollExtent sampai halaman terakhir
          // benar-benar ter-render dan extentAfter <= 4px.
          _resumePending = true;
          _resumeToEnd = true;
          _resumeFrameTries = 0;
          _resumeStableFrames = 0;
          _scheduleResumeFrame();
        } else {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (_pageController.hasClients) {
              _pageController.jumpToPage(lastIdx);
            }
          });
        }
      }

      if (!isInitial || pages.pages.length <= 1) {
        // Jangan save progress kalau resume sedang pending — _currentPageIndex
        // belum di posisi yang benar (akan dikoreksi setelah resume selesai).
        if (!_resumePending && !_targetInitialPageAtEnd) {
          _saveProgress();
        }
      }
      if (_autoScrollEnabled) _startAutoScroll();
      if (pages.pages.isNotEmpty) {
        final prefetchTarget = _currentPageIndex.clamp(0, pages.pages.length - 1);
        _prefetchNextPages(prefetchTarget);
        _precacheSurroundingPages(prefetchTarget);
        // Prefetch semua halaman chapter ke disk cache di background
        unawaited(_prefetchAllPages());
      }
    } catch (e) {
      if (!mounted) return;
      _update(() {
        _error = e.toString();
        _isLoading = false;
        _isChangingChapter = false;
      });
      if (NetworkService.isNetworkError(e) || !NetworkService.isConnected) {
        NetworkService.showNoInternetSnackBar(
          context,
          onRetry: () => _loadChapterPages(),
          hasBottomNavbar: false,
          messengerState: _messengerKey.currentState,
        );
      }
    }
  }

  void _recordSessionStats({bool chapterCompleted = false}) {
    if (!LocalStorage.isReadingStatsEnabled()) return;
    final now = DateTime.now();
    final durationSeconds = now.difference(_sessionStartTime).inSeconds;
    final pagesRead = (_currentPageIndex - _sessionInitialPage).abs();

    if (durationSeconds >= 2 || pagesRead > 0 || chapterCompleted) {
      LocalStorage.recordReadingStats(
        slug: widget.mangaSlug,
        title: widget.mangaTitle,
        seconds: durationSeconds,
        pages: pagesRead > 0 ? pagesRead : 1,
        chapterCompleted: chapterCompleted,
      );
    }
    _sessionStartTime = now;
    _sessionInitialPage = _currentPageIndex;
  }

  Future<void> _saveProgress({bool isClosing = false, bool markAsCompleted = false}) async {
    if (_chapterPages == null) return;
    if (_resumePending || _applyingResume || _isSliderDragging || _webtoonJumpTargetIndex != null) return; // Cegah overwrite saat resume atau jump slider

    int anchorPageIndex = _currentPageIndex;
    double pageOffset = 0.0;
    double? pageRatio;
    final scrollOffset = _currentScrollOffset();

    if (_readerMode == ReaderMode.webtoon && _chapterPages != null && _chapterPages!.pages.isNotEmpty) {
      final pagesCount = _chapterPages!.pages.length;
      final hasContentDims = _scrollController.hasClients && _scrollController.position.hasContentDimensions;
      final liveIsAtEnd = hasContentDims
          ? _computeWebtoonIsAtEnd(scrollOffset: scrollOffset)
          : _isAtEndKnown;
      if (hasContentDims) {
        _isAtEndKnown = liveIsAtEnd;
      }
      final isAtEnd = markAsCompleted || liveIsAtEnd;

      if (isAtEnd) {
        anchorPageIndex = pagesCount - 1;
        final h = _pageMetrics.heightFor(anchorPageIndex);
        pageOffset = h;
        pageRatio = 1.0;
      } else {
        // O(log n) binary search pakai cumulative heights — gunakan rebuild
        // segar agar offset yang disimpan selalu akurat, tidak bergantung cache.
        // Gunakan ReaderPosition sebagai sumber utama kebenaran posisi.
        _pageMetrics.setPageCount(pagesCount);
        final readerPos = _pageMetrics.positionFromOffset(scrollOffset);
        anchorPageIndex = readerPos.pageIndex;
        final cum = _pageMetrics.getCumulative();
        final pageTop = anchorPageIndex < cum.length ? cum[anchorPageIndex] : 0.0;
        final h = _pageMetrics.heightFor(anchorPageIndex);
        pageOffset = (scrollOffset - pageTop).clamp(0.0, h);
        pageRatio = readerPos.offsetRatio;
      }
      if (anchorPageIndex != _currentPageIndex) {
        _currentPageIndex = anchorPageIndex;
        _currentPageNotifier.value = anchorPageIndex;
      }
    } else {
      anchorPageIndex = markAsCompleted ? (_chapterPages?.pages.length ?? 1) - 1 : _currentPageIndex;
      pageOffset = 0.0;
      pageRatio = markAsCompleted ? 1.0 : null;
    }

    // Hitung progress pembacaan manga persis seperti Kotatsu Redo (computePercent)
    final chIdx = _findChapterIndex(_currentChapter);
    final totalChs = _chapters.length;
    final pagesCount = _chapterPages!.totalPages;
    double? totalProgress;
    if (totalChs > 0 && chIdx >= 0) {
      final pageFrac = pagesCount > 0 ? (anchorPageIndex + 1) / pagesCount : 0.0;
      final raw = ((chIdx + pageFrac) / totalChs).clamp(0.0, 1.0);
      final remaining = totalChs - (chIdx + 1);
      final isLastCh = (chIdx == totalChs - 1);
      final isDone = markAsCompleted ||
          (isLastCh &&
              pagesCount > 0 &&
              (anchorPageIndex + 1 >= pagesCount ||
                  (anchorPageIndex == pagesCount - 1 &&
                      pageRatio != null &&
                      pageRatio >= 0.99)));
      if (isDone) {
        totalProgress = 1.0;
      } else if (remaining >= 2) {
        totalProgress = raw.clamp(0.0, remaining >= 3 ? 0.97 : 0.98);
      } else {
        totalProgress = raw.clamp(0.0, 0.99);
      }
    }

    await LocalStorage.saveHistory(
      slug: widget.mangaSlug,
      title: widget.mangaTitle,
      cover: widget.cover,
      source: widget.source,
      chapterSlug: _currentChapter.slug,
      chapterTitle: _currentChapter.title,
      page: anchorPageIndex + 1,
      totalPages: pagesCount,
      pageOffset: pageOffset,
      pageOffsetRatio: pageRatio,
      scrollOffset: scrollOffset,
      percent: totalProgress,
      totalChapters: totalChs > 0 ? totalChs : null,
      chapterNumber: chIdx >= 0
          ? (chIdx + 1).toDouble()
          : (_currentChapter.chapterNumber ?? 1.0),
      pageHeights: _pageMetrics.measuredCount > 0 ? _pageMetrics.exportActualHeights() : null,
    );

    // Otomatis tandai bab saat ini dan seluruh bab sebelumnya sebagai sudah dibaca,
    // serta ubah bab-bab setelahnya menjadi unread jika membaca ulang bab sebelumnya (persis seperti Kotatsu)
    if (_chapters.isNotEmpty) {
      final isCompleted = totalProgress != null && totalProgress >= 0.999;
      final endIdx = isCompleted ? _chapters.length : (chIdx >= 0 ? chIdx + 1 : 0);

      final toMarkRead = <String>[];
      for (int i = 0; i < endIdx; i++) {
        final c = _chapters[i];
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

      final toMarkUnread = <String>[];
      if (!isCompleted && chIdx >= 0) {
        for (int i = chIdx + 1; i < _chapters.length; i++) {
          final c = _chapters[i];
          if (c.slug.isNotEmpty) {
            toMarkUnread.add(c.slug);
            toMarkUnread.add(SyncService.hashSlug(c.slug).toString());
          }
          if (c.chapter.isNotEmpty) {
            toMarkUnread.add(c.chapter);
            toMarkUnread.add(SyncService.hashSlug(c.chapter).toString());
          }
        }
      }

      if (toMarkRead.isNotEmpty || toMarkUnread.isNotEmpty) {
        await LocalStorage.setReadChaptersUpTo(
          mangaSlug: widget.mangaSlug,
          readSlugs: toMarkRead,
          unreadSlugs: toMarkUnread,
          source: widget.source,
        );
      }

      // Advance tracker baseline if reading the latest chapter
      if (chIdx == _chapters.length - 1 || isCompleted) {
        await LocalStorage.saveTrackBaseline(
          widget.mangaSlug,
          lastChapterSlug: _chapters.last.slug,
          totalChapters: _chapters.length,
        );
      }
    }

    // Simpan sesi reader aktif secara real-time HANYA jika reader sedang aktif dan TIDAK sedang ditutup/exit
    if (!isClosing && !_isExiting && mounted) {
      LocalStorage.saveActiveReaderSession({
        'source': widget.source,
        'mangaSlug': widget.mangaSlug,
        'mangaTitle': widget.mangaTitle,
        'cover': widget.cover,
        'chapter': _currentChapter.toJson(),
        'chapters': _chapters.map((c) => c.toJson()).toList(),
        'page': _currentPageIndex + 1,
        'pageOffset': pageOffset,
        'pageOffsetRatio': pageRatio,
        'scrollOffset': scrollOffset,
        'pageHeights': _pageMetrics.measuredCount > 0
            ? _pageMetrics.exportActualHeights().map((k, v) => MapEntry(k.toString(), v))
            : null,
        'origin': widget.origin,
        'detailsOrigin': widget.detailsOrigin,
        'sourceName': widget.sourceName,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        'isOpen': true,
      });
    } else {
      LocalStorage.clearActiveReaderSession();
    }
  }

  void _goToPreviousChapter({bool startAtEnd = false}) {
    _recordSessionStats();
    final prev = _previousChapter;
    if (prev == null) {
      _isChangingChapter = false;
      _messengerKey.currentState?.showSnackBar(
        const SnackBar(
          content: Text('Sudah di chapter paling awal'),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.only(left: 16, right: 16, bottom: 16),
        ),
      );
      return;
    }
    _targetInitialPageAtEnd = startAtEnd;

    // Selalu reset scroll ke 0 dulu sebelum load chapter baru.
    // Untuk startAtEnd, _resumeToEnd akan handle jump ke ujung bawah
    // setelah halaman ter-render — tidak boleh biarkan offset lama
    // karena chapter baru belum punya halaman di offset tersebut.
    _currentPageIndex = 0;
    _currentPageNotifier.value = 0;
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    if (_pageController.hasClients) _pageController.jumpToPage(0);

    _update(() {
      _currentChapter = prev;
      _isChangingChapter = false;
    });
    _loadChapterPages();
  }

  void _goToNextChapter() {
    _recordSessionStats(chapterCompleted: true);
    final next = _nextChapter;
    if (next == null) {
      _isChangingChapter = false;
      if (!_resumePending && !_applyingResume) {
        _saveProgress(markAsCompleted: true);
      }
      _messengerKey.currentState?.showSnackBar(
        const SnackBar(
          content: Text('Sudah di chapter paling baru'),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.only(left: 16, right: 16, bottom: 16),
        ),
      );
      return;
    }
    _currentPageIndex = 0;
    _currentPageNotifier.value = 0;
    _update(() {
      _currentChapter = next;
      _isChangingChapter = false;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    if (_pageController.hasClients) _pageController.jumpToPage(0);
    _loadChapterPages();
  }

  void _jumpToChapter(Chapter targetChapter) {
    if (targetChapter.slug == _currentChapter.slug ||
        (targetChapter.chapter.isNotEmpty && targetChapter.chapter == _currentChapter.chapter)) {
      return;
    }
    _stopAutoScroll();
    _recordSessionStats();
    _targetInitialPageAtEnd = false;
    _currentPageIndex = 0;
    _currentPageNotifier.value = 0;
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    if (_pageController.hasClients) {
      _pageController.jumpToPage(0);
    }
    _update(() {
      _currentChapter = targetChapter;
      _isChangingChapter = false;
    });
    _loadChapterPages();
  }

  void _jumpToPage(int targetIndex) {
    if (_chapterPages == null || _chapterPages!.pages.isEmpty) return;
    _resumePending = false;
    _resumeToEnd = false;
    _resumeFollowAnchor = false;
    _resumeSettleTimer?.cancel();
    _resumeFollowTimer?.cancel();
    final clampedIndex = targetIndex.clamp(0, _chapterPages!.pages.length - 1);
    _currentPageIndex = clampedIndex;
    _currentPageNotifier.value = clampedIndex;
    if (_readerMode == ReaderMode.webtoon) {
      _scrollToWebtoonPage(clampedIndex);
    } else {
      if (_pageController.hasClients) {
        if (_isDualPageActive) {
          final spreads = _currentSpreads;
          final spreadIdx = _spreadIndexForPage(clampedIndex, spreads);
          _pageController.jumpToPage(spreadIdx);
        } else {
          _pageController.jumpToPage(clampedIndex);
        }
      }
    }
  }

  void _scrollToWebtoonPage(int targetIndex) {
    if (!_scrollController.hasClients) {
      _isSliderDragging = false;
      _webtoonJumpTargetIndex = null;
      return;
    }
    _resumePending = false;
    _resumeToEnd = false;
    _resumeFollowAnchor = false;
    _resumeSettleTimer?.cancel();
    _resumeFollowTimer?.cancel();
    _webtoonJumpTargetIndex = targetIndex;
    _jumpStableFrames = 0;
    _webtoonJumpTimer?.cancel();
    _webtoonJumpFollowTimer?.cancel();
    _precacheSurroundingPages(targetIndex);
    _prefetchNextPages(targetIndex);

    if (targetIndex == 0) {
      _webtoonScrollDirection = -1.0;
      _isAtEndKnown = false;
      _scrollController.jumpTo(0.0);
      _lastKnownScrollOffset = 0.0;
      _currentPageIndex = 0;
      _currentPageNotifier.value = 0;
      _webtoonJumpTargetIndex = null;
      _isSliderDragging = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_isUserDragging &&
            !_isSliderDragging &&
            _webtoonJumpTargetIndex == null &&
            _currentPageIndex == 0 &&
            _scrollController.hasClients &&
            _scrollController.offset > 0.5) {
          _scrollController.jumpTo(0.0);
          _lastKnownScrollOffset = 0.0;
        }
      });
      _saveProgress();
      return;
    }

    final existingAnchor = _applyJumpAnchor(targetIndex);
    if (existingAnchor == null) {
      final targetOffset = _offsetForPage(targetIndex);
      _scrollController.jumpTo(targetOffset);
      _lastKnownScrollOffset = targetOffset;
      _isAtEndKnown = _computeWebtoonIsAtEnd();
    }
    _currentPageIndex = targetIndex;
    _currentPageNotifier.value = targetIndex;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _webtoonJumpTargetIndex == targetIndex) {
        _stepScrollToWebtoonPage(targetIndex, 0);
      }
    });
  }
}
