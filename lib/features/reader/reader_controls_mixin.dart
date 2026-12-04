part of 'manga_reader_screen.dart';

extension ReaderControlsMethods on _MangaReaderScreenState {
  void _updateClock() {
    if (!mounted) return;
    _currentTimeNotifier.value = DateFormat('HH.mm').format(DateTime.now());
  }

  Future<void> _getBatteryLevel() async {
    try {
      final int level = await _MangaReaderScreenState._deviceChannel.invokeMethod('getBatteryLevel');
      if (mounted) {
        _batteryLevelNotifier.value = level >= 0 ? level : null;
      }
    } catch (_) {}
  }

  void _applyOrientation(String setting) {
    _orientationSetting = setting;
    if (setting == 'landscape') {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else if (setting == 'portrait') {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    } else {
      // 'system' or 'sensor': ikuti sensor accelerometer perangkat
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
  }

  void _setOrientation(String setting) {
    _applyOrientation(setting);
    LocalStorage.setReaderOrientation(setting);
    _update(() {});
  }

  ReaderMode _parseReaderMode(String mode) {
    switch (mode) {
      case 'paged_ltr': return ReaderMode.pagedLtr;
      case 'paged_rtl': return ReaderMode.pagedRtl;
      case 'vertical':  return ReaderMode.verticalPager;
      default:          return ReaderMode.webtoon;
    }
  }

  String _serializeReaderMode(ReaderMode mode) {
    switch (mode) {
      case ReaderMode.pagedLtr:      return 'paged_ltr';
      case ReaderMode.pagedRtl:      return 'paged_rtl';
      case ReaderMode.verticalPager: return 'vertical';
      case ReaderMode.webtoon:       return 'webtoon';
    }
  }

  // --- Double-Page Spread Engine (Kotatsu Redo) ---
  bool get _isDualPageActive {
    if (!_dualPageInLandscape) return false;
    if (_readerMode != ReaderMode.pagedLtr && _readerMode != ReaderMode.pagedRtl) return false;
    if (!mounted) return false;
    return MediaQuery.orientationOf(context) == Orientation.landscape;
  }

  List<_PageSpread> get _currentSpreads {
    final count = _chapterPages?.pages.length ?? 0;
    return _buildSpreads(count, _isDualPageActive, _shiftFirstPageCover);
  }

  List<_PageSpread> _buildSpreads(int totalPages, bool isDualActive, bool shiftFirstPage) {
    if (totalPages <= 0) return const [];
    if (!isDualActive || totalPages <= 1) {
      return List.generate(totalPages, (i) => _PageSpread(i));
    }

    final spreads = <_PageSpread>[];
    int startIdx = 0;

    if (shiftFirstPage) {
      spreads.add(const _PageSpread(0));
      startIdx = 1;
    }

    for (int i = startIdx; i < totalPages; i += 2) {
      if (i + 1 < totalPages) {
        spreads.add(_PageSpread(i, i + 1));
      } else {
        spreads.add(_PageSpread(i));
      }
    }

    return spreads;
  }

  int _spreadIndexForPage(int pageIndex, List<_PageSpread> spreads) {
    if (spreads.isEmpty) return 0;
    for (int i = 0; i < spreads.length; i++) {
      if (spreads[i].firstIndex == pageIndex || spreads[i].secondIndex == pageIndex) {
        return i;
      }
    }
    return pageIndex.clamp(0, spreads.length - 1);
  }

  String _formatPageDisplay(int pageIndex, int totalPages) {
    if (_isLoading) return '...';
    if (!_isDualPageActive) return '${pageIndex + 1}';
    final spreads = _currentSpreads;
    final spreadIdx = _spreadIndexForPage(pageIndex, spreads);
    if (spreadIdx < 0 || spreadIdx >= spreads.length) return '${pageIndex + 1}';
    final spread = spreads[spreadIdx];
    if (spread.isDual) {
      final pFirst = spread.firstIndex + 1;
      final pSecond = spread.secondIndex! + 1;
      return '$pFirst-$pSecond';
    }
    return '${spread.firstIndex + 1}';
  }

  // --- Auto Scroll Engine ---
  void _startAutoScroll() {
    _stopAutoScroll();
    if (!_autoScrollEnabled || _isAutoScrollPaused) return;

    if (_readerMode == ReaderMode.webtoon) {
      _lastTickerElapsed = Duration.zero;
      _autoScrollTicker = createTicker((Duration elapsed) {
        if (!mounted || !_autoScrollEnabled || _isAutoScrollPaused) {
          _stopAutoScroll();
          return;
        }
        if (_lastTickerElapsed == Duration.zero) {
          _lastTickerElapsed = elapsed;
          return;
        }
        final double dt = (elapsed - _lastTickerElapsed).inMicroseconds / 1000000.0;
        _lastTickerElapsed = elapsed;
        if (dt <= 0.0 || dt > 0.1) return;

        if (_scrollController.hasClients) {
          final maxExtent = _scrollController.position.maxScrollExtent;
          final current = _scrollController.offset;
          // Calibrate pixels per second matching Kotatsu ScrollTimer formula
          final pixelsPerSecond = _autoScrollSpeed * 115.0;
          final step = pixelsPerSecond * dt;
          if (current + step >= maxExtent) {
            _stopAutoScroll();
            _goToNextChapter();
          } else {
            _scrollController.jumpTo(current + step);
          }
        }
      });
      _autoScrollTicker!.start();
    } else {
      final ms = (4000 / _autoScrollSpeed).clamp(1000, 15000).toInt();
      _autoScrollTimer = Timer.periodic(Duration(milliseconds: ms), (timer) {
        if (!mounted || !_autoScrollEnabled || _isAutoScrollPaused) {
          timer.cancel();
          return;
        }
        if (_chapterPages != null && _currentPageIndex < _chapterPages!.pages.length - 1) {
          final nextIndex = _currentPageIndex + 1;
          if (_pageController.hasClients) {
            _pageController.animateToPage(
              nextIndex,
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
            );
          } else {
            _jumpToPage(nextIndex);
          }
        } else {
          timer.cancel();
          _goToNextChapter();
        }
      });
    }
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    _autoScrollTicker?.stop();
    _autoScrollTicker?.dispose();
    _autoScrollTicker = null;
    _lastTickerElapsed = Duration.zero;
  }

  void _scheduleAutoHideControls({Duration duration = const Duration(seconds: 3)}) {
    _controlsAutoHideTimer?.cancel();
    if (!_showControls || _isPopupMenuOpen) return;
    _controlsAutoHideTimer = Timer(duration, () {
      if (mounted && _showControls && !_isSliderDragging && !_showAutoScrollPanel && !_isPopupMenuOpen) {
        _hideControls();
      }
    });
  }

  void _hideControls() {
    if (!_showControls || _isPopupMenuOpen) return;
    _controlsAutoHideTimer?.cancel();
    _update(() => _showControls = false);
    _hideStatusBarNow();
  }

  void _toggleControls() {
    _controlsAutoHideTimer?.cancel();
    final showing = !_showControls;
    _update(() => _showControls = showing);
    // Tampilkan status bar saat controls muncul, sembunyikan saat hidden
    if (showing) {
      _statusBarAutoHideTimer?.cancel();
      _MangaReaderScreenState._deviceChannel.invokeMethod('setReaderImmersive', {'enable': false});
      if (!_resumePending && !_applyingResume) {
        _saveProgress(); // Kotatsu openMenu() behavior: commit current reading position when controls appear
      }
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: [SystemUiOverlay.top],
      );
      // Auto-hide controls setelah 3 detik jika tidak disentuh
      _scheduleAutoHideControls(duration: const Duration(seconds: 3));
    } else {
      _hideStatusBarNow();
    }
  }

  void _handleReaderTap(TapUpDetails details) {
    if (_showControls) {
      _toggleControls();
      return;
    }

    _hideStatusBarNow();

    if (!_tapNavigationEnabled) {
      _toggleControls();
      return;
    }

    final screenWidth = MediaQuery.of(context).size.width;
    final x = details.globalPosition.dx;

    // Kotatsu 3-Zone Tap Navigation:
    // Sisi Kiri (28%): Prev page / Scroll up
    // Sisi Tengah (44%): Munculkan Menu / Controls
    // Sisi Kanan (28%): Next page / Scroll down
    final isRtl = _readerMode == ReaderMode.pagedRtl;
    final leftThreshold = screenWidth * 0.28;
    final rightThreshold = screenWidth * 0.72;

    if (x < leftThreshold) {
      if (isRtl) {
        _navigateForward();
      } else {
        _navigateBackward();
      }
    } else if (x > rightThreshold) {
      if (isRtl) {
        _navigateBackward();
      } else {
        _navigateForward();
      }
    } else {
      _toggleControls();
    }
  }

  void _navigateForward() {
    if (_readerMode == ReaderMode.webtoon) {
      if (!_scrollController.hasClients) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      final current = _scrollController.offset;

      // Jika sudah berada di ujung bawah (dalam 20px), tap berikutnya membuka bab selanjutnya
      if (current >= maxExtent - 20) {
        _goToNextChapter();
        return;
      }

      final step = MediaQuery.of(context).size.height * 0.85;
      final base = (_targetScrollOffset != null && (_targetScrollOffset! - current).abs() < step * 2.5)
          ? _targetScrollOffset!
          : current;
      final target = (base + step).clamp(0.0, maxExtent);
      _targetScrollOffset = target;

      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 300),
        curve: Curves.decelerate,
      ).then((_) {
        if (_targetScrollOffset == target) {
          _targetScrollOffset = null;
        }
      }).catchError((_) {});
    } else {
      if (!_pageController.hasClients) return;
      final totalPages = _chapterPages?.pages.length ?? 0;
      if (totalPages == 0) return;

      final isDual = _isDualPageActive;
      final spreads = isDual ? _currentSpreads : null;
      final totalItems = isDual ? (spreads?.length ?? 0) : totalPages;
      final currentItem = isDual
          ? (spreads != null ? _spreadIndexForPage(_currentPageIndex, spreads) : 0)
          : _currentPageIndex;

      final base = _targetPageIndex ?? currentItem;
      if (base < totalItems - 1) {
        final target = base + 1;
        _targetPageIndex = target;
        _pageController.animateToPage(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutQuad,
        ).then((_) {
          if (_targetPageIndex == target) {
            _targetPageIndex = null;
          }
        }).catchError((_) {});
      } else {
        _goToNextChapter();
      }
    }
  }

  void _navigateBackward() {
    if (_readerMode == ReaderMode.webtoon) {
      if (!_scrollController.hasClients) return;
      final current = _scrollController.offset;

      // Jika sudah di puncak paling atas (dalam 20px), tap backward membuka bab sebelumnya
      if (current <= 20) {
        _goToPreviousChapter(startAtEnd: true);
        return;
      }

      final step = MediaQuery.of(context).size.height * 0.85;
      final base = (_targetScrollOffset != null && (_targetScrollOffset! - current).abs() < step * 2.5)
          ? _targetScrollOffset!
          : current;
      final target = (base - step).clamp(0.0, _scrollController.position.maxScrollExtent);
      _targetScrollOffset = target;

      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 300),
        curve: Curves.decelerate,
      ).then((_) {
        if (_targetScrollOffset == target) {
          _targetScrollOffset = null;
        }
      }).catchError((_) {});
    } else {
      if (!_pageController.hasClients) return;
      final totalPages = _chapterPages?.pages.length ?? 0;
      if (totalPages == 0) return;

      final isDual = _isDualPageActive;
      final spreads = isDual ? _currentSpreads : null;
      final currentItem = isDual
          ? (spreads != null ? _spreadIndexForPage(_currentPageIndex, spreads) : 0)
          : _currentPageIndex;

      final base = _targetPageIndex ?? currentItem;
      if (base > 0) {
        final target = base - 1;
        _targetPageIndex = target;
        _pageController.animateToPage(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutQuad,
        ).then((_) {
          if (_targetPageIndex == target) {
            _targetPageIndex = null;
          }
        }).catchError((_) {});
      } else {
        _goToPreviousChapter(startAtEnd: true);
      }
    }
  }

  Future<File?> _resolveCurrentPageFile() async {
    if (_chapterPages == null || _chapterPages!.pages.isEmpty) return null;
    final pageIndex = _currentPageIndex.clamp(0, _chapterPages!.pages.length - 1);
    final page = _chapterPages!.pages[pageIndex];
    final pageUrl = page.url.trim();
    if (pageUrl.isEmpty) return null;

    try {
      final fileInfo = await DefaultCacheManager().getFileFromCache(pageUrl);
      if (fileInfo?.file != null && fileInfo!.file.existsSync()) {
        return fileInfo.file;
      }
      return await DefaultCacheManager().getSingleFile(pageUrl);
    } catch (e) {
      debugPrint('Error downloading page: $e');
      return null;
    }
  }

  Future<void> _saveCurrentPageToGallery() async {
    if (_isSavingPage) return;
    if (_chapterPages == null || _chapterPages!.pages.isEmpty) {
      _messengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text('Halaman belum siap')),
      );
      return;
    }

    _update(() => _isSavingPage = true);
    _messengerKey.currentState?.showSnackBar(
      const SnackBar(
        content: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            ),
            SizedBox(width: 12),
            Text('Menyimpan halaman ke galeri...'),
          ],
        ),
        duration: Duration(seconds: 1),
      ),
    );

    try {
      final file = await _resolveCurrentPageFile();
      if (file == null || !file.existsSync()) {
        if (!mounted) return;
        _messengerKey.currentState?.showSnackBar(
          const SnackBar(content: Text('Gagal mengambil gambar halaman')),
        );
        return;
      }

      final pageNum = _currentPageIndex + 1;
      final cleanTitle = widget.mangaTitle
          .replaceAll(RegExp(r'[^\w\s\.-]'), '')
          .trim()
          .replaceAll(RegExp(r'\s+'), '_');
      final cleanCh = _currentChapter.title
          .replaceAll(RegExp(r'[^\w\s\.-]'), '')
          .trim()
          .replaceAll(RegExp(r'\s+'), '_');
      final title = '${cleanTitle}_${cleanCh}_P$pageNum';

      final res = await _MangaReaderScreenState._deviceChannel.invokeMethod('saveImageToGallery', {
        'filePath': file.path,
        'title': title,
      });

      if (!mounted) return;
      if (res != null) {
        HapticFeedback.lightImpact();
        _messengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Color(0xFF8AB4F8), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Halaman $pageNum tersimpan di Galeri (Pictures/Yomika)'),
                ),
              ],
            ),
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
            backgroundColor: const Color(0xFF232832),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      } else {
        _messengerKey.currentState?.showSnackBar(
          const SnackBar(content: Text('Gagal menyimpan gambar')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      _messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text('Terjadi kesalahan: $e')),
      );
    } finally {
      if (mounted) _update(() => _isSavingPage = false);
    }
  }

  Future<void> _shareCurrentPage() async {
    if (_isSharingPage) return;
    if (_chapterPages == null || _chapterPages!.pages.isEmpty) {
      _messengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text('Halaman belum siap')),
      );
      return;
    }

    _update(() => _isSharingPage = true);
    _messengerKey.currentState?.showSnackBar(
      const SnackBar(
        content: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            ),
            SizedBox(width: 12),
            Text('Menyiapkan gambar untuk dibagikan...'),
          ],
        ),
        duration: Duration(seconds: 1),
      ),
    );

    try {
      final file = await _resolveCurrentPageFile();
      if (file == null || !file.existsSync()) {
        if (!mounted) return;
        _messengerKey.currentState?.showSnackBar(
          const SnackBar(content: Text('Gagal mengambil gambar halaman')),
        );
        return;
      }

      final pageNum = _currentPageIndex + 1;
      final tempDir = await getTemporaryDirectory();
      final cleanTitle = widget.mangaTitle
          .replaceAll(RegExp(r'[^\w\s\.-]'), '')
          .trim()
          .replaceAll(RegExp(r'\s+'), '_');
      final tempFile = File('${tempDir.path}/${cleanTitle}_p$pageNum.jpg');
      await file.copy(tempFile.path);

      final shareText = '${widget.mangaTitle} - ${_currentChapter.title} (Hal. $pageNum)';
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(tempFile.path, mimeType: 'image/jpeg', name: '${cleanTitle}_p$pageNum.jpg')],
          text: shareText,
          subject: shareText,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text('Gagal membagikan: $e')),
      );
    } finally {
      if (mounted) _update(() => _isSharingPage = false);
    }
  }

  void _showAutoScrollPanelOverlay() {
    _controlsAutoHideTimer?.cancel();
    _update(() => _showAutoScrollPanel = true);
  }

  void _hideAutoScrollPanel() {
    if (!_showAutoScrollPanel) return;
    _update(() => _showAutoScrollPanel = false);
    _scheduleAutoHideControls(duration: const Duration(seconds: 3));
  }

  // --- Chapter List Bottom Sheet ---
  Future<void> _showChapterListBottomSheet() async {
    _controlsAutoHideTimer?.cancel();
    if (_autoScrollEnabled) {
      _stopAutoScroll();
    }
    final theme = Theme.of(context);
    final cleanMangaSlug = widget.mangaSlug
        .trim()
        .replaceAll(RegExp(r'^/+|/+$'), '')
        .replaceFirst(RegExp(r'^manga/', caseSensitive: false), '')
        .replaceAll(RegExp(r'^/+|/+$'), '');
    final effectiveMangaSlug = cleanMangaSlug.isNotEmpty ? cleanMangaSlug : widget.mangaSlug;

    if (_chapters.length <= 1) {
      _fetchFullChapterList();
    }

    bool isDescending = true;
    String searchQuery = '';
    final searchController = TextEditingController();

    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      elevation: 0,
      isScrollControlled: true,
      sheetAnimationStyle: AnimationStyle(
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
        duration: const Duration(milliseconds: 300),
        reverseDuration: const Duration(milliseconds: 250),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          minChildSize: 0.4,
          maxChildSize: 0.94,
          snap: true,
          snapSizes: const [0.65, 0.94],
          expand: false,
          builder: (context, scrollController) {
            return PredictiveBackBottomSheet(
              child: Material(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                clipBehavior: Clip.antiAlias,
                child: StatefulBuilder(
                  builder: (context, setSheetState) {
                    final readChapterSlugs = LocalStorage.getReadChapters(
                      effectiveMangaSlug,
                      source: widget.source,
                    ).toSet();

                    List<Chapter> filteredList = _chapters.where((c) {
                      if (searchQuery.trim().isEmpty) return true;
                      final q = searchQuery.trim().toLowerCase();
                      final titleMatch = c.title.toLowerCase().contains(q);
                      final numMatch = c.chapterNumber?.toString().contains(q) ?? false;
                      final slugMatch = c.slug.toLowerCase().contains(q);
                      return titleMatch || numMatch || slugMatch;
                    }).toList();

                    if (isDescending) {
                      filteredList = filteredList.reversed.toList();
                    }

                    return SafeArea(
                      top: false,
                      child: Column(
                        children: [
                          // Handle Bar
                          Padding(
                            padding: const EdgeInsets.only(top: 12, bottom: 8),
                            child: Center(
                              child: Container(
                                width: 32,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),

                          // Header
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Daftar Chapter',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                          color: theme.colorScheme.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${_chapters.length} chapter tersedia',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: theme.colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                // Sort button
                                IconButton(
                                  icon: Icon(
                                    isDescending ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                                    size: 20,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                  tooltip: isDescending ? 'Urutan: Terbaru ke Terlama' : 'Urutan: Terlama ke Terbaru',
                                  onPressed: () {
                                    setSheetState(() {
                                      isDescending = !isDescending;
                                    });
                                  },
                                ),

                                // Close button
                                IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 20),
                                  onPressed: () => Navigator.pop(context),
                                ),
                              ],
                            ),
                          ),

                          // Search Bar
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                            child: TextField(
                              controller: searchController,
                              style: TextStyle(fontSize: 14, color: theme.colorScheme.onSurface),
                              decoration: InputDecoration(
                                hintText: 'Cari chapter...',
                                hintStyle: TextStyle(
                                  fontSize: 14,
                                  color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                                ),
                                prefixIcon: Icon(
                                  Icons.search_rounded,
                                  size: 20,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                suffixIcon: searchQuery.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(Icons.clear_rounded, size: 18),
                                        onPressed: () {
                                          searchController.clear();
                                          setSheetState(() => searchQuery = '');
                                        },
                                      )
                                    : null,
                                filled: true,
                                fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                              onChanged: (val) {
                                setSheetState(() => searchQuery = val);
                              },
                            ),
                          ),

                          const Divider(height: 1),

                          // Chapters List
                          Expanded(
                            child: filteredList.isEmpty
                                ? Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(24),
                                      child: Text(
                                        searchQuery.isNotEmpty
                                            ? 'Chapter tidak ditemukan'
                                            : 'Tidak ada chapter',
                                        style: TextStyle(
                                          color: theme.colorScheme.onSurfaceVariant,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  )
                                : ListView.builder(
                                    controller: scrollController,
                                    itemCount: filteredList.length,
                                    itemBuilder: (context, index) {
                                      final ch = filteredList[index];
                                      final isCurrent = ch.slug == _currentChapter.slug ||
                                          (ch.chapter.isNotEmpty && ch.chapter == _currentChapter.chapter);

                                      final cleanSlug = ch.slug.trim().replaceAll(RegExp(r'^/+|/+$'), '');
                                      final hashSlug = SyncService.hashSlug(ch.slug).toString();
                                      final isRead = readChapterSlugs.contains(ch.slug) ||
                                          readChapterSlugs.contains(cleanSlug) ||
                                          readChapterSlugs.contains(ch.chapter) ||
                                          readChapterSlugs.contains(hashSlug);

                                      return ListTile(
                                        dense: true,
                                        selected: isCurrent,
                                        selectedTileColor: theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        leading: CircleAvatar(
                                          radius: 14,
                                          backgroundColor: isCurrent
                                              ? theme.colorScheme.primary
                                              : (isRead
                                                  ? theme.colorScheme.surfaceContainerHigh.withValues(alpha: 0.7)
                                                  : theme.colorScheme.surfaceContainerHigh),
                                          child: Icon(
                                            isCurrent
                                                ? Icons.auto_stories_rounded
                                                : (isRead ? Icons.check_rounded : Icons.menu_book_outlined),
                                            size: 14,
                                            color: isCurrent
                                                ? theme.colorScheme.onPrimary
                                                : (isRead
                                                    ? theme.colorScheme.primary
                                                    : theme.colorScheme.onSurfaceVariant),
                                          ),
                                        ),
                                        title: Text(
                                          ch.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: isCurrent ? FontWeight.bold : FontWeight.w500,
                                            color: isCurrent
                                                ? theme.colorScheme.primary
                                                : (isRead
                                                    ? theme.colorScheme.onSurface.withValues(alpha: 0.5)
                                                    : theme.colorScheme.onSurface),
                                          ),
                                        ),
                                        subtitle: ch.chapterSubtitle != null
                                            ? Text(
                                                ch.chapterSubtitle!,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: isCurrent
                                                      ? theme.colorScheme.primary.withValues(alpha: 0.8)
                                                      : (isRead
                                                          ? theme.colorScheme.onSurface.withValues(alpha: 0.4)
                                                          : theme.colorScheme.onSurfaceVariant),
                                                ),
                                              )
                                            : null,
                                        trailing: isCurrent
                                            ? Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: theme.colorScheme.primaryContainer,
                                                  borderRadius: BorderRadius.circular(12),
                                                ),
                                                child: Text(
                                                  'Sedang Dibaca',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: theme.colorScheme.onPrimaryContainer,
                                                  ),
                                                ),
                                              )
                                            : null,
                                        onTap: () {
                                          Navigator.pop(context);
                                          if (!isCurrent) {
                                            _jumpToChapter(ch);
                                          }
                                        },
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            );
          },
        );
      },
    );
    searchController.dispose();
    if (mounted) {
      _scheduleAutoHideControls(duration: const Duration(seconds: 3));
    }
  }

  // --- Ganti URL Gambar Halaman ---
  void _showSwitchPageUrlDialog() {
    if (_chapterPages == null || _chapterPages!.pages.isEmpty) return;
    final pageIdx = _currentPageIndex.clamp(0, _chapterPages!.pages.length - 1);
    final page = _chapterPages!.pages[pageIdx];
    final theme = Theme.of(context);

    final proxyUrl = page.url.trim();
    final directUrl = page.directUrl?.trim() ?? '';
    final hasProxy = proxyUrl.isNotEmpty;
    final hasDirect = directUrl.isNotEmpty && directUrl != proxyUrl;

    if (!hasProxy && !hasDirect) {
      _messengerKey.currentState?.showSnackBar(const SnackBar(
        content: Text('Tidak ada URL alternatif untuk halaman ini'),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1D24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'URL Gambar ΓÇö Hal. ${pageIdx + 1}',
          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Pilih URL yang digunakan untuk memuat gambar halaman ini:',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 16),
            if (hasProxy)
              _buildUrlOption(
                ctx: ctx,
                label: 'Proxy URL (default)',
                url: proxyUrl,
                isActive: page.url == proxyUrl,
                icon: Icons.cloud_outlined,
                theme: theme,
                onTap: () {
                  Navigator.pop(ctx);
                  _forcePageUrl(pageIdx, proxyUrl);
                },
              ),
            if (hasDirect) ...[
              const SizedBox(height: 10),
              _buildUrlOption(
                ctx: ctx,
                label: 'Direct URL',
                url: directUrl,
                isActive: page.url == directUrl,
                icon: Icons.link_rounded,
                theme: theme,
                onTap: () {
                  Navigator.pop(ctx);
                  _forcePageUrl(pageIdx, directUrl);
                },
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup', style: TextStyle(color: Colors.white54)),
          ),
        ],
      ),
    );
  }

  Widget _buildUrlOption({
    required BuildContext ctx,
    required String label,
    required String url,
    required bool isActive,
    required IconData icon,
    required ThemeData theme,
    required VoidCallback onTap,
  }) {
    final shortUrl = url.length > 60 ? '${url.substring(0, 57)}...' : url;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isActive
              ? theme.colorScheme.primary.withValues(alpha: 0.15)
              : const Color(0xFF2A2730),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isActive ? theme.colorScheme.primary : const Color(0xFF3E3B48),
            width: isActive ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: isActive ? theme.colorScheme.primary : Colors.white54),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: isActive ? theme.colorScheme.primary : Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (isActive) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Aktif',
                            style: TextStyle(
                              color: theme.colorScheme.primary,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    shortUrl,
                    style: const TextStyle(color: Colors.white38, fontSize: 10.5),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Paksa halaman [pageIdx] menggunakan [newUrl] dengan meng-override field url
  /// di chapterPages dan clear cache agar gambar di-reload dari URL baru.
  void _forcePageUrl(int pageIdx, String newUrl) {
    if (_chapterPages == null) return;
    final pages = _chapterPages!.pages;
    if (pageIdx < 0 || pageIdx >= pages.length) return;

    final oldUrl = pages[pageIdx].url;
    if (oldUrl == newUrl) return;

    // Evict cache URL lama agar tidak dipakai lagi
    _evictPageCache(oldUrl);

    // Buat list pages baru dengan URL diupdate
    final newPages = List<MangaPage>.from(pages);
    newPages[pageIdx] = MangaPage(
      page: pages[pageIdx].page,
      url: newUrl,
      directUrl: pages[pageIdx].directUrl,
      proxyUrl: pages[pageIdx].proxyUrl,
    );

    _update(() {
      _chapterPages = ChapterPages(
        manga: _chapterPages!.manga,
        chapter: _chapterPages!.chapter,
        totalPages: _chapterPages!.totalPages,
        pages: newPages,
        referer: _chapterPages!.referer,
      );
      // Reset retry counter dan loaded state untuk halaman ini
      _loadedPages.remove(pageIdx);
      _failedPageIndices.remove(pageIdx);
      _pageRetryCounters[pageIdx] = (_pageRetryCounters[pageIdx] ?? 0) + 1;
      _globalRetryCounter++;
    });
  }

  // --- Reader Settings Bottom Sheet ---
  void _showReaderSettingsSheet() async {
    _controlsAutoHideTimer?.cancel();
    final isSoftkomik = widget.source.trim().toLowerCase() == 'softkomik';
    final isShinigami = widget.source.trim().toLowerCase() == 'shinigami';

    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      elevation: 0,
      isScrollControlled: true,
      sheetAnimationStyle: AnimationStyle(
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
        duration: const Duration(milliseconds: 300),
        reverseDuration: const Duration(milliseconds: 250),
      ),
      builder: (context) {
        final theme = Theme.of(context);
        return DraggableScrollableSheet(
          initialChildSize: 0.52,
          minChildSize: 0.35,
          maxChildSize: 0.92,
          snap: true,
          snapSizes: const [0.52, 0.92],
          expand: false,
          builder: (context, scrollController) {
            return PredictiveBackBottomSheet(
              child: Material(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                clipBehavior: Clip.antiAlias,
                child: StatefulBuilder(
                  builder: (context, setSheetState) {
                    return SafeArea(
                      top: false,
                      child: SingleChildScrollView(
                        controller: scrollController,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Center(
                              child: Container(
                                width: 32,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),

                      if (isSoftkomik) ...[
                        Text(
                          'CDN / Server gambar',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(value: 'cdn1', label: Text('CDN 1')),
                              ButtonSegment(value: 'cdn2', label: Text('CDN 2')),
                              ButtonSegment(value: 'cdn3', label: Text('CDN 3')),
                            ],
                            selected: {_activeCdn},
                            showSelectedIcon: false,
                            expandedInsets: EdgeInsets.zero,
                            style: SegmentedButton.styleFrom(
                              selectedBackgroundColor: theme.colorScheme.secondaryContainer,
                              selectedForegroundColor: theme.colorScheme.onSecondaryContainer,
                            ),
                            onSelectionChanged: (s) {
                              final sel = s.first;
                              _update(() => _activeCdn = sel);
                              setSheetState(() {});
                              LocalStorage.setReaderCdn(sel);
                              _loadChapterPages();
                            },
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],

                      if (isShinigami) ...[
                        Text(
                          'Server gambar',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<int>(
                            segments: const [
                              ButtonSegment(value: 1, label: Text('Server 1')),
                              ButtonSegment(value: 2, label: Text('Server 2')),
                              ButtonSegment(value: 3, label: Text('Server 3')),
                              ButtonSegment(value: 4, label: Text('Server 4')),
                            ],
                            selected: {_activeServer},
                            showSelectedIcon: false,
                            expandedInsets: EdgeInsets.zero,
                            style: SegmentedButton.styleFrom(
                              selectedBackgroundColor: theme.colorScheme.secondaryContainer,
                              selectedForegroundColor: theme.colorScheme.onSecondaryContainer,
                            ),
                            onSelectionChanged: (s) {
                              final sel = s.first;
                              _update(() => _activeServer = sel);
                              setSheetState(() {});
                              LocalStorage.setShinigamiServer(sel);
                              _loadChapterPages();
                            },
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],

                      Text(
                        'Mode baca',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildReaderModeSelector(setSheetState),
                      Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 8),
                        child: Text(
                          'Konfigurasi yang dipilih akan diingat untuk manga ini',
                          style: TextStyle(
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Divider(
                        color: theme.colorScheme.outline.withValues(alpha: 0.2),
                        height: 16,
                      ),
                      Text(
                        'Orientasi layar',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(
                              value: 'portrait',
                              icon: Icon(Icons.stay_current_portrait_rounded, size: 18),
                              label: Text('Potret'),
                            ),
                            ButtonSegment(
                              value: 'system',
                              icon: Icon(Icons.screen_rotation_rounded, size: 18),
                              label: Text('Sensor'),
                            ),
                            ButtonSegment(
                              value: 'landscape',
                              icon: Icon(Icons.stay_current_landscape_rounded, size: 18),
                              label: Text('Lanskap'),
                            ),
                          ],
                          selected: {_orientationSetting},
                          showSelectedIcon: false,
                          expandedInsets: EdgeInsets.zero,
                          style: SegmentedButton.styleFrom(
                            selectedBackgroundColor: theme.colorScheme.secondaryContainer,
                            selectedForegroundColor: theme.colorScheme.onSecondaryContainer,
                          ),
                          onSelectionChanged: (s) {
                            final sel = s.first;
                            _setOrientation(sel);
                            setSheetState(() {});
                          },
                        ),
                      ),
                      const SizedBox(height: 12),

                      if (_readerMode == ReaderMode.pagedLtr || _readerMode == ReaderMode.pagedRtl) ...[
                        _buildSettingsListTile(
                          icon: Icons.menu_book_rounded,
                          title: 'Halaman ganda di mode lanskap',
                          subtitle: 'Tampilkan 2 halaman berdampingan saat rotasi lanskap (seperti buku komik)',
                          trailing: Switch(
                            value: _dualPageInLandscape,
                            onChanged: (val) {
                              _update(() => _dualPageInLandscape = val);
                              setSheetState(() {});
                              LocalStorage.setDualPageInLandscape(val);
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) _jumpToPage(_currentPageIndex);
                              });
                            },
                          ),
                          onTap: () {
                            final newVal = !_dualPageInLandscape;
                            _update(() => _dualPageInLandscape = newVal);
                            setSheetState(() {});
                            LocalStorage.setDualPageInLandscape(newVal);
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) _jumpToPage(_currentPageIndex);
                            });
                          },
                        ),
                        if (_dualPageInLandscape)
                          _buildSettingsListTile(
                            icon: Icons.auto_stories_outlined,
                            title: 'Halaman pertama sebagai sampul',
                            subtitle: 'Halaman 1 tampil sendiri di tengah, halaman selanjutnya berpasangan',
                            trailing: Switch(
                              value: _shiftFirstPageCover,
                              onChanged: (val) {
                                _update(() => _shiftFirstPageCover = val);
                                setSheetState(() {});
                                LocalStorage.setShiftFirstPageCover(val);
                                WidgetsBinding.instance.addPostFrameCallback((_) {
                                  if (mounted) _jumpToPage(_currentPageIndex);
                                });
                              },
                            ),
                            onTap: () {
                              final newVal = !_shiftFirstPageCover;
                              _update(() => _shiftFirstPageCover = newVal);
                              setSheetState(() {});
                              LocalStorage.setShiftFirstPageCover(newVal);
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) _jumpToPage(_currentPageIndex);
                              });
                            },
                          ),
                      ],
                      Divider(
                        color: theme.colorScheme.outline.withValues(alpha: 0.2),
                        height: 16,
                      ),
                      _buildSettingsListTile(
                        icon: Icons.timer_outlined,
                        title: 'Pengguliran otomatis',
                        onTap: () {
                          Navigator.pop(context);
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) _showAutoScrollPanelOverlay();
                          });
                        },
                      ),
                      _buildSettingsListTile(
                        icon: Icons.translate_rounded,
                        title: 'Manga Auto Translator',
                        subtitle: LocalStorage.isAutoTranslateEnabled()
                            ? 'Aktif ΓÇó ${LocalStorage.getTranslatorSourceLang().toUpperCase()} ΓåÆ ${LocalStorage.getTranslatorTargetLang().toUpperCase()}'
                            : 'Terjemahkan balon manga secara offline',
                        trailing: Switch(
                          value: LocalStorage.isAutoTranslateEnabled(),
                          onChanged: (val) {
                            ref.read(autoTranslateEnabledProvider.notifier).setEnabled(val);
                            setSheetState(() {});
                            _update(() {});
                          },
                        ),
                        onTap: () {
                          Navigator.pop(context);
                          TranslationSettingsSheet.show(context);
                        },
                      ),
                      _buildSettingsListTile(
                        icon: Icons.touch_app_rounded,
                        title: 'Navigasi ketukan (Tap Zones)',
                        subtitle: 'Ketuk kiri/kanan untuk geser, tengah untuk menu',
                        trailing: Switch(
                          value: _tapNavigationEnabled,
                          onChanged: (val) {
                            _update(() => _tapNavigationEnabled = val);
                            setSheetState(() {});
                            LocalStorage.setTapNavigationEnabled(val);
                          },
                        ),
                        onTap: () {
                          final newVal = !_tapNavigationEnabled;
                          _update(() => _tapNavigationEnabled = newVal);
                          setSheetState(() {});
                          LocalStorage.setTapNavigationEnabled(newVal);
                        },
                      ),
                      _buildSettingsListTile(
                        icon: Icons.subtitles_outlined,
                        title: 'Notifikasi judul bab',
                        subtitle: 'Tampilkan pop-up judul bab sesaat setelah berpindah bab',
                        trailing: Switch(
                          value: _chapterToastEnabled,
                          onChanged: (val) {
                            _update(() => _chapterToastEnabled = val);
                            setSheetState(() {});
                            LocalStorage.setReaderChapterToastEnabled(val);
                          },
                        ),
                        onTap: () {
                          final newVal = !_chapterToastEnabled;
                          _update(() => _chapterToastEnabled = newVal);
                          setSheetState(() {});
                          LocalStorage.setReaderChapterToastEnabled(newVal);
                        },
                      ),
                      _buildSettingsListTile(
                        icon: Icons.swipe_vertical_rounded,
                        title: 'Gerakan tarik (Pull Gesture)',
                        subtitle: 'Tarik di ujung halaman untuk beralih ke bab sebelumnya / selanjutnya',
                        trailing: Switch(
                          value: _pullGestureEnabled,
                          onChanged: (val) {
                            _update(() => _pullGestureEnabled = val);
                            setSheetState(() {});
                            LocalStorage.setPullGestureEnabled(val);
                          },
                        ),
                        onTap: () {
                          final newVal = !_pullGestureEnabled;
                          _update(() => _pullGestureEnabled = newVal);
                          setSheetState(() {});
                          LocalStorage.setPullGestureEnabled(newVal);
                        },
                      ),
                      Divider(
                        color: theme.colorScheme.outline.withValues(alpha: 0.2),
                        height: 16,
                      ),
                      _buildSettingsListTile(
                        icon: Icons.download_rounded,
                        title: 'Simpan halaman ke galeri',
                        subtitle: 'Simpan gambar halaman ${_currentPageIndex + 1} ke Pictures/Yomika',
                        onTap: () {
                          Navigator.pop(context);
                          _saveCurrentPageToGallery();
                        },
                      ),
                      _buildSettingsListTile(
                        icon: Icons.share_rounded,
                        title: 'Bagikan halaman ini',
                        subtitle: 'Bagikan gambar halaman ${_currentPageIndex + 1} ke aplikasi lain',
                        onTap: () {
                          Navigator.pop(context);
                          _shareCurrentPage();
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
    },
  );
},
);
    if (mounted && _showControls) {
      _scheduleAutoHideControls(duration: const Duration(seconds: 3));
    }
  }
}
