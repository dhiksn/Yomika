import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../shared/widgets/cached_cover.dart';
import '../../shared/widgets/webtoon_safe_image.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../core/providers/app_providers.dart';
import '../../core/storage/local_storage.dart';
import '../../core/services/sync_service.dart';
import '../../shared/models/chapter.dart';
import '../../shared/models/chapter_pages.dart';
import '../../shared/models/manga_source.dart';
import '../../shared/widgets/error_view.dart';
import '../../shared/widgets/predictive_back_bottom_sheet.dart';
import '../../shared/widgets/reader_mode_icons.dart';
import '../../shared/widgets/sliced_page_image.dart';
import '../../core/services/network_service.dart';
import '../../core/storage/cover_cache_manager.dart';
import '../translator/widgets/reader_page_translator_wrapper.dart';
import '../translator/widgets/translation_settings_sheet.dart';
import '../translator/providers/translator_settings_provider.dart';
import 'package:manga_page_view/manga_page_view.dart';

part 'reader_chapter_mixin.dart';
part 'reader_controls_mixin.dart';
part 'reader_ui_builders.dart';
part 'reader_page_builders.dart';

enum ReaderMode { webtoon, pagedLtr, pagedRtl, verticalPager }

/// Kotatsu Redo: Struktur pasangan halaman untuk Double-Page Spread di mode Lanskap
class _PageSpread {
  final int firstIndex;
  final int? secondIndex;

  const _PageSpread(this.firstIndex, [this.secondIndex]);

  bool get isDual => secondIndex != null;
}

class MangaReaderScreen extends ConsumerStatefulWidget {
  final String mangaTitle;
  final String mangaSlug;
  final String source;
  final String? cover;
  final List<Chapter> chapters;
  final Chapter initialChapter;
  final int initialPage; // 1-indexed, 0 = start from beginning
  final double initialPageOffset; // pixels from the top of initialPage
  final double initialScrollOffset; // absolute webtoon ListView offset
  final String origin; // 'details' or 'history'
  final String detailsOrigin; // 'source_view', 'history', 'favorites', 'feed', 'explore'
  final String? sourceName;

  final Map<int, double>? initialPageHeights;
  final double? initialPageOffsetRatio;
  final bool startAtEnd;

  const MangaReaderScreen({
    super.key,
    required this.mangaTitle,
    required this.mangaSlug,
    required this.source,
    this.cover,
    required this.chapters,
    required this.initialChapter,
    this.initialPage = 0,
    this.initialPageOffset = 0,
    this.initialScrollOffset = 0,
    this.initialPageHeights,
    this.initialPageOffsetRatio,
    this.startAtEnd = false,
    this.origin = 'details',
    this.detailsOrigin = 'source_view',
    this.sourceName,
  });

  @override
  ConsumerState<MangaReaderScreen> createState() => _MangaReaderScreenState();
}

class _MangaReaderScreenState extends ConsumerState<MangaReaderScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  static const _deviceChannel = MethodChannel('org.dhiksn.yomika/device');
  final GlobalKey<ScaffoldMessengerState> _messengerKey = GlobalKey<ScaffoldMessengerState>();

  late Chapter _currentChapter;
  late List<Chapter> _chapters;
  ChapterPages? _chapterPages;
  bool _isLoading = true;
  String? _error;

  ReaderMode _readerMode = ReaderMode.webtoon;
  String _activeCdn = 'cdn1';
  int _activeServer = 1;
  bool _showControls = true;
  int _currentPageIndex = 0; // 0-indexed
  final ValueNotifier<int> _currentPageNotifier = ValueNotifier<int>(0);
  final TransformationController _webtoonTransformController = TransformationController();
  final ValueNotifier<bool> _isWebtoonZoomedNotifier = ValueNotifier<bool>(false);

  Timer? _statusBarAutoHideTimer;

  void _hideStatusBarNow() {
    _statusBarAutoHideTimer?.cancel();
    if (!mounted || _showControls) return;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _deviceChannel.invokeMethod('setReaderImmersive', {'enable': true});
    _deviceChannel.invokeMethod('hideStatusBar');
  }

  void _scheduleStatusBarAutoHide({Duration duration = const Duration(milliseconds: 2000)}) {
    _statusBarAutoHideTimer?.cancel();
    if (_showControls || !mounted) return;
    _statusBarAutoHideTimer = Timer(duration, () {
      if (mounted && !_showControls) {
        _hideStatusBarNow();
      }
    });
  }

  // Per-page item heights — tidak dipakai di webtoon (MangaPageView handle sendiri)
  // Dipertahankan sebagai field kosong agar kode paged mode yang masih referensikannya tidak error.
  final Map<int, double> _pageHeights = {};

  // Controller untuk MangaPageView (webtoon mode)
  final MangaPageViewController _mangaPageViewController = MangaPageViewController();

  /// Track which pages failed to load so they can be reloaded automatically when internet reconnects.
  final Set<int> _failedPageIndices = {};
  /// Per-page retry counter to force fresh widget state when retrying.
  final Map<int, int> _pageRetryCounters = {};
  int _globalRetryCounter = 0;

  /// Keys for the viewport and page items, so save/resume can anchor on the
  /// real rendered position of a page inside the viewport instead of relying on
  /// global strip progress (which drifts as unloaded pages change height).
  final GlobalKey _webtoonViewportKey = GlobalKey();
  final Map<int, GlobalKey> _pageKeys = {};
  bool _resumeFollowAnchor = false;
  bool _resumeAnchorScheduled = false;
  Timer? _resumeFollowTimer;
  double? _lastResumeObservedTop;
  double? _lastResumeAppliedDelta;
  int? _lastWebtoonAnchorPage;
  double _lastWebtoonPageOffset = 0.0;
  double? _lastWebtoonPageRatio;
  int _webtoonRawPageIndex = 0;
  bool _savedOnExit = false;

  late final PageController _pageController;
  final ScrollController _scrollController = ScrollController();

  // Battery & Clock HUD
  Timer? _clockTimer;
  Timer? _batteryTimer;
  late final ValueNotifier<String> _currentTimeNotifier;
  late final ValueNotifier<int?> _batteryLevelNotifier;

  // Screen orientation & Double-Page Spread (Kotatsu Redo)
  String _orientationSetting = 'system';
  bool _dualPageInLandscape = true;
  bool _shiftFirstPageCover = true;

  // Auto-scroll
  bool _autoScrollEnabled = false;
  double _autoScrollSpeed = 0.4; // 0.1 - 3.0
  bool _showFloatingControl = true;
  bool _isAutoScrollPaused = false;
  bool _tapNavigationEnabled = true;
  bool _isSavingPage = false;
  bool _isSharingPage = false;
  bool _isPopupMenuOpen = false;

  // Reading Statistics Session
  DateTime _sessionStartTime = DateTime.now();
  int _sessionInitialPage = 0;
  bool _showAutoScrollPanel = false;
  Timer? _autoScrollTimer;
  Ticker? _autoScrollTicker;
  Duration _lastTickerElapsed = Duration.zero;

  // Slider drag & jump state
  bool _isSliderDragging = false;
  int? _webtoonJumpTargetIndex;
  Timer? _webtoonJumpTimer;
  Timer? _webtoonJumpFollowTimer;
  bool _jumpAnchorScheduled = false;
  int _jumpStableFrames = 0;

  // Precise resume (webtoon)
  bool _resumePending = false;
  bool _applyingResume = false;
  int _resumePageIndex = 0;
  double _resumePageOffset = 0;

  /// Fraction (0..1) of the target page that was already read. Computed once at
  /// load time so it survives page heights changing while images load, and so
  /// older history entries without a stored ratio still resume in the right
  /// place (derived from the saved page height).
  double? _resumeRatio;
  final Set<int> _loadedPages = {};
  final Set<String> _prefetchedUrls = {};
  Timer? _progressSaveDebounce;
  Timer? _precacheDebounceTimer;
  Timer? _resumeSettleTimer;
  Timer? _controlsAutoHideTimer;
  String? _lastSyncedReadKey;
  List<Map<String, dynamic>>? _cachedChaptersJson;
  int _resumeFrameTries = 0;
  bool _isChangingChapter = false;
  bool _targetInitialPageAtEnd = false;
  bool _isExiting = false;
  double _lastKnownScrollOffset = 0.0;
  bool _isAtEndKnown = false;
  bool _resumeToEnd = false;

  // Kotatsu Redo: directional cacheExtent ΓÇö only pre-layout in the scroll direction
  double _webtoonScrollDirection = 1.0; // +1 = down, -1 = up

  // Throttle flag: skip _onWebtoonScroll jika handler sebelumnya belum selesai.
  // Tidak dipakai lagi sejak scroll handler sudah O(log n) tanpa throttle.
  // Dibiarkan untuk kompatibilitas ΓÇö akan dihapus di refactor berikutnya.

  // Cached cumulative page-height array: sekarang didelegasikan ke _pageMetrics
  // via getter/setter _cumulativeHeights di atas.

  // Lebar layout terakhir yang digunakan untuk pengukuran halaman.
  // Dipakai untuk mendeteksi perubahan orientasi/ukuran layar di didChangeMetrics.
  double _lastLayoutWidth = 0.0;

  // Set halaman yang sudah pernah di-repin (placeholder ΓåÆ gambar asli settle).
  // Halaman yang sudah di-repin tidak akan diproses repinPage lagi sehingga
  // scroll ke atas tidak terkena koreksi yang melawan arah scroll.
  final Set<int> _repinnedPages = {};

  // Kotatsu-style Pull-to-Chapter Gestures
  static const double _pullThreshold = 85.0;
  final ValueNotifier<double> _pullTopNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<double> _pullBottomNotifier = ValueNotifier<double>(0.0);
  bool _isUserDragging = false;
  bool _isHapticTriggeredTop = false;
  bool _isHapticTriggeredBottom = false;
  double _accumulatedOverscrollTop = 0.0;
  double _accumulatedOverscrollBottom = 0.0;
  bool _pullGestureEnabled = true;

  // Smooth Tap Navigation Chaining (Kotatsu-Redo)
  double? _targetScrollOffset;
  int? _targetPageIndex;

  // Kotatsu-style Chapter Announcement Toast (ReaderToastView)
  bool _chapterToastEnabled = true;
  AnimationController? _toastAnimController;
  Animation<double>? _toastFadeAnim;
  Animation<double>? _toastScaleAnim;
  String _toastMessage = '';
  Timer? _toastHideTimer;

  void _showChapterToast(String title) {
    if (!_chapterToastEnabled || title.trim().isEmpty) return;
    _toastHideTimer?.cancel();
    if (mounted) {
      setState(() {
        _toastMessage = title;
      });
      _toastAnimController?.forward(from: 0.0);
      _toastHideTimer = Timer(const Duration(milliseconds: 2000), () {
        if (mounted) {
          _toastAnimController?.reverse();
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _currentChapter = widget.initialChapter;
    _chapters = Chapter.sortChronological(widget.chapters);
    if (_chapters.length <= 1) {
      _fetchFullChapterList();
    }
    _pageController = PageController();

    final savedMode = LocalStorage.getReaderMode();
    _readerMode = _parseReaderMode(savedMode);
    _activeCdn = LocalStorage.getReaderCdn();
    _activeServer = LocalStorage.getShinigamiServer();
    _tapNavigationEnabled = LocalStorage.isTapNavigationEnabled();
    _chapterToastEnabled = LocalStorage.isReaderChapterToastEnabled();
    _pullGestureEnabled = LocalStorage.isPullGestureEnabled();

    _toastAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
      reverseDuration: const Duration(milliseconds: 250),
    );
    _toastFadeAnim = CurvedAnimation(
      parent: _toastAnimController!,
      curve: Curves.decelerate,
      reverseCurve: Curves.easeIn,
    );
    _toastScaleAnim = Tween<double>(begin: 0.92, end: 1.0).animate(
      CurvedAnimation(
        parent: _toastAnimController!,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeIn,
      ),
    );

    _currentTimeNotifier = ValueNotifier<String>('');
    _batteryLevelNotifier = ValueNotifier<int?>(null);

    _updateClock();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) => _updateClock());

    _getBatteryLevel();
    _batteryTimer = Timer.periodic(const Duration(seconds: 30), (_) => _getBatteryLevel());

    // Sembunyikan status bar & navigasi Android (immersive mode)
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _deviceChannel.invokeMethod('setReaderImmersive', {'enable': true});

    // Auto-hide status bar jika muncul karena peek/swipe notifikasi dari atas layar
    SystemChrome.setSystemUIChangeCallback((systemOverlaysAreVisible) async {
      if (systemOverlaysAreVisible && mounted && !_showControls) {
        _scheduleStatusBarAutoHide();
      }
    });

    // Terapkan Orientasi Layar & Double-Page Spread dari Pengaturan (Kotatsu Redo)
    final savedOrientation = LocalStorage.getReaderOrientation();
    _orientationSetting = savedOrientation;
    _applyOrientation(savedOrientation);
    _dualPageInLandscape = LocalStorage.isDualPageInLandscape();
    _shiftFirstPageCover = LocalStorage.isShiftFirstPageCover();

    // Cegah Layar Mati jika diaktifkan di pengaturan
    if (LocalStorage.isKeepScreenOn()) {
      _deviceChannel.invokeMethod('setKeepScreenOn', {'enable': true});
    }

    // Registrasi sesi reader aktif agar bisa dipulihkan jika aplikasi tertutup/di-background
    LocalStorage.saveActiveReaderSession({
      'source': widget.source,
      'mangaSlug': widget.mangaSlug,
      'mangaTitle': widget.mangaTitle,
      'cover': widget.cover,
      'chapter': widget.initialChapter.toJson(),
      'chapters': widget.chapters.map((c) => c.toJson()).toList(),
      'page': widget.initialPage > 0 ? widget.initialPage : 1,
      'pageOffset': widget.initialPageOffset,
      'pageOffsetRatio': widget.initialPageOffsetRatio,
      'scrollOffset': widget.initialScrollOffset,
      'pageHeights': widget.initialPageHeights?.map((k, v) => MapEntry(k.toString(), v)),
      'origin': widget.origin,
      'detailsOrigin': widget.detailsOrigin,
      'sourceName': widget.sourceName,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'isOpen': true,
    });

    WidgetsBinding.instance.addObserver(this);
    NetworkService.isConnectedNotifier.addListener(_onConnectivityChanged);
    _targetInitialPageAtEnd = widget.startAtEnd;
    _loadChapterPages(isInitial: true);
    _scrollController.addListener(_onWebtoonScroll);
    _webtoonTransformController.addListener(_onWebtoonTransformChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _lastLayoutWidth = MediaQuery.sizeOf(context).width;
    });

    // Auto-hide controls setelah 3 detik saat masuk ke manga reader
    _scheduleAutoHideControls(duration: const Duration(seconds: 3));
  }

  void _onWebtoonTransformChanged() {
    final scale = _webtoonTransformController.value.getMaxScaleOnAxis();
    final isZoomed = scale > 1.02;
    if (_isWebtoonZoomedNotifier.value != isZoomed) {
      _isWebtoonZoomedNotifier.value = isZoomed;
    }
  }

  Future<void> _exitReader() async {
    _isExiting = true;
    _captureWebtoonAnchor();
    _cancelWebtoonResume();
    if (!_resumePending && !_applyingResume && !_savedOnExit) {
      _savedOnExit = true;
      final isLastChapterAndAtEnd = _nextChapter == null &&
          (_currentPageIndex >= (_chapterPages?.pages.length ?? 1) - 1);
      await _saveProgress(isClosing: true, markAsCompleted: isLastChapterAndAtEnd);
    }
    LocalStorage.clearActiveReaderSession();
    if (mounted) Navigator.pop(context);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted && !_showControls) {
        _scheduleStatusBarAutoHide(duration: const Duration(milliseconds: 300));
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _saveProgress();
    }
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (mounted) {
      if (!_showControls) {
        try {
          final topPadding = View.of(context).viewPadding.top;
          if (topPadding > 0) {
            _scheduleStatusBarAutoHide(duration: const Duration(milliseconds: 1500));
          }
        } catch (_) {}
      }

      // Saat orientasi layar berubah, semua ukuran halaman yang tersimpan
      // sudah tidak valid karena layout width berubah. Reset agar
      // WebtoonPageFrame mengukur ulang dengan constraint yang baru, dan
      // _cumulativeHeights dibangun dari data segar.
      //
      // Gunakan LayoutWidth sebagai sinyal perubahan: jika lebar layar berubah
      // signifikan (> 10px), anggap rotasi dan bersihkan metrics.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final newWidth = MediaQuery.sizeOf(context).width;
        if ((_lastLayoutWidth - newWidth).abs() > 10) {
          _lastLayoutWidth = newWidth;
          _repinnedPages.clear();
        }
      });

      // Sinkronkan halaman PageView saat orientasi layar berganti antara Potret dan Lanskap
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_readerMode != ReaderMode.webtoon && _pageController.hasClients) {
          if (_isDualPageActive) {
            final spreads = _currentSpreads;
            final targetSpread = _spreadIndexForPage(_currentPageIndex, spreads);
            if (_pageController.hasClients && _pageController.page?.round() != targetSpread) {
              _pageController.jumpToPage(targetSpread);
            }
          } else {
            if (_pageController.hasClients && _pageController.page?.round() != _currentPageIndex) {
              _pageController.jumpToPage(_currentPageIndex);
            }
          }
        }
      });
    }
  }

  /// Wrapper untuk [setState] yang bisa dipanggil dari extension methods
  /// di file `part of` tanpa `invalid_use_of_protected_member` warning.
  // ignore: use_setstate_synchronously
  void _update(VoidCallback fn) => setState(fn);

  // ─── Stubs: method yang dihapus bersama reader_scroll_mixin ────────────────
  // Method berikut hanya dipanggil dari paged mode / kode lama yang dipertahankan.
  // Untuk webtoon, MangaPageView menggantikan seluruh scroll engine.

  void _onWebtoonScroll() {}
  void _onPageHeightMeasured(int index, double height) {}
  void _onPageImageLoaded(int index) {
    _loadedPages.add(index);
    if (_resumeFollowAnchor && !_isExiting && (index <= _resumePageIndex + 2 || _resumeToEnd)) {
      _lastResumeObservedTop = null;
      _lastResumeAppliedDelta = null;
      _scheduleWebtoonResumeAnchor();
    }
  }
  void _scheduleSaveProgress() {
    _progressSaveDebounce?.cancel();
    _progressSaveDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) _saveProgress();
    });
  }

  int _readerMemCacheWidth(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final logicalWidth = isLandscape && size.width > 720 ? 720.0 : size.width;
    return (logicalWidth * 2.0).round().clamp(360, 1440);
  }

  void _scheduleSurroundingPrecache(int index) {
    _precacheDebounceTimer?.cancel();
    _precacheDebounceTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted || _isExiting) return;
      _prefetchNextPages(index + 1);
      _precacheSurroundingPages(index);
    });
  }
  double _currentScrollOffset() => 0.0;
  double _offsetForPage(int index) => 0.0;
  bool _computeWebtoonIsAtEnd({double? scrollOffset}) => false;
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

  void _updatePullProgress({required bool isTop, required double amount}) {
    final progress = (amount / _MangaReaderScreenState._pullThreshold).clamp(0.0, 1.2);
    if (isTop) {
      _pullTopNotifier.value = progress;
      _pullBottomNotifier.value = 0.0;
      _isHapticTriggeredBottom = false;
      if (progress >= 1.0 && !_isHapticTriggeredTop) {
        HapticFeedback.lightImpact();
        _isHapticTriggeredTop = true;
      } else if (progress < 1.0) {
        _isHapticTriggeredTop = false;
      }
    } else {
      _pullBottomNotifier.value = progress;
      _pullTopNotifier.value = 0.0;
      _isHapticTriggeredTop = false;
      if (progress >= 1.0 && !_isHapticTriggeredBottom) {
        HapticFeedback.lightImpact();
        _isHapticTriggeredBottom = true;
      } else if (progress < 1.0) {
        _isHapticTriggeredBottom = false;
      }
    }
  }

  bool _handleWebtoonScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;

    if (_isSliderDragging &&
        notification is! ScrollEndNotification &&
        notification is! UserScrollNotification) {
      return false;
    }

    if (notification is ScrollStartNotification) {
      if (_showControls && !_isSliderDragging && !_showAutoScrollPanel && !_applyingResume) {
        _hideControls();
      } else if (!_showControls) {
        _hideStatusBarNow();
      }
      if (notification.dragDetails != null) {
        _isUserDragging = true;
        _isSliderDragging = false;
        _targetScrollOffset = null;
        _targetPageIndex = null;
        _cancelWebtoonResume();
      }
    }

    if (!_pullGestureEnabled || _isWebtoonZoomedNotifier.value) return false;

    if (notification is ScrollUpdateNotification) {
      final pixels = notification.metrics.pixels;
      final maxExtent = notification.metrics.maxScrollExtent;
      _lastKnownScrollOffset = pixels;

      if (_isUserDragging && !_isLoading && !_isChangingChapter) {
        if (pixels < 0) {
          _updatePullProgress(isTop: true, amount: -pixels);
        } else if (maxExtent > 0 && pixels > maxExtent) {
          _updatePullProgress(isTop: false, amount: pixels - maxExtent);
        } else if (pixels > 0 && maxExtent > 0 && pixels < maxExtent) {
          _resetPullState();
        }
      }
    } else if (notification is OverscrollNotification) {
      if (_isUserDragging &&
          notification.dragDetails != null &&
          !_isLoading &&
          !_isChangingChapter) {
        if (notification.overscroll < 0) {
          final delta = -notification.overscroll;
          if (_accumulatedOverscrollBottom > 0) {
            _accumulatedOverscrollBottom =
                (_accumulatedOverscrollBottom - delta).clamp(0.0, double.infinity);
            _updatePullProgress(isTop: false, amount: _accumulatedOverscrollBottom);
          } else {
            _accumulatedOverscrollTop += delta;
            _updatePullProgress(isTop: true, amount: _accumulatedOverscrollTop);
          }
        } else if (notification.overscroll > 0) {
          final delta = notification.overscroll;
          if (_accumulatedOverscrollTop > 0) {
            _accumulatedOverscrollTop =
                (_accumulatedOverscrollTop - delta).clamp(0.0, double.infinity);
            _updatePullProgress(isTop: true, amount: _accumulatedOverscrollTop);
          } else {
            _accumulatedOverscrollBottom += delta;
            _updatePullProgress(isTop: false, amount: _accumulatedOverscrollBottom);
          }
        }
      }
    } else if (notification is ScrollEndNotification) {
      if (!_isUserDragging && !_isSliderDragging) {
        _handlePullRelease();
      }
    }
    return false;
  }

  String? _resolvedPageUrl(MangaPage page) {
    final primary = page.url.trim().isNotEmpty ? page.url : (page.directUrl ?? '');
    return CachedCover.normalizeUrl(primary);
  }

  Map<String, String> _pageHeadersFor(String normalizedUrl) {
    final refHeaders = refererFor(normalizedUrl, source: widget.source);
    final chapterReferer = _chapterPages?.referer;
    return <String, String>{
      ...refHeaders,
      if (chapterReferer != null && chapterReferer.isNotEmpty)
        'Referer': chapterReferer,
    };
  }

  Future<void> _downloadPageToCache(MangaPage page) async {
    final url = _resolvedPageUrl(page);
    if (url == null || url.isEmpty) return;
    if (!_prefetchedUrls.add(url)) return;
    try {
      final existing = await MangaCoverCacheManager.instance.getFileFromCache(url);
      if (existing != null && existing.file.existsSync()) return;
      if (!mounted || _isExiting) return;
      await MangaCoverCacheManager.instance.downloadFile(
        url,
        authHeaders: _pageHeadersFor(url),
      );
    } catch (_) {
      // Fallback ke directUrl jika primaryUrl (mis. proxyUrl) gagal di-prefetch
      final directRaw = page.directUrl?.trim() ?? '';
      final directNorm = CachedCover.normalizeUrl(directRaw);
      if (directNorm != null && directNorm.isNotEmpty && directNorm != url) {
        try {
          final existing = await MangaCoverCacheManager.instance.getFileFromCache(directNorm);
          if (existing == null || !existing.file.existsSync()) {
            if (mounted && !_isExiting) {
              await MangaCoverCacheManager.instance.downloadFile(
                directNorm,
                authHeaders: _pageHeadersFor(directNorm),
              );
            }
          }
          return;
        } catch (_) {}
      }
      // Allow later retry if prefetch failed
      _prefetchedUrls.remove(url);
    }
  }

  void _prefetchNextPages(int start) {
    const lookahead = 4;
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) return;
    final safeStart = start.clamp(0, pages.length);
    final end = (safeStart + lookahead).clamp(0, pages.length);
    for (int i = safeStart; i < end; i++) {
      unawaited(_downloadPageToCache(pages[i]));
    }
  }

  void _precacheSurroundingPages(int index) {
    if (!mounted || _isExiting) return;
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) return;

    final memCacheWidth = _readerMemCacheWidth(context);
    final targets = _readerMode == ReaderMode.webtoon
        ? <int>{index + 1, index + 2}
        : <int>{
            index + 1,
            index - 1,
            if (_isDualPageActive) index + 2,
          };

    for (final idx in targets) {
      if (idx < 0 || idx >= pages.length) continue;
      final url = _resolvedPageUrl(pages[idx]);
      if (url == null || url.isEmpty) continue;
      final provider = CachedNetworkImageProvider(
        url,
        cacheManager: MangaCoverCacheManager.instance,
        headers: _pageHeadersFor(url),
      );
      final sizedProvider = ResizeImage.resizeIfNeeded(
        memCacheWidth > 0 ? memCacheWidth : null,
        null,
        provider,
      );
      unawaited(
        precacheImage(
          sizedProvider,
          context,
          onError: (_, _) {},
        ),
      );
    }
  }

  Future<void> _prefetchAllPages() async {
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) return;
    final chapterSlug = _currentChapter.slug;
    const concurrency = 2;

    // Prioritize from the current reading position forward, then wrap around
    final startIdx = _currentPageIndex.clamp(0, pages.length - 1);
    final ordered = <MangaPage>[
      ...pages.sublist(startIdx),
      ...pages.sublist(0, startIdx),
    ];

    for (int i = 0; i < ordered.length; i += concurrency) {
      if (!mounted || _isExiting || _currentChapter.slug != chapterSlug) return;
      final batch = ordered.skip(i).take(concurrency).toList();
      await Future.wait(batch.map((page) async {
        if (!mounted || _isExiting || _currentChapter.slug != chapterSlug) return;
        await _downloadPageToCache(page);
      }));
    }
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
  double? _computeResumeRatio(int pageIndex) {
    final ratio = widget.initialPageOffsetRatio;
    if (ratio != null && ratio > 0) return ratio.clamp(0.0, 1.0);
    return null;
  }

  @override
  void dispose() {
    _isExiting = true;
    _stopAutoScroll();
    _clockTimer?.cancel();
    _batteryTimer?.cancel();
    _currentTimeNotifier.dispose();
    _batteryLevelNotifier.dispose();
    _controlsAutoHideTimer?.cancel();
    _webtoonJumpTimer?.cancel();
    _webtoonJumpFollowTimer?.cancel();
    _toastHideTimer?.cancel();
    _toastAnimController?.dispose();
    _cancelWebtoonResume();
    _mangaPageViewController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _progressSaveDebounce?.cancel();
    _precacheDebounceTimer?.cancel();
    _resumeSettleTimer?.cancel();
    PaintingBinding.instance.imageCache.clear();
    _resumeFollowTimer?.cancel();
    if (!_resumePending && !_applyingResume && !_savedOnExit) {
      _savedOnExit = true;
      _saveProgress(isClosing: true);
    }
    LocalStorage.clearActiveReaderSession();
    _recordSessionStats();
    NetworkService.isConnectedNotifier.removeListener(_onConnectivityChanged);
    _webtoonTransformController.removeListener(_onWebtoonTransformChanged);
    _webtoonTransformController.dispose();
    _isWebtoonZoomedNotifier.dispose();
    _pullTopNotifier.dispose();
    _pullBottomNotifier.dispose();
    _currentPageNotifier.dispose();
    _pageController.dispose();
    _scrollController.dispose();
    // Kembalikan orientasi layar ke Potret standar aplikasi
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    _statusBarAutoHideTimer?.cancel();
    SystemChrome.setSystemUIChangeCallback(null);
    _deviceChannel.invokeMethod('setReaderImmersive', {'enable': false});
    // Kembalikan status bar saat keluar dari reader
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.top],
    );
    // Matikan cegah layar mati
    if (LocalStorage.isKeepScreenOn()) {
      _deviceChannel.invokeMethod('setKeepScreenOn', {'enable': false});
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).viewPadding.bottom;
    final topPadding = MediaQuery.of(context).viewPadding.top;
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final totalPages = _chapterPages?.totalPages ?? 1;

    // Current chapter display ΓÇö use position in list (1-indexed from oldest)
    // e.g. if reading Ch 22.5 which is the 23rd item, show "23/37"
    final chIdx = _findChapterIndex(_currentChapter);
    // chapters are sorted ascending (Ch1 = index 0), so position = chIdx + 1
    final chapterPosition = chIdx >= 0 ? chIdx + 1 : '?';
    final totalChapters = _chapters.length;
    final totalPagesDisplay = _isLoading ? '...' : '$totalPages';

    return PopScope(
      canPop: !_showAutoScrollPanel,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _isExiting = true;
          _captureWebtoonAnchor();
          _cancelWebtoonResume();
          if (!_resumePending && !_applyingResume && !_savedOnExit) {
            _savedOnExit = true;
            _saveProgress(isClosing: true);
          }
          LocalStorage.clearActiveReaderSession();
          return;
        }
        _hideAutoScrollPanel();
      },
      child: ScaffoldMessenger(
        key: _messengerKey,
        child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            // Reader content
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapUp: _handleReaderTap,
              onLongPress: _showReaderSettingsSheet,
              child: RepaintBoundary(
                child: _buildReaderBody(),
              ),
            ),

            // ΓöÇΓöÇ HUD Top InfoBar (Kotatsu Image 2: Shown when controls are hidden) ΓöÇΓöÇ
            if (!_showControls)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: RepaintBoundary(
                  child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: isLandscape ? 36 : 14,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Left HUD: Bab X/Y Hlm. A/B   Z%
                    ValueListenableBuilder<int>(
                      valueListenable: _currentPageNotifier,
                      builder: (context, pageIndex, _) {
                        final pageDisplay = _formatPageDisplay(pageIndex, totalPages);
                        final chIdx = _findChapterIndex(_currentChapter);
                        final int percentRead;
                        if (totalChapters > 0 && chIdx >= 0) {
                          final pageFrac = (!_isLoading && totalPages > 0) ? (pageIndex + 1) / totalPages : 0.0;
                          final raw = (((chIdx + pageFrac) / totalChapters) * 100).round();
                          final remaining = totalChapters - (chIdx + 1);
                          final isLastCh = (chIdx == totalChapters - 1);
                          final isDone = isLastCh && (!_isLoading && totalPages > 0 && pageIndex + 1 >= totalPages);
                          if (isDone) {
                            percentRead = 100;
                          } else if (remaining >= 2) {
                            percentRead = raw.clamp(0, remaining >= 3 ? 97 : 98);
                          } else {
                            percentRead = raw.clamp(0, 99);
                          }
                        } else if (!_isLoading && totalPages > 0) {
                          percentRead = (((pageIndex + 1) / totalPages) * 100).clamp(0, 100).round();
                        } else {
                          percentRead = 0;
                        }
                        return Text(
                          'Bab $chapterPosition/$totalChapters  Hlm. $pageDisplay/$totalPagesDisplay    $percentRead%',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.normal,
                            shadows: [
                              Shadow(offset: Offset(-1, -1), color: Colors.black87, blurRadius: 3),
                              Shadow(offset: Offset(1, -1), color: Colors.black87, blurRadius: 3),
                              Shadow(offset: Offset(1, 1), color: Colors.black87, blurRadius: 3),
                              Shadow(offset: Offset(-1, 1), color: Colors.black87, blurRadius: 3),
                            ],
                          ),
                        );
                      },
                    ),

                    // Right HUD: Battery + Time
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.battery_5_bar_rounded,
                          size: 14,
                          color: Colors.white,
                          shadows: [
                            Shadow(offset: Offset(0, 1), color: Colors.black87, blurRadius: 3),
                          ],
                        ),
                        const SizedBox(width: 4),
                        ValueListenableBuilder<int?>(
                          valueListenable: _batteryLevelNotifier,
                          builder: (context, batteryLevel, _) {
                            return ValueListenableBuilder<String>(
                              valueListenable: _currentTimeNotifier,
                              builder: (context, currentTime, _) {
                                return Text(
                                  '${batteryLevel ?? 70}%  $currentTime',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.normal,
                                    shadows: [
                                      Shadow(offset: Offset(-1, -1), color: Colors.black87, blurRadius: 3),
                                      Shadow(offset: Offset(1, -1), color: Colors.black87, blurRadius: 3),
                                      Shadow(offset: Offset(1, 1), color: Colors.black87, blurRadius: 3),
                                      Shadow(offset: Offset(-1, 1), color: Colors.black87, blurRadius: 3),
                                    ],
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
                ),
                ),
              ),

            // ΓöÇΓöÇ Top App Bar (Kotatsu Image 1: Solid M3 Toolbar) ΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇ
            AnimatedPositioned(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              top: _showControls ? 0 : -130,
              left: 0,
              right: 0,
              child: RepaintBoundary(
                child: Container(
                padding: EdgeInsets.only(
                  top: topPadding > 0 ? topPadding + 4 : (isLandscape ? 4 : 8),
                  bottom: isLandscape ? 4 : 8,
                  left: isLandscape ? 28 : 4,
                  right: isLandscape ? 28 : 12,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xFF16151A),
                  border: Border(
                    bottom: BorderSide(color: Color(0xFF2C2A34), width: 0.8),
                  ),
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      onPressed: _exitReader,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _showChapterListBottomSheet,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.mangaTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    _currentChapter.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.7),
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 16,
                                  color: Colors.white.withValues(alpha: 0.7),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    // More Menu (Share & Download)
                    PopupMenuButton<String>(
                      iconSize: 22,
                      icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                      tooltip: 'Opsi Lainnya',
                      onOpened: () {
                        _controlsAutoHideTimer?.cancel();
                        _isPopupMenuOpen = true;
                      },
                      onCanceled: () {
                        _isPopupMenuOpen = false;
                        if (mounted && _showControls) {
                          _scheduleAutoHideControls(duration: const Duration(seconds: 3));
                        }
                      },
                      onSelected: (value) {
                        _isPopupMenuOpen = false;
                        if (mounted && _showControls) {
                          _scheduleAutoHideControls(duration: const Duration(seconds: 3));
                        }
                        switch (value) {
                          case 'share':
                            _shareCurrentPage();
                            break;
                          case 'download':
                            _saveCurrentPageToGallery();
                            break;
                          case 'switch_url':
                            _showSwitchPageUrlDialog();
                            break;
                        }
                      },
                      itemBuilder: (context) {
                        final theme = Theme.of(context);
                        return [
                          PopupMenuItem(
                            value: 'share',
                            height: 40,
                            child: Row(
                              children: [
                                Icon(Icons.share_outlined, size: 18,
                                    color: theme.colorScheme.onSurface),
                                const SizedBox(width: 10),
                                Text('Bagikan Halaman',
                                    style: TextStyle(fontSize: 13,
                                        color: theme.colorScheme.onSurface)),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'download',
                            height: 40,
                            child: Row(
                              children: [
                                Icon(Icons.download_rounded, size: 18,
                                    color: theme.colorScheme.onSurface),
                                const SizedBox(width: 10),
                                Text('Simpan ke Galeri',
                                    style: TextStyle(fontSize: 13,
                                        color: theme.colorScheme.onSurface)),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'switch_url',
                            height: 40,
                            child: Row(
                              children: [
                                Icon(Icons.swap_horiz_rounded, size: 18,
                                    color: theme.colorScheme.onSurface),
                                const SizedBox(width: 10),
                                Text('Ganti URL Gambar',
                                    style: TextStyle(fontSize: 13,
                                        color: theme.colorScheme.onSurface)),
                              ],
                            ),
                          ),
                        ];
                      },
                    ),
                  ],
                ),
              ),
              ),
            ),

            // ΓöÇΓöÇ Floating Auto-Scroll Control FAB ΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇ
            if (_autoScrollEnabled && _showFloatingControl && !_showAutoScrollPanel)
              Positioned(
                bottom: _showControls ? bottomPadding + 70 : bottomPadding + 24,
                right: isLandscape ? 36 : 16,
                child: Material(
                  elevation: 6,
                  color: const Color(0xFF25232C),
                  shape: const CircleBorder(
                    side: BorderSide(color: Color(0xFF3E3B48), width: 1),
                  ),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      setState(() {
                        _isAutoScrollPaused = !_isAutoScrollPaused;
                      });
                      if (_isAutoScrollPaused) {
                        _stopAutoScroll();
                      } else {
                        _startAutoScroll();
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Icon(
                        _isAutoScrollPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  ),
                ),
              ),

            // ΓöÇΓöÇ Bottom Docked Bar (Kotatsu Image 1) ΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇΓöÇ
            AnimatedPositioned(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              bottom: _showControls ? 0 : -140,
              left: 0,
              right: 0,
              child: RepaintBoundary(
                child: Container(
                decoration: const BoxDecoration(
                  color: Color(0xFF16151A),
                  border: Border(
                    top: BorderSide(color: Color(0xFF2C2A34), width: 0.8),
                  ),
                ),
                padding: EdgeInsets.only(
                  bottom: bottomPadding > 0 ? bottomPadding + 6 : (isLandscape ? 6 : 12),
                  top: isLandscape ? 4 : 6,
                  left: isLandscape ? 36 : 8,
                  right: isLandscape ? 36 : 8,
                ),
                child: Row(
                  children: [
                    // Skip Prev Chapter
                    IconButton(
                      iconSize: 30,
                      icon: Icon(
                        Icons.skip_previous_rounded,
                        color: _hasPreviousChapter ? Colors.white : Colors.white38,
                      ),
                      tooltip: 'Chapter Sebelumnya',
                      onPressed: _hasPreviousChapter ? _goToPreviousChapter : null,
                    ),

                    // Page slider with floating indicator (Material 3 Expressive Slider)
                    Expanded(
                      child: _chapterPages != null && _chapterPages!.pages.isNotEmpty
                          ? ValueListenableBuilder<int>(
                              valueListenable: _currentPageNotifier,
                              builder: (context, pageIndex, _) {
                                final totalPages = _chapterPages!.pages.length;
                                final isSinglePage = totalPages <= 1;
                                final double sliderMax = isSinglePage ? 1.0 : (totalPages - 1).toDouble();
                                final int? sliderDivisions = isSinglePage ? null : totalPages - 1;
                                final double sliderVal = isSinglePage
                                    ? 0.0
                                    : pageIndex.toDouble().clamp(0.0, sliderMax);

                                return SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 16,
                                    trackShape: M3ExpressiveSliderTrackShape(
                                      trackHeight: 16,
                                      trackRadius: 8,
                                      divisions: isSinglePage ? 0 : totalPages - 1,
                                    ),
                                    thumbShape: const M3ExpressiveBarThumbShape(
                                      thumbWidth: 4,
                                      thumbHeight: 28,
                                      borderRadius: 2,
                                    ),
                                    tickMarkShape: const RoundSliderTickMarkShape(tickMarkRadius: 0),
                                    activeTrackColor: const Color(0xFF8AB4F8),
                                    inactiveTrackColor: const Color(0xFF363C48),
                                    thumbColor: const Color(0xFF8AB4F8),
                                    overlayColor: const Color(0xFF8AB4F8).withValues(alpha: 0.15),
                                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
                                    showValueIndicator: ShowValueIndicator.onDrag,
                                    valueIndicatorColor: const Color(0xFF252932),
                                    valueIndicatorTextStyle: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  child: Slider(
                                    value: sliderVal,
                                    min: 0,
                                    max: sliderMax,
                                    divisions: sliderDivisions,
                                    label: '${_formatPageDisplay(pageIndex, _chapterPages!.totalPages)} / ${_chapterPages!.totalPages}',
                                    onChangeStart: isSinglePage ? null : (_) {
                                      _controlsAutoHideTimer?.cancel();
                                      _cancelWebtoonResume();
                                      _resumePending = false;
                                      _applyingResume = false;
                                      _resumeToEnd = false;
                                      _webtoonJumpTargetIndex = null;
                                      _webtoonJumpTimer?.cancel();
                                      _webtoonJumpFollowTimer?.cancel();
                                      _isAtEndKnown = false;
                                      setState(() => _isSliderDragging = true);
                                    },
                                    onChanged: isSinglePage ? (_) {} : (val) {
                                      final target = val.round();
                                      _currentPageIndex = target;
                                      _currentPageNotifier.value = target;
                                      if (_readerMode == ReaderMode.webtoon) {
                                        _mangaPageViewController.moveToPage(target);
                                      }
                                    },
                                    onChangeEnd: isSinglePage ? null : (val) {
                                      final targetPage = val.round();
                                      _currentPageIndex = targetPage;
                                      _currentPageNotifier.value = targetPage;
                                      if (_readerMode == ReaderMode.webtoon) {
                                        // MangaPageView: pakai controller untuk jump
                                        _lastWebtoonAnchorPage = null;
                                        _lastWebtoonPageRatio = null;
                                        _lastWebtoonPageOffset = 0.0;
                                        _mangaPageViewController.moveToPage(targetPage);
                                        _isSliderDragging = false;
                                        WidgetsBinding.instance.addPostFrameCallback((_) {
                                          if (mounted && !_isExiting) {
                                            _captureWebtoonAnchor();
                                            _scheduleSaveProgress();
                                          }
                                        });
                                      } else {
                                        _jumpToPage(targetPage);
                                        _isSliderDragging = false;
                                      }
                                      _scheduleAutoHideControls(duration: const Duration(seconds: 3));
                                    },
                                  ),
                                );
                              },
                            )
                          : const SizedBox.shrink(),
                    ),

                    // Skip Next Chapter
                    IconButton(
                      iconSize: 30,
                      icon: Icon(
                        Icons.skip_next_rounded,
                        color: _hasNextChapter ? Colors.white : Colors.white38,
                      ),
                      tooltip: 'Chapter Berikutnya',
                      onPressed: _hasNextChapter ? _goToNextChapter : null,
                    ),

                    // Chapter List Button
                    IconButton(
                      iconSize: 26,
                      icon: const Icon(
                        Icons.format_list_bulleted_rounded,
                        color: Colors.white,
                      ),
                      tooltip: 'Daftar Chapter',
                      onPressed: _showChapterListBottomSheet,
                    ),

                    // More Menu (opens Reader Settings Sheet)
                    IconButton(
                      iconSize: 26,
                      icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                      tooltip: 'Opsi Reader',
                      onPressed: _showReaderSettingsSheet,
                    ),
                  ],
                ),
              ),
              ),
            ),

            if (_showAutoScrollPanel)
              Positioned(
                left: 16,
                right: 16,
                bottom: (_showControls ? 78 : 16) + bottomPadding,
                child: _buildAutoScrollFloatingCard(),
              ),

            // Kotatsu Chapter Announcement HUD Toast (ReaderToastView)
            _buildChapterToast(context),
          ],
        ),
      ),
    ), // Scaffold
    ); // ScaffoldMessenger
  }
}

/// Isolates each webtoon page in a viewport window ([windowRadius] pages around
/// the active page). Pages scrolled far outside the window unmount their heavy
/// decoded GPU textures (`CachedCover` / `WebtoonSafeImage`) and collapse into an
/// identically-sized `SizedBox` so scroll positions stay rock-solid while GPU
/// memory stays bounded even on 300+ page webtoon chapters.
class _WebtoonWindowPage extends StatefulWidget {
  final int index;
  final ValueNotifier<int> currentPageListenable;
  final bool Function() shouldKeepMounted;
  final int windowRadius;
  final WidgetBuilder builder;

  const _WebtoonWindowPage({
    super.key,
    required this.index,
    required this.currentPageListenable,
    required this.shouldKeepMounted,
    this.windowRadius = 8,
    required this.builder,
  });

  @override
  State<_WebtoonWindowPage> createState() => _WebtoonWindowPageState();
}

class _WebtoonWindowPageState extends State<_WebtoonWindowPage> {
  final GlobalKey _measureKey = GlobalKey();
  double? _measuredHeight;
  late bool _isActive;

  @override
  void initState() {
    super.initState();
    _isActive = _computeShouldBeActive();
    widget.currentPageListenable.addListener(_onPageChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _captureSize();
    });
  }

  @override
  void didUpdateWidget(covariant _WebtoonWindowPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentPageListenable != widget.currentPageListenable) {
      oldWidget.currentPageListenable.removeListener(_onPageChanged);
      widget.currentPageListenable.addListener(_onPageChanged);
    }
    _syncActivity();
  }

  @override
  void dispose() {
    widget.currentPageListenable.removeListener(_onPageChanged);
    super.dispose();
  }

  bool _computeShouldBeActive() {
    if (widget.shouldKeepMounted()) return true;
    final dist = (widget.index - widget.currentPageListenable.value).abs();
    if (dist <= widget.windowRadius) return true;
    if (_measuredHeight == null || _measuredHeight! <= 0) return true;
    return false;
  }

  void _captureSize() {
    if (!mounted) return;
    final box = _measureKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.attached && box.hasSize && box.size.height > 0) {
      _measuredHeight = box.size.height;
    }
  }

  void _onPageChanged() {
    if (!mounted) return;
    _syncActivity();
  }

  void _syncActivity() {
    if (_isActive) {
      _captureSize();
    }
    final nextActive = _computeShouldBeActive();
    if (nextActive != _isActive) {
      if (!nextActive && (_measuredHeight == null || _measuredHeight! <= 0)) {
        return;
      }
      setState(() {
        _isActive = nextActive;
      });
      if (nextActive) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _captureSize();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_isActive && _measuredHeight != null && _measuredHeight! > 0) {
      return SizedBox(
        width: double.infinity,
        height: _measuredHeight,
      );
    }

    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _captureSize();
        });
        return false;
      },
      child: RepaintBoundary(
        child: SizeChangedLayoutNotifier(
          child: KeyedSubtree(
            key: _measureKey,
            child: widget.builder(context),
          ),
        ),
      ),
    );
  }
}

/// Kotatsu-style smooth zoomable page item:
/// Uses InteractiveViewer for hardware-accelerated pinch-to-zoom (up to 4.0x).
/// When unzoomed (scale <= 1.05), pan is disabled so PageView swiping receives
/// gestures with zero lag and 120fps tracking.
/// Double-tap recognizer is omitted so tap navigation operates with 0ms arena latency.
class _ZoomablePageItem extends StatefulWidget {
  final Widget child;
  final VoidCallback? onLongPress;

  const _ZoomablePageItem({
    super.key,
    required this.child,
    this.onLongPress,
  });

  @override
  State<_ZoomablePageItem> createState() => _ZoomablePageItemState();
}

class _ZoomablePageItemState extends State<_ZoomablePageItem> {
  late final TransformationController _transformationController;
  bool _isZoomed = false;

  @override
  void initState() {
    super.initState();
    _transformationController = TransformationController();
    _transformationController.addListener(_onTransformationChanged);
  }

  void _onTransformationChanged() {
    final scale = _transformationController.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.05;
    if (zoomed != _isZoomed) {
      setState(() {
        _isZoomed = zoomed;
      });
    }
  }

  @override
  void dispose() {
    _transformationController.removeListener(_onTransformationChanged);
    _transformationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: InteractiveViewer(
        transformationController: _transformationController,
        minScale: 1.0,
        maxScale: 4.0,
        panEnabled: _isZoomed,
        scaleEnabled: true,
        child: RepaintBoundary(child: widget.child),
      ),
    );
  }
}

/// Widget yang mengukur tinggi child-nya setelah layout selesai
class MeasuredPageWidget extends StatefulWidget {
  final Widget child;
  final ValueChanged<double> onHeight;

  const MeasuredPageWidget({super.key, required this.child, required this.onHeight});

  @override
  State<MeasuredPageWidget> createState() => _MeasuredPageWidgetState();
}

class _MeasuredPageWidgetState extends State<MeasuredPageWidget> with AutomaticKeepAliveClientMixin {
  final GlobalKey _key = GlobalKey();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    final ctx = _key.currentContext;
    if (ctx == null) return;
    final box = ctx.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      widget.onHeight(box.size.height);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
        return false;
      },
      child: SizeChangedLayoutNotifier(
        child: Container(key: _key, child: widget.child),
      ),
    );
  }
}

/// Material 3 Expressive Slider - Track Shape berbentuk kapsul/pill tebal dengan titik putih
class M3ExpressiveSliderTrackShape extends SliderTrackShape {
  final double trackHeight;
  final double trackRadius;
  final int divisions;

  const M3ExpressiveSliderTrackShape({
    this.trackHeight = 16.0,
    this.trackRadius = 8.0,
    this.divisions = 0,
  });

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    // Inset travel range so pill caps extend naturally on both sides
    final double trackLeft = offset.dx + 10.0;
    final double trackTop = offset.dy + (parentBox.size.height - trackHeight) / 2;
    final double trackWidth = (parentBox.size.width - 20.0).clamp(0.0, double.infinity);
    return Rect.fromLTWH(trackLeft, trackTop, trackWidth, trackHeight);
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
  }) {
    final Rect trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );

    final Canvas canvas = context.canvas;
    final Color inactiveColor = sliderTheme.inactiveTrackColor ?? const Color(0xFF363C48);
    final Color activeColor = sliderTheme.activeTrackColor ?? const Color(0xFF8AB4F8);

    // Pill background extends 6px beyond thumb limits on left & right
    final Rect pillRect = Rect.fromLTRB(
      trackRect.left - 6.0,
      trackRect.top,
      trackRect.right + 6.0,
      trackRect.bottom,
    );
    final RRect fullTrackRRect = RRect.fromRectAndRadius(
      pillRect,
      Radius.circular(trackRadius),
    );

    // 1. Draw Inactive Track (Full rounded pill background)
    final Paint inactivePaint = Paint()
      ..color = inactiveColor
      ..style = PaintingStyle.fill;
    canvas.drawRRect(fullTrackRRect, inactivePaint);

    // 2. Draw Active Track (From pillRect.left to thumbCenter.dx)
    final double activeRight = thumbCenter.dx.clamp(pillRect.left, pillRect.right);
    if (activeRight > pillRect.left) {
      final Rect activeRect = Rect.fromLTRB(
        pillRect.left,
        pillRect.top,
        activeRight,
        pillRect.bottom,
      );
      canvas.save();
      canvas.clipRRect(fullTrackRRect);
      final Paint activePaint = Paint()
        ..color = activeColor
        ..style = PaintingStyle.fill;
      canvas.drawRect(activeRect, activePaint);
      canvas.restore();
    }

    // 3. Draw Discrete White Dots (Seperti di foto Kotatsu)
    if (divisions > 1) {
      final double trackWidth = trackRect.width;
      final double centerY = trackRect.center.dy;

      int step = 1;
      final double spacing = trackWidth / divisions;
      if (spacing < 8.0) {
        step = (8.0 / spacing).ceil();
      }

      for (int i = 0; i <= divisions; i += step) {
        final double dotX = trackRect.left + (i * (trackWidth / divisions));

        // Lewati jika tertutup oleh handle thumb vertikal
        if ((dotX - thumbCenter.dx).abs() < 4.0) continue;

        final bool isActive = dotX < thumbCenter.dx;
        final Paint dotPaint = Paint()
          ..color = isActive
              ? const Color(0xFF142033)
              : Colors.white
          ..style = PaintingStyle.fill;

        canvas.drawCircle(Offset(dotX, centerY), 2.0, dotPaint);
      }
    }
  }
}

/// Material 3 Expressive Slider - Thumb berbentuk bar/garis vertikal dengan sudut membulat
class M3ExpressiveBarThumbShape extends SliderComponentShape {
  final double thumbWidth;
  final double thumbHeight;
  final double borderRadius;

  const M3ExpressiveBarThumbShape({
    this.thumbWidth = 4.0,
    this.thumbHeight = 28.0,
    this.borderRadius = 2.0,
  });

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) {
    return Size(thumbWidth, thumbHeight);
  }

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final Canvas canvas = context.canvas;
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: center,
        width: thumbWidth,
        height: thumbHeight,
      ),
      Radius.circular(borderRadius),
    );

    final paint = Paint()
      ..color = sliderTheme.thumbColor ?? const Color(0xFF8AB4F8)
      ..style = PaintingStyle.fill;

    canvas.drawRRect(rect, paint);
  }
}

/// Material 3 Expressive Slider - Tick mark berupa titik putih/gelap di dalam track
class M3ExpressiveTickMarkShape extends SliderTickMarkShape {
  final double tickRadius;

  const M3ExpressiveTickMarkShape({this.tickRadius = 1.8});

  @override
  Size getPreferredSize({
    required SliderThemeData sliderTheme,
    required bool isEnabled,
  }) {
    return Size.fromRadius(tickRadius);
  }

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    required bool isEnabled,
  }) {
    // Sembunyikan titik yang berada tepat di bawah handle thumb
    if ((center.dx - thumbCenter.dx).abs() < 4) return;

    final bool isActive = center.dx < thumbCenter.dx;
    final Color dotColor = isActive
        ? const Color(0xFF142033)
        : Colors.white.withValues(alpha: 0.95);

    final Paint paint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill;

    context.canvas.drawCircle(center, tickRadius, paint);
  }
}

// WebtoonSmoothScrollPhysics has been moved to webtoon_scroll_physics.dart
// and is imported at the top of this file.
