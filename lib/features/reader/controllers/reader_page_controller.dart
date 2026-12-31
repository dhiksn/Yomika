import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:manga_page_view/manga_page_view.dart';
import '../models/reader_mode.dart';

/// Structured wrapper over [MangaPageViewController] managing page jumps,
/// scroll deltas, mode-change preservation, and safe post-layout resume.
class ReaderPageController {
  final MangaPageViewController engineController = MangaPageViewController();

  bool _isApplyingResume = false;
  bool get isApplyingResume => _isApplyingResume;
  bool get isStabilizingResume => _isStabilizingResume;

  int? _pendingJumpPage;
  Timer? _jumpUnlockTimer;
  bool get isJumpingToPage => _pendingJumpPage != null;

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

  Timer? _resumeUnlockTimer;
  Timer? _reanchorDebounceTimer;
  Timer? _stabilizationExpireTimer;
  int _resumeEpoch = 0;

  bool _isStabilizingResume = false;
  bool _userInteractedDuringResume = false;
  int? _resumeTargetPage;
  double? _resumeTargetRatio;
  bool _resumeStartAtEnd = false;
  ReaderMode _resumeMode = ReaderMode.webtoon;
  int _resumeTotalPages = 0;

  double get currentIntraPageRatio {
    // While resume is still applying/stabilizing (e.g. page 0 hasn't decoded
    // its real height yet), never let a transient 0.0 / placeholder ratio
    // clobber the user's saved intra-page position.
    if ((_isApplyingResume || _isStabilizingResume) &&
        !_userInteractedDuringResume &&
        _resumeMode.isWebtoon &&
        _resumeTargetRatio != null) {
      return _resumeTargetRatio!;
    }
    return engineController.currentIntraPageRatio;
  }

  void moveToPage(
    int pageIndex, {
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    _pendingJumpPage = pageIndex;
    _jumpUnlockTimer?.cancel();
    _jumpUnlockTimer = Timer(
      duration + const Duration(milliseconds: 1200),
      () => _pendingJumpPage = null,
    );
    engineController.moveToPage(pageIndex, duration: duration, curve: curve);
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void moveToPageWithRatio(
    int pageIndex,
    double intraPageRatio, {
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    _pendingJumpPage = pageIndex;
    _jumpUnlockTimer?.cancel();
    _jumpUnlockTimer = Timer(
      duration + const Duration(milliseconds: 1200),
      () => _pendingJumpPage = null,
    );
    engineController.moveToPageWithRatio(
      pageIndex,
      intraPageRatio,
      duration: duration,
      curve: curve,
    );
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void moveToProgress(
    double progress, {
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
    int? expectedPage,
  }) {
    if (expectedPage != null) {
      _pendingJumpPage = expectedPage;
      _jumpUnlockTimer?.cancel();
      _jumpUnlockTimer = Timer(
        duration + const Duration(milliseconds: 1200),
        () => _pendingJumpPage = null,
      );
    }
    engineController.moveToProgress(
      progress.clamp(0.0, 1.0),
      duration: duration,
      curve: curve,
    );
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void scrollBy(
    double delta, {
    Duration duration = Duration.zero,
    Curve curve = Curves.easeInOut,
  }) {
    engineController.scrollBy(delta, duration: duration, curve: curve);
    WidgetsBinding.instance.ensureVisualUpdate();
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

  void recordEnginePage(int pageIndex) {}

  /// Re-anchors webtoon resume position if earlier pages finish decoding and
  /// resize from their placeholder height before the user interacts.
  void notifyResumePageLoaded(
    int pageIndex, {
    required bool Function() isMounted,
  }) {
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
      // Halaman di atas sudah dikompensasi otomatis oleh scroll anchoring
      // di MangaPageContinuousView; hanya perlu re-anchor sekali saat
      // halaman target sendiri selesai dimuat.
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

  /// Applies resume position after [MangaPageView] has mounted and initialized
  /// its internal layout bounds, preventing double navigation on initialization.
  /// Returns `true` if a resume target was scheduled.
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

    // Wait two post-frame callbacks so InteractivePanel.didChangeDependencies
    // finishes its initial _resetPosition() before we move to the resume target.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!isMounted() || epoch != _resumeEpoch) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!isMounted() || epoch != _resumeEpoch) return;

        if (startAtEnd) {
          if (mode.isWebtoon) {
            moveToProgress(1.0);
          } else {
            moveToPage(totalPages - 1);
          }
        } else if (mode.isWebtoon &&
            initialPage > 0 &&
            initialPageOffsetRatio != null) {
          final targetIdx = (initialPage - 1).clamp(0, totalPages - 1);
          moveToPageWithRatio(targetIdx, initialPageOffsetRatio);
        } else if (initialPage > 0) {
          final targetIdx = (initialPage - 1).clamp(0, totalPages - 1);
          moveToPage(targetIdx);
        } else if (initialPageOffsetRatio != null &&
            initialPageOffsetRatio > 0.0 &&
            mode.isWebtoon) {
          // Fallback: ratio dipakai hanya jika tidak ada page index tersimpan;
          // izinkan callback halaman langsung menyinkronkan nomor halaman aktual.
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

  /// Preserves reading position when switching [ReaderMode].
  void preservePositionAcrossModeChange({
    required ReaderMode nextMode,
    required int targetPageIndex,
    required double lastProgress,
    required int totalPages,
    required bool Function() isMounted,
  }) {
    if (totalPages <= 0) return;
    cancelResume();
    _isApplyingResume = true;
    final epoch = _resumeEpoch;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!isMounted() || epoch != _resumeEpoch) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!isMounted() || epoch != _resumeEpoch) return;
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
  }
}
