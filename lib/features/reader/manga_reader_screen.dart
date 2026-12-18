import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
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

  // Controller untuk MangaPageView (webtoon & paged mode)
  final MangaPageViewController _mangaPageViewController = MangaPageViewController();

  /// Track which pages failed to load so they can be reloaded automatically when internet reconnects.
  final Set<int> _failedPageIndices = {};
  /// Per-page retry counter to force fresh widget state when retrying.
  final Map<int, int> _pageRetryCounters = {};
  final ValueNotifier<int> _retryTriggerNotifier = ValueNotifier<int>(0);
  int _globalRetryCounter = 0;

  /// Pixel dimensions of page images, resolved from the encoded file header
  /// (cheap: no full bitmap decode). The webtoon reader uses these to size the
  /// loading placeholder with the *real* aspect ratio, so a page keeps the same
  /// height when its bitmap finally decodes — no layout shift/glitch.
  final Map<String, Size> _pagePixelSizes = {};
  final Set<String> _pendingPageSizeProbes = {};

  /// Bumped whenever a new page dimension is discovered so already-built pages
  /// rebuild their placeholder with the exact ratio before the image lands.
  final ValueNotifier<int> _pagePixelSizeNotifier = ValueNotifier<int>(0);

  /// Rasio halaman terakhir yang ukurannya berhasil dibaca. Dipakai sebagai
  /// tebakan untuk halaman lain di bab yang sama (halaman satu bab hampir selalu
  /// identik), tanpa perlu memindai semua halaman.
  Size? _lastKnownPagePixelSize;

  /// Stable merged listenable for page widgets: a page rebuilds both on retry
  /// and when its exact dimensions become known.
  late final Listenable _pageRenderListenable =
      Listenable.merge([_retryTriggerNotifier, _pagePixelSizeNotifier]);

  /// Keys for the viewport and page items, so save/resume can anchor on the
  /// real rendered position of a page inside the viewport instead of relying on
  /// global strip progress (which drifts as unloaded pages change height).
  final GlobalKey _webtoonViewportKey = GlobalKey();
  final Map<int, GlobalKey> _pageKeys = {};
  final Map<int, double> _knownPageHeights = {};
  bool _aboveViewportCompScheduled = false;
  final Map<int, double> _pendingResizedPages = {};
  double _lastWebtoonProgress = 0.0;
  bool _isScrollingUp = false;
  bool _resumeFollowAnchor = false;
  bool _resumeFromSlider = false;
  bool _resumeAnchorScheduled = false;
  Timer? _resumeFollowTimer;
  Timer? _prefetchAllTimer;
  double? _lastResumeObservedTop;
  double? _lastResumeAppliedDelta;
  int? _lastWebtoonAnchorPage;
  double _lastWebtoonPageOffset = 0.0;
  double? _lastWebtoonPageRatio;
  int _webtoonRawPageIndex = 0;
  bool _savedOnExit = false;

  /// Gerbang aktivitas gulir: selama user masih menggulir, animasi di dalam
  /// halaman (spinner placeholder, fade) dibekukan supaya frame scroll tidak
  /// berebut dengan animasi yang praktis tidak sempat dilihat. Terukur ~1.1-1.3
  /// ms per event scroll untuk spinner yang berputar.
  ///
  /// Satu Timer yang menjadwalkan ulang dirinya sendiri + dirty flag: bukan
  /// cancel + alokasi Timer per event, dan bukan deadline wall-clock
  /// (DateTime.now) — itu rusak di bawah fake clock widget test, deferred work
  /// tidak pernah jalan.
  final ValueNotifier<bool> _scrollingNotifier = ValueNotifier<bool>(false);
  Timer? _scrollIdleTimer;
  bool _scrollTickDirty = false;
  static const Duration _scrollIdleDelay = Duration(milliseconds: 180);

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
  bool _targetInitialPageAtEnd = false;
  bool _isExiting = false;
  bool _resumeToEnd = false;

  // Lebar layout terakhir yang digunakan untuk pengukuran halaman.
  // Dipakai untuk mendeteksi perubahan orientasi/ukuran layar di didChangeMetrics.
  double _lastLayoutWidth = 0.0;

  bool _pullGestureEnabled = true;

  // Smooth Tap Navigation Chaining (Kotatsu-Redo)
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

    final savedMode = LocalStorage.getReaderMode(source: widget.source);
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

    // Registrasi sesi reader aktif di post-frame agar initState tidak memblokir transisi buka halaman
    final sessionPayload = {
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
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isExiting) {
        LocalStorage.saveActiveReaderSession(sessionPayload);
      }
    });

    WidgetsBinding.instance.addObserver(this);
    NetworkService.isConnectedNotifier.addListener(_onConnectivityChanged);
    _targetInitialPageAtEnd = widget.startAtEnd;
    _loadChapterPages(isInitial: true);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _lastLayoutWidth = MediaQuery.sizeOf(context).width;
    });

    // Auto-hide controls setelah 3 detik saat masuk ke manga reader
    _scheduleAutoHideControls(duration: const Duration(seconds: 3));
  }

  /// Commits the final reading position exactly once, no matter how the reader is
  /// dismissed: the app-bar back button, the Android back gesture (PopScope) or a
  /// programmatic pop all end up here, so every exit path agrees on whether the
  /// chapter was finished. Saving "not completed" from one path and "completed"
  /// from another is what left the last chapter at 99% with a stale page.
  Future<void> _commitReadingPosition() async {
    if (_savedOnExit) return;
    // Resume/jump yang belum selesai bukan alasan untuk melewatkan commit:
    // posisi tujuan sudah dipegang _currentPageIndex, jadi itulah yang disimpan.
    // Melewatkannya membuat record tertinggal di posisi lama (mis. halaman 11/13,
    // percent 0.99) sehingga badge tidak pernah centang dan "Lanjut" mendarat
    // sebelum ujung bab.
    final resumeInFlight = _resumePending || _applyingResume;
    if (!resumeInFlight) _captureWebtoonAnchor();
    _cancelWebtoonResume();
    _isSliderDragging = false;
    _isExiting = true;
    _savedOnExit = true;
    final pagesCount = _chapterPages?.pages.length ?? 0;
    final atChapterEnd = pagesCount > 0 &&
        (_currentPageIndex >= pagesCount - 1 ||
            (_readerMode == ReaderMode.webtoon && _lastWebtoonProgress >= 0.998));
    await _saveProgress(
      isClosing: true,
      markAsCompleted: _nextChapter == null && atChapterEnd,
      trustCurrentIndex: resumeInFlight,
    );
  }

  Future<void> _exitReader() async {
    await _commitReadingPosition();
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

      // Sinkronkan lebar layout & posisi MangaPageView saat orientasi layar berganti antara Potret dan Lanskap
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final newWidth = MediaQuery.sizeOf(context).width;
        if ((_lastLayoutWidth - newWidth).abs() > 10) {
          _lastLayoutWidth = newWidth;
          if (_readerMode != ReaderMode.webtoon && _chapterPages != null && !_isLoading) {
            final target = _isDualPageActive
                ? _spreadIndexForPage(_currentPageIndex, _currentSpreads)
                : _currentPageIndex;
            _mangaPageViewController.moveToPage(target);
          }
        }
      });
    }
  }

  /// Wrapper untuk [setState] yang bisa dipanggil dari extension methods
  /// di file `part of` tanpa `invalid_use_of_protected_member` warning.
  // ignore: use_setstate_synchronously
  void _update(VoidCallback fn) => setState(fn);

  void _onPageImageLoaded(int index) {
    _loadedPages.add(index);
    if (_resumeFollowAnchor && !_isExiting && (index <= _resumePageIndex + 2 || _resumeToEnd)) {
      _lastResumeObservedTop = null;
      _lastResumeAppliedDelta = null;
      _scheduleWebtoonResumeAnchor();
    }
  }

  void _onPageImageSizeKnown(MangaPage page, int index, Size pixelSize) {
    if (pixelSize.width <= 0 || pixelSize.height <= 0) return;
    final url = _resolvedPageUrl(page);
    if (url == null || url.isEmpty) return;
    _pagePixelSizes[url] = pixelSize;
    _lastKnownPagePixelSize = pixelSize;
    unawaited(LocalStorage.savePagePixelSize(url, pixelSize.width, pixelSize.height));
  }
  bool _saveProgressDirty = false;

  void _scheduleSaveProgress() {
    _saveProgressDirty = true;
    _progressSaveDebounce ??= Timer(const Duration(milliseconds: 500), () {
      _progressSaveDebounce = null;
      if (!mounted) return;
      if (_saveProgressDirty && _scrollingNotifier.value) {
        _saveProgressDirty = false;
        _scheduleSaveProgress();
        return;
      }
      _saveProgressDirty = false;
      _saveProgress();
    });
  }

  /// Dipanggil dari setiap perubahan offset scroll (drag, fling, auto-scroll).
  void _markScrollActivity() {
    _scrollTickDirty = true;
    if (!_scrollingNotifier.value) _scrollingNotifier.value = true;
    _scrollIdleTimer ??= Timer(_scrollIdleDelay, _onScrollIdleTick);
  }

  void _onScrollIdleTick() {
    _scrollIdleTimer = null;
    if (_scrollTickDirty) {
      // Masih ada gerakan sejak tick terakhir: jadwalkan ulang tanpa menyentuh
      // notifier, supaya halaman tidak ikut rebuild tiap 180 ms.
      _scrollTickDirty = false;
      _scrollIdleTimer = Timer(_scrollIdleDelay, _onScrollIdleTick);
      return;
    }
    _scrollingNotifier.value = false;
  }

  int _readerMemCacheWidth(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final logicalWidth = isLandscape && size.width > 720 ? 720.0 : size.width;
    // Clamp ke 720px max — cukup tajam di layar HP, decode lebih cepat dari 1080px.
    // Ini yang paling berdampak pada freeze saat scroll karena decode jadi ~2x lebih cepat.
    return (logicalWidth * 1.5).round().clamp(360, 720);
  }

  /// Logical width a webtoon page is rendered at (matches the maxWidth cap used
  /// by [_buildWebtoonPageImage]).
  double _webtoonDisplayWidth(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    if (size.width <= 0) return 0;
    return (isLandscape && size.width > 720) ? 720.0 : size.width;
  }

  /// Reads the pixel size of a page image straight from its encoded file header.
  ///
  /// [ui.ImageDescriptor.encoded] parses only the header, so this is orders of
  /// magnitude cheaper than decoding the bitmap — cheap enough to run for every
  /// prefetched page. Knowing the size lets the reader reserve the exact height
  /// of a page up-front, which is what removes the "image jumps when it finally
  /// finishes loading" glitch.
  Future<void> _ensurePagePixelSize(String url) async {
    if (url.isEmpty || _pagePixelSizes.containsKey(url)) return;
    // Jalur sinkron: dimensi yang sudah pernah tersimpan (sesi/bab sebelumnya)
    // langsung dipakai sebelum builder halaman berjalan di frame yang sama,
    // jadi placeholder sudah pas sejak frame pertama.
    final remembered = LocalStorage.getPagePixelSize(url);
    if (remembered != null) {
      _pagePixelSizes[url] = remembered;
      _lastKnownPagePixelSize = remembered;
      return;
    }
    if (_scrollingNotifier.value) return;
    if (!_pendingPageSizeProbes.add(url)) return;
    try {
      final info = await MangaCoverCacheManager.instance.getFileFromCache(url);
      final file = info?.file;
      if (file == null || !file.existsSync() || file.lengthSync() <= 0) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      ui.ImageDescriptor? descriptor;
      try {
        descriptor = await ui.ImageDescriptor.encoded(buffer);
        final w = descriptor.width;
        final h = descriptor.height;
        if (w <= 0 || h <= 0) return;
        final size = Size(w.toDouble(), h.toDouble());
        _pagePixelSizes[url] = size;
        _lastKnownPagePixelSize = size;
        unawaited(LocalStorage.savePagePixelSize(url, size.width, size.height));
      } finally {
        descriptor?.dispose();
        buffer.dispose();
      }
      if (mounted) _pagePixelSizeNotifier.value++;
    } catch (_) {
      // Header unreadable (unsupported format / partial file): keep the
      // aspect-ratio heuristic as the fallback.
    } finally {
      _pendingPageSizeProbes.remove(url);
    }
  }

  /// Height the placeholder of page [index] must occupy so the layout does not
  /// change once the bitmap decodes.
  ///
  /// Priority: exact pixel size of this page → size of a sibling page already
  /// measured in this chapter → [fallbackHeight] (previously measured height, or
  /// the 3x-width guess).
  double _webtoonPlaceholderHeight(
    int index,
    double fallbackHeight, {
    bool preferFallbackOverSibling = false,
  }) {
    final displayWidth = _webtoonDisplayWidth(context);
    if (displayWidth <= 0) return fallbackHeight;

    Size? size;
    final pages = _chapterPages?.pages;
    if (pages != null && index >= 0 && index < pages.length) {
      size = _pagePixelSizes[_resolvedPageUrl(pages[index]) ?? ''];
    }
    return webtoonPlaceholderHeight(
      displayWidth: displayWidth,
      fallbackHeight: fallbackHeight,
      pixelSize: size,
    );
  }

  void _scheduleSurroundingPrecache(int index) {
    _precacheDebounceTimer?.cancel();
    _precacheDebounceTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted || _isExiting) return;
      _prefetchNextPages(index + 1);
      _precacheSurroundingPages(index);
    });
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
    if (!_prefetchedUrls.add(url)) {
      // Already prefetched: still make sure we learned the page dimensions so
      // the placeholder can be sized exactly.
      unawaited(_ensurePagePixelSize(url));
      return;
    }
    try {
      final existing = await MangaCoverCacheManager.instance.getFileFromCache(url);
      if (existing != null && existing.file.existsSync()) {
        unawaited(_ensurePagePixelSize(url));
        return;
      }
      if (!mounted || _isExiting) return;
      await MangaCoverCacheManager.instance.downloadFile(
        url,
        authHeaders: _pageHeadersFor(url),
      );
      // Bytes are on disk now: read the header so the reader knows the exact
      // height to reserve before this page scrolls into view.
      unawaited(_ensurePagePixelSize(url));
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
          unawaited(_ensurePagePixelSize(directNorm));
          return;
        } catch (_) {}
      }
      // Allow later retry if prefetch failed
      _prefetchedUrls.remove(url);
    }
  }

  void _prefetchNextPages(int start) {
    const lookahead = 8;
    const lookbehind = 1;
    final pages = _chapterPages?.pages;
    if (pages == null || pages.isEmpty) return;
    final safeStart = (start - lookbehind).clamp(0, pages.length);
    final end = (start + lookahead).clamp(0, pages.length);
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
        ? <int>{index - 1, index + 1, index + 2, index + 3, index + 4}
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
    final targetItem = _isDualPageActive
        ? _spreadIndexForPage(_resumePageIndex, _currentSpreads)
        : _resumePageIndex;
    _mangaPageViewController.moveToPage(targetItem);
    _resumePending = false;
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
    _toastHideTimer?.cancel();
    _toastAnimController?.dispose();
    _cancelWebtoonResume();
    _mangaPageViewController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _progressSaveDebounce?.cancel();
    _precacheDebounceTimer?.cancel();
    _prefetchAllTimer?.cancel();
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
    _retryTriggerNotifier.dispose();
    _pagePixelSizeNotifier.dispose();
    _currentPageNotifier.dispose();
    _scrollIdleTimer?.cancel();
    _scrollingNotifier.dispose();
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
          _commitReadingPosition();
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
              onTapUp: (!_isLoading && _error == null && _chapterPages != null)
                  ? _handleReaderTap
                  : null,
              onLongPress: (!_isLoading && _error == null && _chapterPages != null)
                  ? _showReaderSettingsSheet
                  : null,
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
                                      setState(() => _isSliderDragging = true);
                                    },
                                    onChanged: isSinglePage ? (_) {} : (val) {
                                      final target = val.round();
                                      _currentPageIndex = target;
                                      _currentPageNotifier.value = target;
                                      if (_readerMode == ReaderMode.webtoon) {
                                        _mangaPageViewController.moveToPage(target);
                                        WidgetsBinding.instance.ensureVisualUpdate();
                                      }
                                    },
                                    onChangeEnd: isSinglePage ? null : (val) {
                                      final targetPage = val.round();
                                      if (_readerMode == ReaderMode.webtoon) {
                                        _scrollToWebtoonPage(targetPage);
                                      } else {
                                        _isSliderDragging = false;
                                        _jumpToPage(targetPage);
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
  final Widget Function(BuildContext context, double? knownHeight) builder;

  const _WebtoonWindowPage({
    super.key,
    required this.index,
    required this.currentPageListenable,
    required this.shouldKeepMounted,
    this.windowRadius = 6,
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
            child: widget.builder(context, _measuredHeight),
          ),
        ),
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

/// Tinggi placeholder halaman webtoon.
///
/// Kalau dimensi asli gambar sudah diketahui, tinggi dihitung dari rasio aslinya
/// sehingga gambar yang selesai dimuat menempati tinggi yang sama persis dan
/// tidak menggeser posisi konten (penyebab "glitch" saat scroll).
double webtoonPlaceholderHeight({
  required double displayWidth,
  required double fallbackHeight,
  Size? pixelSize,
}) {
  if (displayWidth <= 0) return fallbackHeight;
  if (pixelSize == null || pixelSize.width <= 0 || pixelSize.height <= 0) {
    return fallbackHeight;
  }
  return displayWidth * pixelSize.height / pixelSize.width;
}

// WebtoonSmoothScrollPhysics has been moved to webtoon_scroll_physics.dart
// and is imported at the top of this file.
