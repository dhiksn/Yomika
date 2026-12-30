import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:manga_page_view/manga_page_view.dart';
import 'package:super_sliver_list/super_sliver_list.dart';
import '../models/reader_mode.dart';

class ReaderPageController {
  final MangaPageViewController engineController = MangaPageViewController();
  final ScrollController scrollController = ScrollController();
  final ListController listController = ListController();
  final PageController pageController = PageController();

  bool useLegacyEngine = false;

  bool _isApplyingResume = false;
  bool get isApplyingResume => _isApplyingResume;
  bool _isStabilizingResume = false;
  bool get isStabilizingResume => _isStabilizingResume;
  bool _userInteractedDuringResume = false;

  int? _pendingJumpPage;
  Timer? _jumpUnlockTimer;
  bool get isJumpingToPage => _pendingJumpPage != null;

  Timer? _resumeUnlockTimer;
  Timer? _reanchorDebounceTimer;
  Timer? _stabilizationExpireTimer;
  int _resumeEpoch = 0;

  int? _resumeTargetPage;
  double? _resumeTargetRatio;
  bool _resumeStartAtEnd = false;
  ReaderMode _resumeMode = ReaderMode.webtoon;
  int _resumeTotalPages = 0;

  int _currentPage = 0;
  int get currentPage => _currentPage;

  void Function(Offset localPosition)? _toggleDoubleTapZoomCallback;
  VoidCallback? _resetZoomCallback;

  void attachZoomHandlers({
    required void Function(Offset localPosition) onToggleDoubleTapZoom,
    required VoidCallback onResetZoom,
  }) {
    _toggleDoubleTapZoomCallback = onToggleDoubleTapZoom;
    _resetZoomCallback = onResetZoom;
  }

  void detachZoomHandlers() {
    _toggleDoubleTapZoomCallback = null;
    _resetZoomCallback = null;
  }

  void toggleDoubleTapZoom(Offset localPosition) {
    _toggleDoubleTapZoomCallback?.call(localPosition);
  }

  void resetZoom() {
    _resetZoomCallback?.call();
  }

  // Last known intra-page ratio. Kept as a fallback when the scroll/list
  // controllers are already detached (e.g. saving during dispose/back).
  double _lastIntraPageRatio = 0.0;

  double? _computeIntraPageRatio() {
    if (!scrollController.hasClients || !listController.isAttached) {
      return null;
    }
    try {
      double top = 0.0;
      for (int i = 0; i < _currentPage; i++) {
        top += listController.extentForIndex(i).$1;
      }
      final extent = listController.extentForIndex(_currentPage).$1;
      if (extent <= 0) return null;
      final within = (scrollController.offset - top).clamp(0.0, extent);
      return (within / extent).clamp(0.0, 1.0);
    } catch (_) {
      return null;
    }
  }

  double get currentIntraPageRatio {
    if (useLegacyEngine) return engineController.currentIntraPageRatio;
    if (!_resumeMode.isWebtoon) return 0.0;
    final computed = _computeIntraPageRatio();
    if (computed != null) {
      _lastIntraPageRatio = computed;
      return computed;
    }
    return _lastIntraPageRatio;
  }

  /// Captures the latest intra-page ratio while the webtoon list is attached.
  void refreshIntraPageRatio() {
    if (useLegacyEngine || !_resumeMode.isWebtoon) return;
    final computed = _computeIntraPageRatio();
    if (computed != null) {
      _lastIntraPageRatio = computed;
    }
  }

  void _jumpWebtoonToItem(int index, double intraPageRatio) {
    if (!listController.isAttached || !scrollController.hasClients) return;
    final ratio = intraPageRatio.clamp(0.0, 1.0);
    if (ratio >= 0.99) {
      listController.jumpToItem(
        index: index,
        scrollController: scrollController,
        alignment: 1.0,
      );
      return;
    }
    if (ratio <= 0.0) {
      listController.jumpToItem(
        index: index,
        scrollController: scrollController,
        alignment: 0.0,
      );
      return;
    }
    double extent = 0.0;
    try {
      extent = listController.extentForIndex(index).$1;
    } catch (_) {}
    if (extent <= 0) {
      listController.jumpToItem(
        index: index,
        scrollController: scrollController,
        alignment: ratio,
      );
      return;
    }
    final rectTop = extent * ratio;
    listController.jumpToItem(
      index: index,
      scrollController: scrollController,
      alignment: 0.0,
      rect: Rect.fromLTWH(0, rectTop, 0, 0),
    );
  }

  bool shouldIgnorePageCallback(int pageIndex) {
    if (_isApplyingResume) return true;
    if (_pendingJumpPage != null) {
      return pageIndex != _pendingJumpPage;
    }
    return false;
  }

  void cancelPendingJump() {
    _pendingJumpPage = null;
    _jumpUnlockTimer?.cancel();
  }

  void cancelResume() {
    _resumeEpoch++;
    _resumeUnlockTimer?.cancel();
    _reanchorDebounceTimer?.cancel();
    _stabilizationExpireTimer?.cancel();
    _isApplyingResume = false;
    _isStabilizingResume = false;
  }

  void markUserInteraction() {
    _userInteractedDuringResume = true;
    _isStabilizingResume = false;
    _reanchorDebounceTimer?.cancel();
    _stabilizationExpireTimer?.cancel();
    cancelPendingJump();
  }

  void recordEnginePage(int pageIndex) {
    _currentPage = pageIndex;
  }

  /// Re-anchors webtoon resume position once the target page image finishes
  /// loading and its real extent replaces the initial estimated extent.
  void notifyResumePageLoaded(int pageIndex, {required bool Function() isMounted}) {
    if (!_isStabilizingResume ||
        _userInteractedDuringResume ||
        !_resumeMode.isWebtoon ||
        _resumeTotalPages <= 0) {
      return;
    }

    final targetIdx = _resumeStartAtEnd
        ? _resumeTotalPages - 1
        : (_resumeTargetPage ?? 0);
    if (_resumeStartAtEnd) {
      if (pageIndex < targetIdx - 1) return;
    } else if (pageIndex != targetIdx) {
      return;
    }

    final epoch = _resumeEpoch;
    _reanchorDebounceTimer?.cancel();
    _reanchorDebounceTimer = Timer(const Duration(milliseconds: 80), () {
      if (!isMounted() ||
          epoch != _resumeEpoch ||
          !_isStabilizingResume ||
          _userInteractedDuringResume) {
        return;
      }
      if (_resumeStartAtEnd) {
        moveToProgress(1.0);
      } else if (_resumeTargetPage != null && _resumeTargetRatio != null) {
        moveToPageWithRatio(_resumeTargetPage!, _resumeTargetRatio!);
      } else if (_resumeTargetPage != null) {
        moveToPage(_resumeTargetPage!);
      }
      if (!_resumeStartAtEnd) {
        _isStabilizingResume = false;
      }
    });
  }

  void moveToPage(int pageIndex, {Duration duration = Duration.zero, Curve curve = Curves.easeInOut}) {
    _pendingJumpPage = pageIndex;
    _jumpUnlockTimer?.cancel();
    _jumpUnlockTimer = Timer(duration + const Duration(milliseconds: 1200), () => _pendingJumpPage = null);
    if (useLegacyEngine) {
      engineController.moveToPage(pageIndex, duration: duration, curve: curve);
      WidgetsBinding.instance.ensureVisualUpdate();
      return;
    }
    if (_resumeMode.isWebtoon) {
      if (listController.isAttached && scrollController.hasClients) {
        listController.jumpToItem(index: pageIndex, scrollController: scrollController, alignment: 0.0);
      }
    } else {
      if (pageController.hasClients) pageController.jumpToPage(pageIndex);
    }
  }

  void moveToPageWithRatio(int pageIndex, double intraPageRatio, {Duration duration = Duration.zero, Curve curve = Curves.easeInOut}) {
    _pendingJumpPage = pageIndex;
    _jumpUnlockTimer?.cancel();
    _jumpUnlockTimer = Timer(duration + const Duration(milliseconds: 1200), () => _pendingJumpPage = null);
    if (useLegacyEngine) {
      engineController.moveToPageWithRatio(
        pageIndex,
        intraPageRatio,
        duration: duration,
        curve: curve,
      );
      WidgetsBinding.instance.ensureVisualUpdate();
      return;
    }
    if (_resumeMode.isWebtoon) {
      _jumpWebtoonToItem(pageIndex, intraPageRatio);
    } else {
      if (pageController.hasClients) pageController.jumpToPage(pageIndex);
    }
  }

  void moveToProgress(double progress, {Duration duration = Duration.zero, Curve curve = Curves.easeInOut, int? expectedPage}) {
    if (expectedPage != null) {
      _pendingJumpPage = expectedPage;
      _jumpUnlockTimer?.cancel();
      _jumpUnlockTimer = Timer(duration + const Duration(milliseconds: 1200), () => _pendingJumpPage = null);
    }
    if (useLegacyEngine) {
      engineController.moveToProgress(
        progress.clamp(0.0, 1.0),
        duration: duration,
        curve: curve,
      );
      WidgetsBinding.instance.ensureVisualUpdate();
      return;
    }
    if (_resumeMode.isWebtoon) {
      final maxIdx = _resumeTotalPages > 0 ? _resumeTotalPages - 1 : 0;
      final clampedProgress = progress.clamp(0.0, 1.0);
      int idx;
      double ratio;
      if (_resumeTotalPages <= 1) {
        idx = 0;
        ratio = clampedProgress >= 1.0 ? 1.0 : 0.0;
      } else if (clampedProgress >= 1.0) {
        idx = maxIdx;
        ratio = 1.0;
      } else {
        final scaled = maxIdx * clampedProgress;
        idx = scaled.floor().clamp(0, maxIdx);
        ratio = (scaled - idx).clamp(0.0, 1.0);
      }
      _jumpWebtoonToItem(idx, ratio);
    } else {
      final maxIdx = _resumeTotalPages > 0 ? _resumeTotalPages - 1 : 0;
      final idx = (maxIdx * progress.clamp(0.0, 1.0)).round().clamp(0, maxIdx);
      if (pageController.hasClients) pageController.jumpToPage(idx);
    }
  }

  void scrollBy(double delta, {Duration duration = Duration.zero, Curve curve = Curves.easeInOut}) {
    if (useLegacyEngine) {
      engineController.scrollBy(delta, duration: duration, curve: curve);
      WidgetsBinding.instance.ensureVisualUpdate();
      return;
    }
    if (scrollController.hasClients) {
      scrollController.animateTo(
        (scrollController.offset + delta).clamp(scrollController.position.minScrollExtent, scrollController.position.maxScrollExtent),
        duration: duration == Duration.zero ? const Duration(milliseconds: 1) : duration,
        curve: curve,
      );
    }
  }

  void _jumpWebtoonToEndWhenReady(
    int epoch,
    bool Function() isMounted, {
    required int retriesLeft,
  }) {
    if (!isMounted() || epoch != _resumeEpoch || _userInteractedDuringResume) {
      return;
    }
    if (useLegacyEngine) {
      moveToProgress(1.0);
      return;
    }
    if (listController.isAttached && scrollController.hasClients) {
      moveToProgress(1.0);
      return;
    }
    if (retriesLeft <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpWebtoonToEndWhenReady(epoch, isMounted, retriesLeft: retriesLeft - 1);
    });
  }

  void _jumpPagedWhenReady(
    int pageIndex,
    int epoch,
    bool Function() isMounted, {
    required int retriesLeft,
  }) {
    if (!isMounted() || epoch != _resumeEpoch || _userInteractedDuringResume) {
      return;
    }
    if (useLegacyEngine || pageController.hasClients) {
      moveToPage(pageIndex);
      return;
    }
    if (retriesLeft <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpPagedWhenReady(
        pageIndex,
        epoch,
        isMounted,
        retriesLeft: retriesLeft - 1,
      );
    });
  }

  bool applyResume({
    required int totalPages,
    required ReaderMode mode,
    required bool startAtEnd,
    required int initialPage,
    required double? initialPageOffsetRatio,
    required double initialPageOffset,
    required double initialScrollOffset,
    required VoidCallback onResumeApplied,
    required bool Function() isMounted,
  }) {
    if (totalPages <= 0) return false;
    cancelResume();
    _lastIntraPageRatio =
        startAtEnd ? 1.0 : (initialPageOffsetRatio ?? 0.0).clamp(0.0, 1.0);
    final bool hasResumeTarget = startAtEnd ||
        (initialPageOffsetRatio != null && initialPageOffsetRatio > 0.0) ||
        initialPage > 1 ||
        (initialPage == 1 && (initialPageOffset > 0 || initialScrollOffset > 0)) ||
        initialScrollOffset > 0;
    if (!hasResumeTarget) return false;

    _isApplyingResume = true;
    _userInteractedDuringResume = false;
    _isStabilizingResume = mode.isWebtoon;
    _resumeStartAtEnd = startAtEnd;
    _resumeMode = mode;
    _resumeTotalPages = totalPages;
    _resumeTargetPage =
        initialPage > 0 ? (initialPage - 1).clamp(0, totalPages - 1) : null;
    _resumeTargetRatio = initialPageOffsetRatio;

    final epoch = _resumeEpoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!isMounted() || epoch != _resumeEpoch) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!isMounted() || epoch != _resumeEpoch) return;
        if (_resumeStartAtEnd) {
        if (mode.isWebtoon) {
          _jumpWebtoonToEndWhenReady(epoch, isMounted, retriesLeft: 8);
        } else {
          _jumpPagedWhenReady(totalPages - 1, epoch, isMounted, retriesLeft: 8);
        }
      } else if (mode.isWebtoon && initialPage > 0 && initialPageOffsetRatio != null) {
          final targetIdx = (initialPage - 1).clamp(0, totalPages - 1);
          moveToPageWithRatio(targetIdx, initialPageOffsetRatio);
        } else if (initialPage > 0) {
          final targetIdx = (initialPage - 1).clamp(0, totalPages - 1);
          moveToPage(targetIdx);
        } else if (initialPageOffsetRatio != null && initialPageOffsetRatio > 0.0 && mode.isWebtoon) {
          _isApplyingResume = false;
          moveToProgress(initialPageOffsetRatio.clamp(0.0, 1.0));
        } else if (initialScrollOffset > 0 && mode.isWebtoon) {
          scrollBy(initialScrollOffset);
        }
        _resumeUnlockTimer?.cancel();
        _resumeUnlockTimer = Timer(const Duration(milliseconds: 450), () {
          if (!isMounted() || epoch != _resumeEpoch) return;
          _isApplyingResume = false;
          onResumeApplied();
        });
        _stabilizationExpireTimer?.cancel();
        if (_isStabilizingResume) {
          _stabilizationExpireTimer = Timer(const Duration(seconds: 5), () {
            if (!isMounted() || epoch != _resumeEpoch) return;
            _isStabilizingResume = false;
          });
        }
      });
    });
    return true;
  }

  void preservePositionAcrossModeChange({required ReaderMode nextMode, required int targetPageIndex, required double lastProgress, required int totalPages, required bool Function() isMounted}) {
    if (totalPages <= 0) return;
    cancelResume();
    _isApplyingResume = true;
    final epoch = _resumeEpoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!isMounted() || epoch != _resumeEpoch) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!isMounted() || epoch != _resumeEpoch) return;
        _resumeMode = nextMode;
        if (nextMode.isWebtoon && lastProgress > 0.0) {
          moveToProgress(lastProgress.clamp(0.0, 1.0));
        } else {
          moveToPage(targetPageIndex.clamp(0, totalPages - 1));
        }
        _resumeUnlockTimer?.cancel();
        _resumeUnlockTimer = Timer(const Duration(milliseconds: 350), () {
          if (!isMounted() || epoch != _resumeEpoch) return;
          _isApplyingResume = false;
        });
      });
    });
  }

  void dispose() {
    _resumeUnlockTimer?.cancel();
    _reanchorDebounceTimer?.cancel();
    _stabilizationExpireTimer?.cancel();
    _jumpUnlockTimer?.cancel();
    engineController.dispose();
    scrollController.dispose();
    pageController.dispose();
  }
}
