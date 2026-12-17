part of 'manga_reader_screen.dart';

extension _ReaderUiBuilders on _MangaReaderScreenState {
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

      final int? initialContinuousPage = (_targetInitialPageAtEnd || _resumeToEnd)
          ? pages.length - 1
          : (_resumePending && _resumePageIndex > 0)
              ? _resumePageIndex.clamp(0, pages.length - 1)
              : null;

      return Stack(
        children: [
          Listener(
            behavior: HitTestBehavior.translucent,
            onPointerMove: (event) {
              if (_resumeFollowAnchor && event.localDelta.dy.abs() > 4.0) {
                _cancelWebtoonResume();
              }
              if (event.localDelta.dy.abs() > 0.5) {
                _isScrollingUp = event.localDelta.dy > 0;
                _markScrollActivity();
              }
            },
            child: KeyedSubtree(
              key: _webtoonViewportKey,
              child: MangaPageView(
                key: ValueKey('mpv_${_currentChapter.slug}'),
                controller: _mangaPageViewController,
                mode: MangaPageViewMode.continuous,
                direction: direction,
                initialPageIndex: initialContinuousPage,
                pageCount: pages.length,
                options: MangaPageViewOptions(
                  // Webtoon rata-rata ~3x lebih tinggi dari lebar layar.
                  // Placeholder yang mendekati ukuran asli mengurangi layout shift
                  // saat gambar selesai dimuat.
                  initialPageSize: Size(
                    MediaQuery.sizeOf(context).width,
                    MediaQuery.sizeOf(context).width * 3.0,
                  ),
                  precacheAhead: 6,
                  precacheBehind: 2,
                  mainAxisOverscroll: _pullGestureEnabled && (_hasPreviousChapter || _hasNextChapter),
                  crossAxisOverscroll: false,
                  spacing: 0,
                  padding: EdgeInsets.zero,
                  minZoomLevel: 1.0,
                  maxZoomLevel: 3.5,
                  initialFadeInDuration: Duration.zero,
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
                  _markScrollActivity();
                  _lastWebtoonProgress = progress;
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
    final direction = switch (_readerMode) {
      ReaderMode.pagedRtl => MangaPageViewDirection.left,
      ReaderMode.verticalPager => MangaPageViewDirection.down,
      _ => MangaPageViewDirection.right,
    };

    final bool isDualActive = _isDualPageActive;
    final List<_PageSpread> spreads = isVertical
        ? List.generate(pages.length, (i) => _PageSpread(i))
        : _buildSpreads(pages.length, isDualActive, _shiftFirstPageCover);

    return MangaPageView(
      key: ValueKey('mpv_paged_${_currentChapter.slug}_${_readerMode.name}_$isDualActive'),
      controller: _mangaPageViewController,
      mode: MangaPageViewMode.paged,
      direction: direction,
      pageCount: spreads.length,
      options: const MangaPageViewOptions(
        mainAxisOverscroll: false,
        crossAxisOverscroll: false,
        spacing: 0,
        padding: EdgeInsets.zero,
        minZoomLevel: 1.0,
        maxZoomLevel: 4.0,
        initialFadeInDuration: Duration.zero,
        edgeIndicatorContainerSize: 100.0,
      ),
      pageBuilder: (context, index) {
        final spread = spreads[index];
        if (!spread.isDual) {
          final p = spread.firstIndex;
          return RepaintBoundary(
            key: ValueKey('paged_item_${pages[p].url}_$p'),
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

          return RepaintBoundary(
            key: ValueKey('paged_spread_${pages[leftIndex].url}_${pages[rightIndex].url}_$index'),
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
      onPageChange: (index) {
        if (!mounted) return;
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
    );
  }

  Widget _buildWebtoonEdgeToast({
    required MangaPageViewEdgeGestureInfo info,
    required String readyText,
    required bool isTop,
  }) {
    if (!_pullGestureEnabled) return const SizedBox.shrink();
    final progress = info.isTriggered ? 1.0 : info.progress.clamp(0.0, 0.99);
    final edge = info.edge;
    final Alignment alignment = switch (edge) {
      MangaPageViewEdge.top => Alignment.bottomCenter,
      MangaPageViewEdge.bottom => Alignment.topCenter,
      MangaPageViewEdge.left => Alignment.centerRight,
      MangaPageViewEdge.right => Alignment.centerLeft,
    };
    final IconData edgeIcon = switch (edge) {
      MangaPageViewEdge.top => Icons.arrow_upward_rounded,
      MangaPageViewEdge.bottom => Icons.arrow_downward_rounded,
      MangaPageViewEdge.left => Icons.arrow_back_rounded,
      MangaPageViewEdge.right => Icons.arrow_forward_rounded,
    };

    return Align(
      alignment: alignment,
      child: Padding(
        padding: edge.isHorizontal
            ? const EdgeInsets.symmetric(horizontal: 6, vertical: 16)
            : const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: _buildPullToastContent(
          progress: progress,
          isReady: info.isTriggered,
          hasTarget: true,
          readyText: readyText,
          emptyText: '',
          isTop: isTop,
          isHorizontalEdge: edge.isHorizontal,
          customIcon: edgeIcon,
        ),
      ),
    );
  }

  Widget _buildPullToastContent({
    required double progress,
    required bool isReady,
    required bool hasTarget,
    required String readyText,
    required String emptyText,
    required bool isTop,
    bool isHorizontalEdge = false,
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
            constraints: isHorizontalEdge ? const BoxConstraints(maxWidth: 88) : null,
            padding: isHorizontalEdge
                ? const EdgeInsets.symmetric(horizontal: 8, vertical: 10)
                : const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xCC1E1D24),
              borderRadius: BorderRadius.circular(isHorizontalEdge ? 18 : 24),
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
            child: isHorizontalEdge
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 16,
                        color: isReady && hasTarget ? primaryAccent : Colors.white70,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        displayText,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: isReady && hasTarget ? primaryAccent : Colors.white,
                          fontSize: 11.5,
                          height: 1.2,
                          fontWeight: isReady && hasTarget ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ],
                  )
                : Row(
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
          LocalStorage.setReaderMode(
            _serializeReaderMode(mode),
            source: widget.source,
          );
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
