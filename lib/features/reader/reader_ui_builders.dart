part of 'manga_reader_screen.dart';

extension ReaderUiBuilders on _MangaReaderScreenState {
  Widget _buildReaderBody() {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Colors.white),
            SizedBox(height: 16),
            Text('Memuat halaman komik...', style: TextStyle(color: Colors.white70)),
          ],
        ),
      );
    }

    if (_error != null || _chapterPages == null) {
      final chSlug = _currentChapter.slug;
      final cfUrl = chSlug.startsWith('http')
          ? chSlug
          : '${MangaSource.getBaseUrlForSource(widget.source)}/${chSlug.replaceFirst(RegExp(r"^/"), "")}';

      return ErrorView(
        message: _error ?? 'Gagal memuat halaman chapter',
        onRetry: _loadChapterPages,
        cloudflareUrl: cfUrl,
        sourceName: widget.sourceName ?? widget.source,
      );
    }

    final pages = _chapterPages!.pages;
    if (pages.isEmpty) {
      return const Center(
        child: Text('Tidak ada gambar pada chapter ini.', style: TextStyle(color: Colors.white)),
      );
    }

    if (_readerMode == ReaderMode.webtoon) {
      // Konversi mode slider ke direction MangaPageView
      final direction = switch (_readerMode) {
        ReaderMode.webtoon => MangaPageViewDirection.down,
        _ => MangaPageViewDirection.down,
      };

      return Stack(
        children: [
          Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _cancelWebtoonResume(),
            child: KeyedSubtree(
              key: _webtoonViewportKey,
              child: MangaPageView(
                key: ValueKey('mpv_${_currentChapter.slug}'),
                controller: _mangaPageViewController,
                mode: MangaPageViewMode.continuous,
                direction: direction,
                pageCount: pages.length,
                options: MangaPageViewOptions(
                  initialPageSize: Size(
                    MediaQuery.sizeOf(context).width,
                    MediaQuery.sizeOf(context).width * 1.4,
                  ),
                  precacheAhead: 2,
                  precacheBehind: 1,
                  mainAxisOverscroll: _pullGestureEnabled && (_hasPreviousChapter || _hasNextChapter),
                  crossAxisOverscroll: false,
                  spacing: 0,
                  padding: EdgeInsets.zero,
                  minZoomLevel: 1.0,
                  maxZoomLevel: 3.5,
                  edgeIndicatorContainerSize: 100.0,
                ),
                pageBuilder: (context, index) =>
                    _buildWebtoonPageImage(pages[index], index),
                onPageChange: (index) {
                  if (!mounted) return;
                  _webtoonRawPageIndex = index;
                  if (_applyingResume) return;
                  final int effectiveIndex;
                  if (pages.isNotEmpty && _isWebtoonAtTop()) {
                    effectiveIndex = 0;
                  } else if (pages.isNotEmpty && _isWebtoonAtBottom()) {
                    effectiveIndex = pages.length - 1;
                  } else {
                    effectiveIndex = index;
                  }
                  if (effectiveIndex != _currentPageIndex) {
                    _currentPageIndex = effectiveIndex;
                    _currentPageNotifier.value = effectiveIndex;
                  }
                  if (!_resumePending && !_isSliderDragging && !_isExiting) {
                    _scheduleSaveProgress();
                  }
                  _scheduleSurroundingPrecache(effectiveIndex);
                },
                onProgressChange: (progress) {
                  if (!mounted) return;
                  if (_resumePending || _applyingResume || _isSliderDragging || _isExiting) {
                    return;
                  }
                  if (pages.isNotEmpty) {
                    int? effectiveIndex;
                    if (_currentPageIndex <= 1 || _webtoonRawPageIndex <= 1 || progress <= 0.02) {
                      if (_isWebtoonAtTop()) {
                        effectiveIndex = 0;
                      } else if (progress < 0.90) {
                        effectiveIndex = _webtoonRawPageIndex.clamp(0, pages.length - 1);
                      }
                    }
                    if (effectiveIndex == null && (progress >= 0.90 || _currentPageIndex == pages.length - 1)) {
                      final atBottom = progress >= 0.998 || _isWebtoonAtBottom();
                      effectiveIndex = atBottom
                          ? pages.length - 1
                          : _webtoonRawPageIndex.clamp(0, pages.length - 1);
                    }
                    if (effectiveIndex != null && effectiveIndex != _currentPageIndex) {
                      _currentPageIndex = effectiveIndex;
                      _currentPageNotifier.value = effectiveIndex;
                    }
                  }
                  _scheduleSaveProgress();
                },
                startEdgeDragIndicatorBuilder: _pullGestureEnabled && _hasPreviousChapter
                    ? (ctx, info) => _buildWebtoonEdgeToast(
                          info: info,
                          readyText: 'Lepas untuk membuka bab sebelumnya',
                          isTop: true,
                        )
                    : null,
                endEdgeDragIndicatorBuilder: _pullGestureEnabled && _hasNextChapter
                    ? (ctx, info) => _buildWebtoonEdgeToast(
                          info: info,
                          readyText: 'Lepas untuk membuka bab selanjutnya',
                          isTop: false,
                        )
                    : null,
                onStartEdgeDrag: _pullGestureEnabled && _hasPreviousChapter
                    ? () => _goToPreviousChapter(startAtEnd: true)
                    : null,
                onEndEdgeDrag: _pullGestureEnabled && _hasNextChapter
                    ? _goToNextChapter
                    : null,
              ),
            ),
          ),
        ],
      );
    }

    final isRtl = _readerMode == ReaderMode.pagedRtl;
    final isVertical = _readerMode == ReaderMode.verticalPager;

    final IconData prevIcon = isVertical
        ? Icons.arrow_upward_rounded
        : (isRtl ? Icons.arrow_forward_rounded : Icons.arrow_back_rounded);
    final IconData nextIcon = isVertical
        ? Icons.arrow_downward_rounded
        : (isRtl ? Icons.arrow_back_rounded : Icons.arrow_forward_rounded);

    final bool isDualActive = _isDualPageActive;
    final List<_PageSpread> spreads = isVertical
        ? List.generate(pages.length, (i) => _PageSpread(i))
        : _buildSpreads(pages.length, isDualActive, _shiftFirstPageCover);

    return Stack(
      children: [
        Listener(
          onPointerDown: (_) => _isUserDragging = true,
          onPointerUp: (_) {
            _isUserDragging = false;
            _handlePullRelease();
          },
          onPointerCancel: (_) {
            _isUserDragging = false;
            _resetPullState();
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: _handleWebtoonScrollNotification,
            child: PageView.builder(
              controller: _pageController,
              reverse: isRtl,
              allowImplicitScrolling: true,
              scrollDirection: isVertical ? Axis.vertical : Axis.horizontal,
              physics: const PageScrollPhysics(parent: ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics())),
              itemCount: spreads.length,
              onPageChanged: (index) {
                if (isDualActive && !isVertical) {
                  final spread = spreads[index.clamp(0, spreads.length - 1)];
                  _currentPageIndex = spread.firstIndex;
                  _currentPageNotifier.value = spread.firstIndex;
                } else {
                  _currentPageIndex = index;
                  _currentPageNotifier.value = index;
                }
                _targetPageIndex = null;
                _scheduleSaveProgress();
                _scheduleSurroundingPrecache(_currentPageIndex);
              },
              itemBuilder: (context, index) {
                final spread = spreads[index];
                if (!spread.isDual) {
                  final p = spread.firstIndex;
                  return _ZoomablePageItem(
                    key: ValueKey('zoom_page_${pages[p].url}'),
                    onLongPress: _showReaderSettingsSheet,
                    child: Center(
                      child: _buildStandardPageImage(pages[p], pageIndex: p),
                    ),
                  );
                } else {
                  final p1 = spread.firstIndex;
                  final p2 = spread.secondIndex!;
                  // Kotatsu Redo Dual Page:
                  // For RTL (Japanese Manga): right page is p1 (earlier), left page is p2 (later)
                  // For LTR (Western/Korean): left page is p1 (earlier), right page is p2 (later)
                  final leftIndex = isRtl ? p2 : p1;
                  final rightIndex = isRtl ? p1 : p2;

                  return _ZoomablePageItem(
                    key: ValueKey('zoom_spread_${pages[leftIndex].url}_${pages[rightIndex].url}'),
                    onLongPress: _showReaderSettingsSheet,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Center(
                            child: _buildStandardPageImage(pages[leftIndex], pageIndex: leftIndex),
                          ),
                        ),
                        Container(
                          width: 1,
                          color: Colors.black.withValues(alpha: 0.6),
                        ),
                        Expanded(
                          child: Center(
                            child: _buildStandardPageImage(pages[rightIndex], pageIndex: rightIndex),
                          ),
                        ),
                      ],
                    ),
                  );
                }
              },
            ),
          ),
        ),

        // Floating Feedback Prev Chapter (Kotatsu Redo)
        Positioned(
          top: MediaQuery.paddingOf(context).top + 16,
          left: 0,
          right: 0,
          child: Center(
            child: _buildPullFeedbackPill(
              progressNotifier: _pullTopNotifier,
              hasTarget: _hasPreviousChapter,
              readyText: 'Lepas untuk membuka bab sebelumnya',
              emptyText: 'Tidak ada bab sebelumnya',
              isTop: true,
              customIcon: prevIcon,
            ),
          ),
        ),

        // Floating Feedback Next Chapter (Kotatsu Redo)
        Positioned(
          bottom: MediaQuery.paddingOf(context).bottom + 24,
          left: 0,
          right: 0,
          child: Center(
            child: _buildPullFeedbackPill(
              progressNotifier: _pullBottomNotifier,
              hasTarget: _hasNextChapter,
              readyText: 'Lepas untuk membuka bab selanjutnya',
              emptyText: 'Tidak ada bab berikutnya',
              isTop: false,
              customIcon: nextIcon,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWebtoonEndTransition() {
    final next = _nextChapter;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 24),
      decoration: const BoxDecoration(
        color: Color(0xFF16151A),
        border: Border(top: BorderSide(color: Color(0xFF2C2A34), width: 1)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF8AB4F8).withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_circle_outline_rounded,
              color: Color(0xFF8AB4F8),
              size: 32,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Selesai: ${_currentChapter.title}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          if (next != null) ...[
            Container(
              margin: const EdgeInsets.symmetric(vertical: 12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF201F26),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF2E2C38)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.menu_book_rounded, size: 16, color: Color(0xFF8AB4F8)),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Selanjutnya: ${next.title}',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF8AB4F8),
                foregroundColor: const Color(0xFF16151A),
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: const Text(
                'Buka Bab Berikutnya',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
              ),
              onPressed: _goToNextChapter,
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.swipe_up_rounded, size: 16, color: Colors.white38),
                const SizedBox(width: 6),
                Text(
                  _pullGestureEnabled
                      ? 'Tarik ke atas untuk memuat bab selanjutnya'
                      : 'Tekan tombol di atas untuk bab berikutnya',
                  style: const TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ],
            ),
          ] else ...[
            const Text(
              'Kamu telah membaca bab paling baru!',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFF363C48)),
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: const Text('Kembali ke Detail', style: TextStyle(fontSize: 13)),
              onPressed: _exitReader,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWebtoonEdgeToast({
    required MangaPageViewEdgeGestureInfo info,
    required String readyText,
    required bool isTop,
  }) {
    if (!_pullGestureEnabled) return const SizedBox.shrink();
    final progress = info.isTriggered ? 1.0 : info.progress.clamp(0.0, 0.99);
    return Align(
      alignment: isTop ? Alignment.bottomCenter : Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: _buildPullToastContent(
          progress: progress,
          isReady: info.isTriggered,
          hasTarget: true,
          readyText: readyText,
          emptyText: '',
          isTop: isTop,
        ),
      ),
    );
  }

  Widget _buildPullFeedbackPill({
    required ValueNotifier<double> progressNotifier,
    required bool hasTarget,
    required String readyText,
    required String emptyText,
    required bool isTop,
    IconData? customIcon,
  }) {
    if (!_pullGestureEnabled) return const SizedBox.shrink();

    return ValueListenableBuilder<double>(
      valueListenable: progressNotifier,
      builder: (context, progress, child) {
        final clamped = progress.clamp(0.0, 1.2);
        if (clamped <= 0.0) return const SizedBox.shrink();

        return _buildPullToastContent(
          progress: clamped,
          isReady: clamped >= 1.0,
          hasTarget: hasTarget,
          readyText: readyText,
          emptyText: emptyText,
          isTop: isTop,
          customIcon: customIcon,
        );
      },
    );
  }

  Widget _buildPullToastContent({
    required double progress,
    required bool isReady,
    required bool hasTarget,
    required String readyText,
    required String emptyText,
    required bool isTop,
    IconData? customIcon,
  }) {
    final clamped = progress.clamp(0.0, 1.0);
    if (clamped <= 0.0) return const SizedBox.shrink();

    final alpha = (0.2 + 0.8 * clamped).clamp(0.0, 1.0);
    final scale = 0.92 + 0.08 * clamped;

    final displayText = hasTarget
        ? (isReady
            ? readyText
            : (isTop ? 'Tarik untuk bab sebelumnya' : 'Tarik untuk bab selanjutnya'))
        : emptyText;

    final IconData icon = !hasTarget
        ? Icons.block_rounded
        : (customIcon ?? (isTop ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded));

    const Color primaryAccent = Color(0xFF8AB4F8);

    return IgnorePointer(
      child: Transform.scale(
        scale: scale,
        child: Opacity(
          opacity: alpha,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xCC1E1D24),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: isReady && hasTarget
                    ? primaryAccent
                    : const Color(0x33FFFFFF),
                width: isReady && hasTarget ? 1.5 : 1.0,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black45,
                  blurRadius: 8,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: isReady && hasTarget ? primaryAccent : Colors.white70,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    displayText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isReady && hasTarget ? primaryAccent : Colors.white,
                      fontSize: 13,
                      fontWeight: isReady && hasTarget ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAutoScrollFloatingCard() {
    final theme = Theme.of(context);
    final speedLabel = 'x${_autoScrollSpeed.toStringAsFixed(1).replaceAll('.', ',')}';

    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(
                      'Pengguliran otomatis',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Tutup',
                  onPressed: _hideAutoScrollPanel,
                  icon: Icon(
                    Icons.close,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
              child: Row(
                children: [
                  Text(
                    'Aktifkan',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      speedLabel,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Switch(
                    value: _autoScrollEnabled,
                    onChanged: (val) {
                      _update(() {
                        _autoScrollEnabled = val;
                        _isAutoScrollPaused = false;
                      });
                      if (val) {
                        _startAutoScroll();
                      } else {
                        _stopAutoScroll();
                      }
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
              child: Row(
                children: [
                  Text(
                    'Kecepatan',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 20,
                        trackShape: const M3ExpressiveSliderTrackShape(
                          trackHeight: 20,
                          trackRadius: 10,
                        ),
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 12,
                          elevation: 2,
                        ),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
                      ),
                      child: Slider(
                        value: _autoScrollSpeed,
                        min: 0.1,
                        max: 3.0,
                        divisions: 29,
                        onChanged: (val) {
                          _update(() => _autoScrollSpeed = val);
                          if (_autoScrollEnabled) _startAutoScroll();
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            InkWell(
              onTap: () {
                _update(() => _showFloatingControl = !_showFloatingControl);
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Tampilkan tombol kontrol mengambang',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    Checkbox(
                      value: _showFloatingControl,
                      onChanged: (val) {
                        _update(() => _showFloatingControl = val ?? false);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Kotatsu-style Floating Chapter Announcement Toast (ReaderToastView)
  Widget _buildChapterToast(BuildContext context) {
    if (_toastAnimController == null) return const SizedBox.shrink();
    final bottomPadding = MediaQuery.of(context).viewPadding.bottom;
    return Positioned(
      bottom: (_showControls ? 88 : 28) + bottomPadding,
      left: 20,
      right: 20,
      child: AnimatedBuilder(
        animation: _toastAnimController!,
        builder: (context, child) {
          final opacity = _toastFadeAnim?.value ?? 0.0;
          if (opacity <= 0.0) return const SizedBox.shrink();
          final scale = _toastScaleAnim?.value ?? 1.0;
          return Center(
            child: IgnorePointer(
              child: Transform.scale(
                scale: scale,
                child: Opacity(
                  opacity: opacity.clamp(0.0, 1.0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                    decoration: BoxDecoration(
                      color: const Color(0xDD1E1D24),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0x33FFFFFF),
                        width: 1.0,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black54,
                          blurRadius: 10,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.auto_stories_rounded,
                          size: 16,
                          color: Color(0xFF8AB4F8),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            _toastMessage,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildReaderModeSelector(StateSetter setSheetState) {
    final theme = Theme.of(context);
    return Container(
      height: 72,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(36),
        border: Border.all(
          color: theme.colorScheme.outline.withValues(alpha: 0.2),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          _buildReaderModeSegment(
            mode: ReaderMode.pagedLtr,
            title: 'Standar',
            icon: ReaderModeIconKind.ltr,
            isFirst: true,
            setSheetState: setSheetState,
          ),
          _buildReaderModeSegment(
            mode: ReaderMode.pagedRtl,
            title: 'Kanan-ke-kiri',
            icon: ReaderModeIconKind.rtl,
            setSheetState: setSheetState,
          ),
          _buildReaderModeSegment(
            mode: ReaderMode.verticalPager,
            title: 'Vertikal',
            icon: ReaderModeIconKind.vertical,
            setSheetState: setSheetState,
          ),
          _buildReaderModeSegment(
            mode: ReaderMode.webtoon,
            title: 'Webtoon',
            icon: ReaderModeIconKind.webtoon,
            isLast: true,
            setSheetState: setSheetState,
          ),
        ],
      ),
    );
  }

  Widget _buildReaderModeSegment({
    required ReaderMode mode,
    required String title,
    required ReaderModeIconKind icon,
    bool isFirst = false,
    bool isLast = false,
    required StateSetter setSheetState,
  }) {
    final isSelected = _readerMode == mode;
    final theme = Theme.of(context);
    final iconColor = isSelected
        ? theme.colorScheme.onSecondaryContainer
        : theme.colorScheme.onSurfaceVariant;

    return Expanded(
      child: InkWell(
        onTap: () {
          if (_readerMode == mode) return;
          final savedPage = _currentPageIndex;
          if (!_resumePending && !_applyingResume) {
            _saveProgress(); // Kotatsu onReaderModeChanged() behavior: save current state before mode change
          }
          _update(() => _readerMode = mode);
          setSheetState(() {});
          LocalStorage.setReaderMode(_serializeReaderMode(mode));
          if (_autoScrollEnabled) _startAutoScroll();
          // Jump back to same page after mode change rebuild
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _jumpToPage(savedPage);
          });
        },
        child: Container(
          height: double.infinity,
          decoration: BoxDecoration(
            color: isSelected
                ? theme.colorScheme.secondaryContainer
                : Colors.transparent,
            borderRadius: BorderRadius.horizontal(
              left: isFirst ? const Radius.circular(36) : Radius.zero,
              right: isLast ? const Radius.circular(36) : Radius.zero,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ReaderModeIcon(
                kind: icon,
                size: 24,
                color: iconColor,
              ),
              const SizedBox(height: 4),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected
                      ? theme.colorScheme.onSecondaryContainer
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsListTile({
    required IconData icon,
    required String title,
    String? subtitle,
    Color? iconColor,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(icon, color: iconColor ?? theme.colorScheme.onSurfaceVariant),
      title: Text(
        title,
        style: TextStyle(color: theme.colorScheme.onSurface, fontSize: 14),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle,
              style: TextStyle(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                fontSize: 12,
              ),
            )
          : null,
      trailing: trailing,
      onTap: onTap,
    );
  }
}
