part of 'manga_reader_screen.dart';

extension _ReaderChapterMethods on _MangaReaderScreenState {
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
        _cachedChaptersJson = null;
        _lastSyncedReadKey = null;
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
    // _pageMetrics.clear();
    _loadedPages.clear();
    _prefetchedUrls.clear();
    _pageKeys.clear();
    _knownPageHeights.clear();
    _pagePixelSizes.clear();
    _pendingPageSizeProbes.clear();
    _lastKnownPagePixelSize = null;
    _pendingAboveViewportHeightDelta = 0.0;
    _aboveViewportCompScheduled = false;
    _lastWebtoonProgress = 0.0;
    _isScrollingUp = false;
    _failedPageIndices.clear();
    _pageRetryCounters.clear();
    _resumeFollowAnchor = false;
    _resumeAnchorScheduled = false;
    _resumeFollowTimer?.cancel();
    _resumeSettleTimer?.cancel();
    _precacheDebounceTimer?.cancel();
    _prefetchAllTimer?.cancel();
    _lastSyncedReadKey = null;
    if (!isInitial) {
      PaintingBinding.instance.imageCache.clear();
    }
    _lastResumeObservedTop = null;
    _lastResumeAppliedDelta = null;
    _lastWebtoonAnchorPage = null;
    _lastWebtoonPageOffset = 0.0;
    _lastWebtoonPageRatio = null;
    _webtoonRawPageIndex = 0;
    _savedOnExit = false;
    _isSliderDragging = false;
    _resumePending = false;
    _resumeToEnd = false;
    _resumePageOffset = 0;
    _resumeRatio = null;
    _resumeFrameTries = 0;
    _applyingResume = false;
    if (isInitial && widget.initialPageHeights != null && widget.initialPageHeights!.isNotEmpty) {
      // Import sebagai estimasi (bukan actual) karena bisa dari layar berbeda.
      // no-op;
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

      // If opening at the end of a chapter (e.g. pull-to-previous chapter),
      // set page index and resume flags before mounting MangaPageView so page 1
      // doesn't flash or prematurely anchor before jumping to the end.
      final bool startAtEndImmediate = _targetInitialPageAtEnd && pages.pages.isNotEmpty;
      if (startAtEndImmediate) {
        final lastIdx = pages.pages.length - 1;
        _resumePageIndex = lastIdx;
        _resumeRatio = 1.0;
        _currentPageIndex = lastIdx;
        _currentPageNotifier.value = lastIdx;
        if (_readerMode == ReaderMode.webtoon) {
          _resumePending = true;
          _resumeToEnd = true;
          _resumeFrameTries = 0;
          _applyingResume = true;
        }
      }

      _update(() {
        _chapterPages = pages;
        _isLoading = false;
      });

      _showChapterToast(_currentChapter.title);

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!isInitial && !startAtEndImmediate && !_targetInitialPageAtEnd) {
          if (_readerMode == ReaderMode.webtoon) {
            _mangaPageViewController.moveToProgress(0.0);
          } else {
            _mangaPageViewController.moveToPage(0);
          }
          WidgetsBinding.instance.ensureVisualUpdate();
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
            // percent >= 0.999 adalah progress MANGA keseluruhan G�� tidak tepat untuk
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
                // no-op;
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
            // MangaPageView tidak pakai pixel offset � abaikan
            _resumePageOffset = 0;
          }
        }
        _resumeRatio = initRatio ?? _computeResumeRatio(targetIndex);

        _resumeFrameTries = 0;
        _resumePending = true;
        _currentPageIndex = targetIndex;
        _currentPageNotifier.value = targetIndex;
        _update(() {});
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _isExiting) return;
          if (_readerMode == ReaderMode.webtoon) {
            final isChapterStart = targetIndex == 0 &&
                (_resumeRatio == null || _resumeRatio! <= 0.01) &&
                _resumePageOffset <= 0;
            if (isChapterStart) {
              _resumePending = false;
            } else {
              _startWebtoonResume(targetIndex);
            }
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
          _resumePending = true;
          _resumeToEnd = true;
          _resumeFrameTries = 0;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _isExiting) return;
            _startWebtoonResume(lastIdx);
          });
        } else {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final targetPage = _isDualPageActive
                ? _spreadIndexForPage(lastIdx, _currentSpreads)
                : lastIdx;
            _mangaPageViewController.moveToPage(targetPage);
            WidgetsBinding.instance.ensureVisualUpdate();
          });
        }
      }

      if (!isInitial || pages.pages.length <= 1) {
        // Jangan save progress kalau resume sedang pending G�� _currentPageIndex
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
        // Tunda prefetch seluruh bab agar halaman target (mis. Lanjut hlm 5) mendapat prioritas koneksi penuh
        final targetChapterSlug = _currentChapter.slug;
        _prefetchAllTimer?.cancel();
        _prefetchAllTimer = Timer(const Duration(milliseconds: 1200), () {
          if (mounted && !_isExiting && _currentChapter.slug == targetChapterSlug) {
            unawaited(_prefetchAllPages());
          }
        });
      }
    } catch (e) {
      if (!mounted) return;
      _update(() {
        _error = e.toString();
        _isLoading = false;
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

  bool _isWebtoonAtTop({double? tolerance}) {
    if (!mounted || _readerMode != ReaderMode.webtoon) return false;
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) return false;
    final viewportBox = _webtoonViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached || !viewportBox.hasSize) {
      return false;
    }
    final viewportH = viewportBox.size.height;
    if (viewportH <= 0) return false;
    final firstBox = _pageKeys[0]?.currentContext?.findRenderObject() as RenderBox?;
    if (firstBox == null || !firstBox.attached || !firstBox.hasSize || firstBox.size.height <= 0) {
      return false;
    }
    final firstTop = firstBox.localToGlobal(Offset.zero, ancestor: viewportBox).dy;
    final effectiveTol = tolerance ?? (firstBox.size.height * 0.25).clamp(4.0, 24.0);
    return firstTop >= -effectiveTol;
  }

  bool _isWebtoonAtBottom({double tolerance = 32.0}) {
    if (!mounted || _readerMode != ReaderMode.webtoon) return false;
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) return false;
    final viewportBox = _webtoonViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached || !viewportBox.hasSize) {
      return false;
    }
    final viewportH = viewportBox.size.height;
    if (viewportH <= 0) return false;
    final lastIdx = pages.length - 1;
    final lastBox = _pageKeys[lastIdx]?.currentContext?.findRenderObject() as RenderBox?;
    if (lastBox == null || !lastBox.attached || !lastBox.hasSize || lastBox.size.height <= 0) {
      return false;
    }
    final lastBottom = lastBox.localToGlobal(Offset(0, lastBox.size.height), ancestor: viewportBox).dy;
    return lastBottom <= viewportH + tolerance;
  }

  ({int pageIndex, double pageOffset, double pageRatio})? _captureWebtoonAnchor() {
    if (!mounted || _readerMode != ReaderMode.webtoon) return null;
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) return null;

    final viewportBox = _webtoonViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached || !viewportBox.hasSize) {
      return null;
    }
    final viewportH = viewportBox.size.height;
    if (viewportH <= 0) return null;
    final viewportCenter = viewportH / 2.0;

    // If the top of the first page is still at the top of the viewport,
    // anchor on page 0 even when page 0 is shorter than viewportH / 2.
    if (_isWebtoonAtTop()) {
      final firstBox = _pageKeys[0]?.currentContext?.findRenderObject() as RenderBox?;
      if (firstBox != null && firstBox.attached && firstBox.hasSize && firstBox.size.height > 0) {
        final topLeft = firstBox.localToGlobal(Offset.zero, ancestor: viewportBox);
        final bottomLeft = firstBox.localToGlobal(Offset(0, firstBox.size.height), ancestor: viewportBox);
        final renderedH = bottomLeft.dy - topLeft.dy;
        if (renderedH > 0 && bottomLeft.dy < viewportCenter - 24.0) {
          final clampedOffset = (-topLeft.dy).clamp(0.0, renderedH);
          final unscaledOffset = (clampedOffset / renderedH) * firstBox.size.height;
          _lastWebtoonAnchorPage = 0;
          _lastWebtoonPageOffset = unscaledOffset;
          _lastWebtoonPageRatio = 0.0;
          return (
            pageIndex: 0,
            pageOffset: unscaledOffset,
            pageRatio: 0.0,
          );
        }
      }
    }

    // If the bottom of the last page has reached the bottom of the viewport,
    // anchor on the last page at 1.0 even if it's shorter than viewportH / 2.
    //
    // The scroll fraction reported by the panel is the authority here: the
    // rendered box of a short last page (end-of-chapter credits/promo art) is
    // not reliable on its own, and without this the viewport-center fallback
    // below anchors 1-2 pages early. That saved position then clamps the
    // percent to 0.99 (history badge never completes) and "Lanjut" resumes
    // before the end of the chapter.
    final bool atContentEnd = _lastWebtoonProgress >= 0.998;
    if (atContentEnd || _isWebtoonAtBottom()) {
      final lastIdx = pages.length - 1;
      final lastBox = _pageKeys[lastIdx]?.currentContext?.findRenderObject() as RenderBox?;
      final lastHeight = (lastBox != null &&
              lastBox.attached &&
              lastBox.hasSize &&
              lastBox.size.height > 0)
          ? lastBox.size.height
          : 0.0;
      if (atContentEnd || lastHeight > 0) {
        _lastWebtoonAnchorPage = lastIdx;
        _lastWebtoonPageOffset = lastHeight;
        _lastWebtoonPageRatio = 1.0;
        return (
          pageIndex: lastIdx,
          pageOffset: lastHeight,
          pageRatio: 1.0,
        );
      }
    }

    int? anchorIndex;
    RenderBox? anchorBox;
    double anchorTop = 0.0;
    double anchorRenderedH = 0.0;

    // Prefer _currentPageIndex when its RenderBox spans/touches viewportCenter
    // so saved page number stays consistent with the HUD indicator.
    final curIdx = _currentPageIndex.clamp(0, pages.length - 1);
    final curBox = _pageKeys[curIdx]?.currentContext?.findRenderObject() as RenderBox?;
    if (curBox != null && curBox.attached && curBox.hasSize && curBox.size.height > 0) {
      final topLeft = curBox.localToGlobal(Offset.zero, ancestor: viewportBox);
      final bottomLeft = curBox.localToGlobal(Offset(0, curBox.size.height), ancestor: viewportBox);
      final renderedH = bottomLeft.dy - topLeft.dy;
      if (renderedH > 0 && topLeft.dy <= viewportCenter + 24.0 && bottomLeft.dy >= viewportCenter - 24.0) {
        anchorIndex = curIdx;
        anchorBox = curBox;
        anchorTop = topLeft.dy;
        anchorRenderedH = renderedH;
      }
    }

    // Fallback: scan mounted pages for the one covering viewportCenter
    if (anchorBox == null) {
      int? lastAboveIdx;
      RenderBox? lastAboveBox;
      double lastAboveTop = 0.0;
      double lastAboveH = 0.0;

      for (int i = 0; i < pages.length; i++) {
        final box = _pageKeys[i]?.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.attached || !box.hasSize || box.size.height <= 0) {
          continue;
        }
        final topLeft = box.localToGlobal(Offset.zero, ancestor: viewportBox);
        final bottomLeft = box.localToGlobal(Offset(0, box.size.height), ancestor: viewportBox);
        final renderedH = bottomLeft.dy - topLeft.dy;
        if (renderedH <= 0) continue;

        if (topLeft.dy <= viewportCenter + 24.0) {
          lastAboveIdx = i;
          lastAboveBox = box;
          lastAboveTop = topLeft.dy;
          lastAboveH = renderedH;
          if (bottomLeft.dy >= viewportCenter) {
            anchorIndex = i;
            anchorBox = box;
            anchorTop = topLeft.dy;
            anchorRenderedH = renderedH;
            break;
          }
        }
      }

      if (anchorBox == null && lastAboveBox != null) {
        anchorIndex = lastAboveIdx;
        anchorBox = lastAboveBox;
        anchorTop = lastAboveTop;
        anchorRenderedH = lastAboveH;
      }
    }

    if (anchorBox == null || anchorIndex == null || anchorRenderedH <= 0) {
      return null;
    }

    final centerInPage = (viewportCenter - anchorTop).clamp(0.0, anchorRenderedH);
    final ratio = (centerInPage / anchorRenderedH).clamp(0.0, 1.0);
    final unscaledOffset = ratio * anchorBox.size.height;

    _lastWebtoonAnchorPage = anchorIndex;
    _lastWebtoonPageOffset = unscaledOffset;
    _lastWebtoonPageRatio = ratio;

    return (
      pageIndex: anchorIndex,
      pageOffset: unscaledOffset,
      pageRatio: ratio,
    );
  }

  void _startWebtoonResume(int targetIndex) {
    if (!mounted || _isExiting || _readerMode != ReaderMode.webtoon) {
      _cancelWebtoonResume();
      return;
    }
    _resumeFollowAnchor = true;
    _resumeAnchorScheduled = false;
    _resumeFrameTries = 0;
    _lastResumeObservedTop = null;
    _lastResumeAppliedDelta = null;
    _applyingResume = true;

    // Wait one frame so InteractivePanel.didChangeDependencies has initialized
    // _viewport and _scrollableRegion before jumping.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isExiting || !_resumeFollowAnchor) return;
      if (_resumeToEnd) {
        _mangaPageViewController.moveToProgress(1.0);
      } else {
        _mangaPageViewController.moveToPage(targetIndex);
      }
      WidgetsBinding.instance.ensureVisualUpdate();
      _resumeSettleTimer?.cancel();
      _resumeSettleTimer = Timer(const Duration(seconds: 10), () {
        if (mounted && _resumeFollowAnchor && !_isExiting) {
          _finishWebtoonResume();
        }
      });
      _scheduleWebtoonResumeAnchor();
    });
  }

  bool _hasPendingBuiltPagesUpTo(int targetIndex) {
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) return false;
    final limit = _resumeToEnd
        ? pages.length - 1
        : targetIndex.clamp(0, pages.length - 1);
    for (int i = 0; i <= limit; i++) {
      final ctx = _pageKeys[i]?.currentContext;
      if (ctx != null &&
          !_loadedPages.contains(i) &&
          !_failedPageIndices.contains(i)) {
        return true;
      }
    }
    return false;
  }

  /// Compensates Webtoon scroll offset when a page strictly above the current
  /// viewport changes height after decoding or remounting, preventing visible
  /// images from jumping/glitching while scrolling.
  void _onWebtoonPageResized(int index, double fallbackInitialHeight) {
    if (!mounted ||
        _isExiting ||
        _readerMode != ReaderMode.webtoon ||
        _resumeFollowAnchor ||
        _applyingResume) {
      return;
    }
    _pendingResizedPages.putIfAbsent(index, () => fallbackInitialHeight);
    if (_aboveViewportCompScheduled) return;
    _aboveViewportCompScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _aboveViewportCompScheduled = false;
      final batch = Map<int, double>.from(_pendingResizedPages);
      _pendingResizedPages.clear();
      if (!mounted ||
          _isExiting ||
          _readerMode != ReaderMode.webtoon ||
          _resumeFollowAnchor ||
          _applyingResume ||
          batch.isEmpty) {
        return;
      }
      final viewportBox =
          _webtoonViewportKey.currentContext?.findRenderObject() as RenderBox?;
      if (viewportBox == null || !viewportBox.attached || !viewportBox.hasSize) {
        return;
      }
      double totalDelta = 0.0;
      for (final entry in batch.entries) {
        final pageIdx = entry.key;
        final fallbackH = entry.value;
        final box = _pageKeys[pageIdx]?.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.attached || !box.hasSize || box.size.height <= 0) {
          continue;
        }
        final newH = box.size.height;
        final oldH = _knownPageHeights[pageIdx] ?? fallbackH;
        _knownPageHeights[pageIdx] = newH;
        final deltaH = newH - oldH;
        if (deltaH.abs() <= 2.0) continue;

        final topDy = box.localToGlobal(Offset.zero, ancestor: viewportBox).dy;
        final oldBottomDy = topDy + oldH;
        final isMostlyAboveCurrent = pageIdx < _currentPageIndex &&
            topDy < 0 &&
            oldBottomDy < viewportBox.size.height * 0.45;
        if (oldBottomDy <= 2.0 || isMostlyAboveCurrent) {
          totalDelta += deltaH;
        }
      }
      if (totalDelta.abs() <= 2.0) return;
      _mangaPageViewController.scrollBy(totalDelta);
      WidgetsBinding.instance.ensureVisualUpdate();
    });
  }

  void _scheduleWebtoonResumeAnchor() {
    if (!_resumeFollowAnchor || _resumeAnchorScheduled || !mounted || _isExiting) return;
    _resumeAnchorScheduled = true;
    // Wait two post-frame callbacks so InteractivePanel._onChildSizeChanged
    // (registered during the same layout pass) updates _scrollableRegion first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isExiting || !_resumeFollowAnchor) {
        _resumeAnchorScheduled = false;
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _resumeAnchorScheduled = false;
        if (!mounted || _isExiting || !_resumeFollowAnchor) return;
        _applyWebtoonResumeAnchor();
      });
    });
  }

  void _applyWebtoonResumeAnchor() {
    if (!mounted || _isExiting || !_resumeFollowAnchor) return;
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) {
      _finishWebtoonResume();
      return;
    }

    final targetIndex = _resumePageIndex.clamp(0, pages.length - 1);
    final viewportBox = _webtoonViewportKey.currentContext?.findRenderObject() as RenderBox?;
    final pageBox = _pageKeys[targetIndex]?.currentContext?.findRenderObject() as RenderBox?;

    if (viewportBox == null || !viewportBox.attached || !viewportBox.hasSize ||
        pageBox == null || !pageBox.attached || !pageBox.hasSize) {
      _resumeFrameTries++;
      if (_resumeFrameTries < 20) {
        _scheduleWebtoonResumeAnchor();
      } else {
        _finishWebtoonResume();
      }
      return;
    }

    final viewportH = viewportBox.size.height;
    final viewportCenter = viewportH / 2.0;
    if (pageBox.size.height > 0) {
      _knownPageHeights[targetIndex] = pageBox.size.height;
    }
    final topLeft = pageBox.localToGlobal(Offset.zero, ancestor: viewportBox);
    final bottomLeft = pageBox.localToGlobal(Offset(0, pageBox.size.height), ancestor: viewportBox);
    final currentTop = topLeft.dy;
    final renderedH = bottomLeft.dy - topLeft.dy;
    if (renderedH <= 0 || viewportH <= 0) {
      _resumeFrameTries++;
      if (_resumeFrameTries < 60) {
        _scheduleWebtoonResumeAnchor();
      } else {
        _finishWebtoonResume();
      }
      return;
    }

    final double desiredTop;
    if (_resumeToEnd) {
      desiredTop = viewportH - renderedH;
    } else if (_resumeFromSlider) {
      // Align top of target page to top of viewport unless the page is shorter
      // than half the viewport, in which case center it so ContinuousView and
      // _captureWebtoonAnchor also resolve to targetIndex.
      if (targetIndex == 0 || renderedH >= viewportH * 0.6) {
        desiredTop = 0.0;
      } else {
        desiredTop = (viewportCenter - renderedH / 2).clamp(0.0, viewportH);
      }
    } else if (targetIndex == 0 && (_resumeRatio == null || _resumeRatio! <= 0.0) && _resumePageOffset <= 0) {
      desiredTop = 0.0;
    } else if (_resumeRatio != null) {
      desiredTop = viewportCenter - (_resumeRatio!.clamp(0.0, 1.0) * renderedH);
    } else if (_resumePageOffset > 0) {
      desiredTop = viewportCenter - _resumePageOffset.clamp(0.0, renderedH);
    } else {
      desiredTop = 0.0;
    }

    final delta = currentTop - desiredTop;
    if (delta.abs() > 1.5) {
      final prevTop = _lastResumeObservedTop;
      final prevDelta = _lastResumeAppliedDelta;
      final hitClamp = prevTop != null &&
          prevDelta != null &&
          (currentTop - prevTop).abs() < 0.5 &&
          (delta - prevDelta).abs() < 0.5;
      if (!hitClamp) {
        _lastResumeObservedTop = currentTop;
        _lastResumeAppliedDelta = delta;
        if (_resumeToEnd && delta > 0) {
          _mangaPageViewController.moveToProgress(1.0);
        } else {
          _mangaPageViewController.scrollBy(delta);
        }
        WidgetsBinding.instance.ensureVisualUpdate();
        _scheduleWebtoonResumeAnchor();
      }
    }

    _resumeFollowTimer?.cancel();
    if (!_hasPendingBuiltPagesUpTo(targetIndex)) {
      _resumeFollowTimer = Timer(const Duration(milliseconds: 350), () {
        if (mounted && _resumeFollowAnchor && !_isExiting) {
          _finishWebtoonResume();
        }
      });
    }
  }

  void _finishWebtoonResume() {
    final wasSliderJump = _resumeFromSlider;
    _resumeFollowTimer?.cancel();
    _resumeSettleTimer?.cancel();
    _resumeFollowAnchor = false;
    _resumeAnchorScheduled = false;
    _resumePending = false;
    _applyingResume = false;
    _resumeToEnd = false;
    _resumeFromSlider = false;
    _lastResumeObservedTop = null;
    _lastResumeAppliedDelta = null;

    if (!mounted || _isExiting) return;
    final anchor = _captureWebtoonAnchor();
    if (!wasSliderJump && anchor != null && anchor.pageIndex != _currentPageIndex) {
      _currentPageIndex = anchor.pageIndex;
      _currentPageNotifier.value = anchor.pageIndex;
    }
    if (wasSliderJump) {
      _scheduleSaveProgress();
    }
  }

  void _cancelWebtoonResume() {
    _resumeFollowTimer?.cancel();
    _resumeSettleTimer?.cancel();
    _resumeFollowAnchor = false;
    _resumeAnchorScheduled = false;
    _resumePending = false;
    _applyingResume = false;
    _resumeToEnd = false;
    _resumeFromSlider = false;
    _lastResumeObservedTop = null;
    _lastResumeAppliedDelta = null;
  }

  /// [trustCurrentIndex] dipakai saat reader ditutup ketika resume/jump masih
  /// berjalan: saat itu viewport belum selesai bergerak, tapi posisi tujuan
  /// sudah dipegang [_currentPageIndex], jadi itu yang harus disimpan.
  Future<void> _saveProgress({
    bool isClosing = false,
    bool markAsCompleted = false,
    bool trustCurrentIndex = false,
  }) async {
    if (_chapterPages == null) return;
    if (_resumePending || _applyingResume || _isSliderDragging) return;

    int anchorPageIndex = _currentPageIndex;
    double pageOffset = 0.0;
    double? pageRatio;

    if (_readerMode == ReaderMode.webtoon && _chapterPages != null && _chapterPages!.pages.isNotEmpty) {
      final pagesCount = _chapterPages!.pages.length;
      final anchor = trustCurrentIndex ? null : _captureWebtoonAnchor();
      if (trustCurrentIndex) {
        anchorPageIndex = _currentPageIndex.clamp(0, pagesCount - 1);
        pageOffset = _resumePageOffset;
        pageRatio = _resumeRatio;
      } else if (anchor != null) {
        anchorPageIndex = anchor.pageIndex.clamp(0, pagesCount - 1);
        pageOffset = anchor.pageOffset;
        pageRatio = anchor.pageRatio;
      } else if (_lastWebtoonAnchorPage != null) {
        anchorPageIndex = _lastWebtoonAnchorPage!.clamp(0, pagesCount - 1);
        pageOffset = _lastWebtoonPageOffset;
        pageRatio = _lastWebtoonPageRatio;
      } else {
        anchorPageIndex = _currentPageIndex.clamp(0, pagesCount - 1);
        pageOffset = 0.0;
        pageRatio = null;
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
    final int pageListLen = _chapterPages!.pages.length;
    // "Selesai" harus berarti ujung bab yang tersimpan. Yang dipakai untuk resume
    // dan untuk badge riwayat adalah pasangan page/totalPages ini, jadi kalau
    // pemanggil menyatakan bab selesai, jangan percaya anchor yang bisa saja
    // tertinggal 1-2 halaman di halaman kredit/promo yang pendek.
    if (markAsCompleted && pageListLen > 0 && anchorPageIndex < pageListLen - 1) {
      anchorPageIndex = pageListLen - 1;
      pageRatio = 1.0;
    }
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
      scrollOffset: 0,
      percent: totalProgress,
      totalChapters: totalChs > 0 ? totalChs : null,
      chapterNumber: chIdx >= 0
          ? (chIdx + 1).toDouble()
          : (_currentChapter.chapterNumber ?? 1.0),
      pageHeights: null,
    );

    // Otomatis tandai bab saat ini dan seluruh bab sebelumnya sebagai sudah dibaca,
    // serta ubah bab-bab setelahnya menjadi unread jika membaca ulang bab sebelumnya (persis seperti Kotatsu)
    if (_chapters.isNotEmpty) {
      final isCompleted = totalProgress != null && totalProgress >= 0.999;
      final syncKey = '${_currentChapter.slug}_${chIdx}_$isCompleted';
      if (isClosing || markAsCompleted || _lastSyncedReadKey != syncKey) {
        _lastSyncedReadKey = syncKey;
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
    }

    // Simpan sesi reader aktif secara real-time HANYA jika reader sedang aktif dan TIDAK sedang ditutup/exit
    if (!isClosing && !_isExiting && mounted) {
      final serializedChapters = _cachedChaptersJson ??=
          _chapters.map((c) => c.toJson()).toList(growable: false);
      LocalStorage.saveActiveReaderSession({
        'source': widget.source,
        'mangaSlug': widget.mangaSlug,
        'mangaTitle': widget.mangaTitle,
        'cover': widget.cover,
        'chapter': _currentChapter.toJson(),
        'chapters': serializedChapters,
        'page': _currentPageIndex + 1,
        'pageOffset': pageOffset,
        'pageOffsetRatio': pageRatio,
        'scrollOffset': 0,
        'pageHeights': null,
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
    // setelah halaman ter-render G�� tidak boleh biarkan offset lama
    // karena chapter baru belum punya halaman di offset tersebut.
    _currentPageIndex = 0;
    _currentPageNotifier.value = 0;
    if (_readerMode != ReaderMode.webtoon) {
      _mangaPageViewController.moveToPage(0);
    }

    _update(() {
      _currentChapter = prev;
    });
    _loadChapterPages();
  }

  void _goToNextChapter() {
    _recordSessionStats(chapterCompleted: true);
    final next = _nextChapter;
    if (next == null) {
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
    });
    if (_readerMode != ReaderMode.webtoon) {
      _mangaPageViewController.moveToPage(0);
    }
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
    if (_readerMode != ReaderMode.webtoon) {
      _mangaPageViewController.moveToPage(0);
    }
    _update(() {
      _currentChapter = targetChapter;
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
      _prefetchNextPages(clampedIndex);
      _precacheSurroundingPages(clampedIndex);
      final targetItem = _isDualPageActive
          ? _spreadIndexForPage(clampedIndex, _currentSpreads)
          : clampedIndex;
      _mangaPageViewController.moveToPage(targetItem);
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  void _scrollToWebtoonPage(int targetIndex) {
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) return;
    final clampedIndex = targetIndex.clamp(0, pages.length - 1);
    _isSliderDragging = false;
    _cancelWebtoonResume();
    _lastWebtoonAnchorPage = null;
    _lastWebtoonPageRatio = null;
    _lastWebtoonPageOffset = 0.0;
    _currentPageIndex = clampedIndex;
    _currentPageNotifier.value = clampedIndex;
    _precacheSurroundingPages(clampedIndex);
    _prefetchNextPages(clampedIndex);

    // Keep the viewport and slider pinned to clampedIndex while images
    // at/above clampedIndex finish downloading and decoding.
    final isLastPage = clampedIndex == pages.length - 1;
    _resumePending = true;
    _applyingResume = true;
    _resumeFollowAnchor = true;
    _resumeAnchorScheduled = false;
    _resumeFrameTries = 0;
    _lastResumeObservedTop = null;
    _lastResumeAppliedDelta = null;
    _resumeToEnd = isLastPage;
    _resumeFromSlider = true;
    _resumePageIndex = clampedIndex;
    _resumePageOffset = 0.0;
    _resumeRatio = isLastPage ? 1.0 : 0.0;

    if (isLastPage) {
      _mangaPageViewController.moveToProgress(1.0);
    } else {
      _mangaPageViewController.moveToPage(clampedIndex);
    }
    WidgetsBinding.instance.ensureVisualUpdate();
    _resumeSettleTimer?.cancel();
    _resumeSettleTimer = Timer(const Duration(seconds: 10), () {
      if (mounted && _resumeFollowAnchor && !_isExiting) {
        _finishWebtoonResume();
      }
    });
    _scheduleWebtoonResumeAnchor();
  }
}
