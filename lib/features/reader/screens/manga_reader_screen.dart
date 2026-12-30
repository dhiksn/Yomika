import 'dart:async';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/network_service.dart';
import '../../../core/storage/cover_cache_manager.dart';
import '../../../core/storage/local_storage.dart';
import '../../../shared/models/chapter.dart';
import '../../../shared/widgets/cached_cover.dart';
import '../../../shared/widgets/error_view.dart';
import '../../translator/widgets/translate_page_picker_sheet.dart';
import '../../translator/widgets/translator_floating_bar.dart';
import '../controllers/reader_controller.dart';
import '../controllers/reader_page_controller.dart';
import '../controllers/reader_progress_controller.dart';
import '../models/reader_mode.dart';
import '../models/reader_state.dart';
import '../providers/reader_providers.dart';
import '../utils/reader_gesture_handler.dart';
import '../utils/reader_image_prefetcher.dart';
import '../utils/reader_progress_helper.dart';
import '../widgets/reader_bottom_bar.dart';
import '../widgets/reader_chapter_list_sheet.dart';
import '../widgets/reader_chapter_toast.dart';
import '../widgets/reader_hud.dart';
import '../widgets/reader_page_view.dart';
import '../widgets/reader_settings_sheet.dart';
import '../widgets/reader_top_bar.dart';

class MangaReaderScreen extends ConsumerStatefulWidget {
  final String mangaTitle;
  final String mangaSlug;
  final String source;
  final String? cover;
  final List<Chapter> chapters;
  final Chapter initialChapter;

  final int initialPage; // 1-indexed, 0 = start from beginning
  final double initialPageOffset;
  final double initialScrollOffset;
  final Map<int, double>? initialPageHeights;
  final double? initialPageOffsetRatio;

  final bool startAtEnd;

  final String origin;
  final String detailsOrigin;
  final String? sourceName;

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

  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  late final ReaderController _readerController;
  late final ReaderPageController _pageController;
  late final ReaderProgressController _progressController;
  late final ReaderImagePrefetcher _prefetcher;

  final Map<int, int> _pageRetryCounters = {};
  final Set<int> _failedPageIndices = {};
  final ValueNotifier<bool> _scrollingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double> _progressNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<String> _timeNotifier = ValueNotifier<String>('');
  final ValueNotifier<int?> _batteryNotifier = ValueNotifier<int?>(null);

  Timer? _controlsAutoHideTimer;
  Timer? _toastHideTimer;
  Timer? _scrollIdleTimer;
  Timer? _clockTimer;
  Timer? _batteryTimer;
  Timer? _singleTapTimer;
  int _lastTapTimeMs = 0;
  Offset? _lastTapPosition;
  static const int _doubleTapWindowMs = 190;
  static const double _doubleTapMaxDistance = 48.0;
  bool? _lastUseLegacyEngine;

  static const _translatorBarDxKey = 'translator_bar_dx';
  static const _translatorBarDyKey = 'translator_bar_dy';

  bool _savedOnExit = false;
  bool _isExiting = false;
  bool _showTranslatorBar = false;
  Offset? _translatorBarOffset;

  // Memoized ReaderPageView so page-index / controls / toast updates don't
  // recreate the entire MangaPageView subtree while scrolling.
  Widget? _cachedReaderPageView;
  Object? _cachedReaderPageViewKey;
  int _pageRetryVersion = 0;

  Future<void> _loadTranslatorBarOffset() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final dx = prefs.getDouble(_translatorBarDxKey);
      final dy = prefs.getDouble(_translatorBarDyKey);
      if (mounted && dx != null && dy != null) {
        setState(() => _translatorBarOffset = Offset(dx, dy));
      }
    } catch (_) {}
  }

  Future<void> _saveTranslatorBarOffset(Offset offset) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_translatorBarDxKey, offset.dx);
      await prefs.setDouble(_translatorBarDyKey, offset.dy);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final initialMode = _loadInitialMode();
    final settings = ref.read(readerSettingsProvider);

    _readerController = ReaderController(
      ref: ref,
      mangaSlug: widget.mangaSlug,
      source: widget.source,
      initialChapters: widget.chapters,
      initialChapter: widget.initialChapter,
      initialMode: initialMode,
    );
    _readerController.addListener(_onReaderStateChanged);

    _pageController = ReaderPageController();
    _progressController = ReaderProgressController(
      mangaSlug: widget.mangaSlug,
      mangaTitle: widget.mangaTitle,
      source: widget.source,
      cover: widget.cover,
      origin: widget.origin,
      detailsOrigin: widget.detailsOrigin,
      sourceName: widget.sourceName,
    );
    _prefetcher = ReaderImagePrefetcher(source: widget.source);

    _applyOrientation(settings.orientation);
    _applyImmersive(settings.immersiveMode);
    _applyKeepScreenOn(settings.keepScreenOn);
    _initClockAndBattery();
    unawaited(_loadTranslatorBarOffset());

    NetworkService.isConnectedNotifier.addListener(_onConnectivityChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadChapter(
        widget.initialChapter,
        isInitial: true,
        startAtEnd: widget.startAtEnd,
      );
    });
  }

  ReaderMode _loadInitialMode() {
    try {
      return ReaderMode.fromStorage(
        LocalStorage.getReaderMode(source: widget.source),
      );
    } catch (_) {
      return ReaderMode.webtoon;
    }
  }

  void _onReaderStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _isExiting = true;
    _controlsAutoHideTimer?.cancel();
    _toastHideTimer?.cancel();
    _scrollIdleTimer?.cancel();
    _clockTimer?.cancel();
    _batteryTimer?.cancel();
    _singleTapTimer?.cancel();

    NetworkService.isConnectedNotifier.removeListener(_onConnectivityChanged);
    WidgetsBinding.instance.removeObserver(this);

    if (!_savedOnExit) {
      _savedOnExit = true;
      _commitProgressOnExit();
    }

    _pageController.dispose();
    _progressController.dispose();
    _prefetcher.dispose();
    _readerController.removeListener(_onReaderStateChanged);
    _readerController.dispose();

    _scrollingNotifier.dispose();
    _progressNotifier.dispose();
    _timeNotifier.dispose();
    _batteryNotifier.dispose();

    _restoreSystemUi();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted && !_readerController.state.showControls) {
        final immersive = ref.read(readerSettingsProvider).immersiveMode;
        if (immersive) _invokeDevice('hideStatusBar');
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _progressController.cancelPendingSave();
      _saveCurrentProgress();
    }
  }

  // ── Native Channel Helpers ────────────────────────────────────────────────

  Future<T?> _invokeDevice<T>(String method, [Map<String, dynamic>? args]) async {
    try {
      return await _deviceChannel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      debugPrint('[ReaderDeviceChannel] $method failed: ${e.message}');
      return null;
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  void _applyImmersive(bool enable) {
    _invokeDevice('setReaderImmersive', {'enable': enable});
    if (enable) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      _invokeDevice('hideStatusBar');
    } else {
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: [SystemUiOverlay.top],
      );
    }
  }

  void _applyKeepScreenOn(bool enable) {
    _invokeDevice('setKeepScreenOn', {'enable': enable});
  }

  void _applyOrientation(String orientation) {
    switch (orientation) {
      case 'portrait':
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ]);
        break;
      case 'landscape':
        SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        break;
      case 'system':
      default:
        SystemChrome.setPreferredOrientations(DeviceOrientation.values);
        break;
    }
  }

  void _restoreSystemUi() {
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    _invokeDevice('setReaderImmersive', {'enable': false});
    _invokeDevice('setKeepScreenOn', {'enable': false});
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.top],
    );
  }

  void _initClockAndBattery() {
    _updateClock();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) => _updateClock());
    _updateBattery();
    _batteryTimer =
        Timer.periodic(const Duration(minutes: 1), (_) => _updateBattery());
  }

  void _updateClock() {
    _timeNotifier.value = DateFormat('HH.mm').format(DateTime.now());
  }

  Future<void> _updateBattery() async {
    final level = await _invokeDevice<int>('getBatteryLevel');
    if (mounted && level != null && level >= 0) {
      _batteryNotifier.value = level;
    }
  }

  // ── Chapter Loading & Navigation ──────────────────────────────────────────

  Future<void> _loadChapter(
    Chapter chapter, {
    bool isInitial = false,
    bool startAtEnd = false,
  }) async {
    _pageRetryCounters.clear();
    _failedPageIndices.clear();
    _prefetcher.reset();

    final res = await _readerController.loadChapter(
      chapter: chapter,
      isInitial: isInitial,
      widgetInitialPage: isInitial ? widget.initialPage : 0,
      widgetInitialRatio: isInitial ? widget.initialPageOffsetRatio : null,
      widgetStartAtEnd: startAtEnd,
    );

    if (!mounted || _isExiting) return;

    final pages = res.pages;
    if (pages == null) return;

    _showChapterToast(_readerController.state.currentChapter.title);

    if (pages.pages.isNotEmpty) {
      final hasResume = _pageController.applyResume(
        totalPages: pages.pages.length,
        mode: _readerController.state.readerMode,
        startAtEnd: res.resolvedStartAtEnd,
        initialPage: res.resolvedInitPage,
        initialPageOffsetRatio: res.resolvedRatio,
        initialPageOffset: isInitial ? widget.initialPageOffset : 0.0,
        initialScrollOffset: isInitial ? widget.initialScrollOffset : 0.0,
        isMounted: () => mounted && !_isExiting,
        onResumeApplied: () {
          _schedulePrefetch();
          _saveCurrentProgress();
        },
      );

      _schedulePrefetch();
      if (!hasResume) {
        _saveCurrentProgress();
      }
      _progressController.resetSessionAnchor(
        _readerController.state.currentPageIndex,
      );
    }
  }

  Future<void> _switchToChapter(
    Chapter chapter, {
    bool startAtEnd = false,
  }) async {
    _progressController.cancelPendingSave();
    unawaited(
      _saveCurrentProgress(
        markAsCompleted:
            _readerController.state.nextChapter?.slug == chapter.slug,
      ),
    );
    await _loadChapter(chapter, isInitial: false, startAtEnd: startAtEnd);
  }

  void _goToPreviousChapter({bool startAtEnd = false}) {
    final prev = _readerController.state.previousChapter;
    if (prev != null) {
      _switchToChapter(prev, startAtEnd: startAtEnd);
    }
  }

  void _goToNextChapter() {
    final next = _readerController.state.nextChapter;
    if (next != null) {
      _switchToChapter(next, startAtEnd: false);
    }
  }

  void _navigateForward() {
    final state = _readerController.state;
    if (state.isLoading || state.chapterPages == null) return;

    if (state.readerMode.isWebtoon) {
      if (state.totalPages > 0 &&
          state.currentPageIndex >= state.totalPages - 1 &&
          state.scrollProgress >= 0.98) {
        if (state.hasNextChapter) {
          _goToNextChapter();
        }
        return;
      }
      final step = MediaQuery.sizeOf(context).height * 0.85;
      _pageController.scrollBy(
        step,
        duration: const Duration(milliseconds: 260),
        curve: Curves.decelerate,
      );
    } else {
      if (state.currentPageIndex < state.totalPages - 1) {
        _pageController.moveToPage(
          state.currentPageIndex + 1,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      } else if (state.hasNextChapter) {
        _goToNextChapter();
      }
    }
  }

  void _navigateBackward() {
    final state = _readerController.state;
    if (state.isLoading || state.chapterPages == null) return;

    if (state.readerMode.isWebtoon) {
      if (state.currentPageIndex <= 0 && state.scrollProgress <= 0.02) {
        if (state.hasPreviousChapter) {
          _goToPreviousChapter(startAtEnd: true);
        }
        return;
      }
      final step = MediaQuery.sizeOf(context).height * 0.85;
      _pageController.scrollBy(
        -step,
        duration: const Duration(milliseconds: 260),
        curve: Curves.decelerate,
      );
    } else {
      if (state.currentPageIndex > 0) {
        _pageController.moveToPage(
          state.currentPageIndex - 1,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      } else if (state.hasPreviousChapter) {
        _goToPreviousChapter(startAtEnd: true);
      }
    }
  }

  // ── Page & Progress Events ────────────────────────────────────────────────

  void _onPageChanged(int index) {
    if (!mounted || _isExiting) return;
    _pageController.recordEnginePage(index);
    if (_pageController.shouldIgnorePageCallback(index)) return;

    final state = _readerController.state;
    if (state.totalPages == 0) return;
    var clamped = index.clamp(0, state.totalPages - 1);
    if (state.readerMode.isWebtoon) {
      if (state.scrollProgress <= 0.005) {
        clamped = 0;
      } else if (state.scrollProgress >= 0.99) {
        clamped = state.totalPages - 1;
      }
    }

    if (clamped != state.currentPageIndex) {
      _readerController.updateState(
        (s) => s.copyWith(currentPageIndex: clamped),
      );
      _progressNotifier.value = _computeOverallProgressRatio(
        _readerController.state,
      );
    }
    _schedulePrefetch();
    _progressController.scheduleDebouncedSave(_saveCurrentProgress);
  }

  void _onProgressChanged(double progress) {
    if (!mounted || _isExiting) return;
    if (_pageController.isApplyingResume || _pageController.isJumpingToPage) {
      return;
    }

    final clamped = progress.clamp(0.0, 1.0);
    final state = _readerController.state;
    int? clampedPage;
    if (state.readerMode.isWebtoon && state.totalPages > 0) {
      if (clamped <= 0.005 &&
          state.currentPageIndex != 0 &&
          !_pageController.isStabilizingResume) {
        clampedPage = 0;
      } else if (clamped >= 0.99 &&
          state.currentPageIndex != state.totalPages - 1) {
        clampedPage = state.totalPages - 1;
      }
    }
    _readerController.updateScrollProgressSilently(clamped);
    final hudRatio = _computeOverallProgressRatio(
      state,
      scrollProgressOverride: clamped,
      pageIndexOverride: clampedPage,
    );
    if ((_progressNotifier.value - hudRatio).abs() >= 0.005 ||
        hudRatio == 0.0 ||
        hudRatio == 1.0) {
      _progressNotifier.value = hudRatio;
    }
    if (clampedPage != null) {
      _readerController.updateState(
        (s) => s.copyWith(
          scrollProgress: clamped,
          currentPageIndex: clampedPage,
        ),
      );
    }
    _progressController.scheduleDebouncedSave(_saveCurrentProgress);
  }

  void _schedulePrefetch() {
    final state = _readerController.state;
    final pages = state.chapterPages;
    if (!mounted || pages == null || pages.pages.isEmpty) return;

    final size = MediaQuery.sizeOf(context);
    final memCacheWidth = (size.width * 1.5).round().clamp(360, 720);

    _prefetcher.scheduleAround(
      context,
      chapterPages: pages,
      currentIndex: state.currentPageIndex,
      memCacheWidth: memCacheWidth,
      isWebtoon: state.readerMode.isWebtoon,
    );
  }

  Future<void> _saveCurrentProgress({bool markAsCompleted = false}) async {
    final state = _readerController.state;
    if (state.chapterPages == null) return;
    final intraPageRatio = state.readerMode.isWebtoon
        ? _pageController.currentIntraPageRatio
        : null;
    await _progressController.saveProgress(
      currentChapter: state.currentChapter,
      chapters: state.chapters,
      chapterPages: state.chapterPages,
      currentPageIndex: state.currentPageIndex,
      scrollProgress: state.scrollProgress,
      intraPageRatio: intraPageRatio,
      markAsCompleted: markAsCompleted,
    );
    await _progressController.saveActiveSession(
      currentChapter: state.currentChapter,
      chapters: state.chapters,
      currentPageIndex: state.currentPageIndex,
      scrollProgress: state.scrollProgress,
      intraPageRatio: intraPageRatio,
    );
  }

  Future<void> _commitProgressOnExit() async {
    _progressController.cancelPendingSave();
    await _saveCurrentProgress();
    _progressController.recordSessionStats(
      _readerController.state.currentPageIndex,
    );
    await _progressController.clearActiveSession();
  }

  Future<void> _exitReader() async {
    if (!_savedOnExit) {
      _savedOnExit = true;
      await _commitProgressOnExit();
    }
    if (mounted) Navigator.pop(context);
  }

  // ── Individual Page Retry & Connectivity ──────────────────────────────────

  void _retrySinglePage(int index) {
    final pages = _readerController.state.chapterPages?.pages;
    if (pages == null || index < 0 || index >= pages.length) return;

    final page = pages[index];
    _evictUrlFromCache(page.url);
    if (page.directUrl != null && page.directUrl!.trim().isNotEmpty) {
      _evictUrlFromCache(page.directUrl!);
    }

    setState(() {
      _failedPageIndices.remove(index);
      _pageRetryCounters[index] = (_pageRetryCounters[index] ?? 0) + 1;
      _pageRetryVersion++;
    });
  }

  void _evictUrlFromCache(String url) {
    if (url.trim().isEmpty) return;
    final norm = CachedCover.normalizeUrl(url);
    if (norm != null) {
      CachedNetworkImage.evictFromCache(
        norm,
        cacheManager: MangaCoverCacheManager.instance,
      );
    }
    CachedNetworkImage.evictFromCache(
      url,
      cacheManager: MangaCoverCacheManager.instance,
    );
  }

  Future<void> _onConnectivityChanged() async {
    if (!mounted || !NetworkService.isConnectedNotifier.value) return;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    final hasInternet = await NetworkService.checkConnection();
    if (!mounted || !hasInternet) return;

    final state = _readerController.state;
    if (state.error != null || state.chapterPages == null) {
      _loadChapter(state.currentChapter);
    } else if (_failedPageIndices.isNotEmpty) {
      final toRetry = _failedPageIndices.toList();
      for (final idx in toRetry) {
        _retrySinglePage(idx);
      }
    }
  }

  // ── Controls, Toasts & Auto-Scroll ────────────────────────────────────────

  void _toggleControls() {
    final next = !_readerController.state.showControls;
    _readerController.updateState((s) => s.copyWith(showControls: next));
    _controlsAutoHideTimer?.cancel();
    final immersive = ref.read(readerSettingsProvider).immersiveMode;
    if (next) {
      if (immersive) {
        _applyImmersive(false);
      }
      _scheduleControlsAutoHide();
    } else {
      if (immersive) {
        _applyImmersive(true);
      }
    }
  }

  void _scheduleControlsAutoHide() {
    _controlsAutoHideTimer?.cancel();
    _controlsAutoHideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      _readerController.updateState((s) => s.copyWith(showControls: false));
      final immersive = ref.read(readerSettingsProvider).immersiveMode;
      if (immersive) {
        _applyImmersive(true);
      }
    });
  }

  void _showChapterToast(String chapterTitle) {
    final enabled = ref.read(readerSettingsProvider).chapterToastEnabled;
    if (!enabled || chapterTitle.trim().isEmpty) return;

    _toastHideTimer?.cancel();
    _readerController.updateState(
      (s) => s.copyWith(chapterToastText: chapterTitle, showChapterToast: true),
    );
    _toastHideTimer = Timer(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      _readerController.updateState((s) => s.copyWith(showChapterToast: false));
    });
  }

  int _lastScrollActivityMs = 0;

  void _markScrollActivity() {
    _pageController.markUserInteraction();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (!_scrollingNotifier.value) {
      _scrollingNotifier.value = true;
    }
    if (nowMs - _lastScrollActivityMs < 80) return;
    _lastScrollActivityMs = nowMs;
    _scrollIdleTimer?.cancel();
    _scrollIdleTimer = Timer(const Duration(milliseconds: 220), () {
      _scrollingNotifier.value = false;
    });
  }

  // ── Top Menu Actions (Share, Save to Gallery) ─────────────────────────────

  Future<File?> _resolveCurrentPageFile() async {
    final state = _readerController.state;
    final pages = state.chapterPages?.pages;
    if (pages == null || pages.isEmpty) return null;

    final idx = state.currentPageIndex.clamp(0, pages.length - 1);
    final url = ReaderImagePrefetcher.resolvePrimaryUrl(pages[idx]);
    if (url == null || url.isEmpty) return null;

    try {
      final info = await MangaCoverCacheManager.instance.getFileFromCache(url);
      if (info != null && info.file.existsSync()) return info.file;
      return await MangaCoverCacheManager.instance.getSingleFile(
        url,
        headers: ReaderImagePrefetcher.buildHeaders(
          url,
          source: widget.source,
          chapterReferer: state.chapterPages?.referer,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _shareCurrentPage() async {
    final file = await _resolveCurrentPageFile();
    if (!mounted) return;
    if (file == null) {
      _showSnack('Gambar halaman belum siap dibagikan.');
      return;
    }
    final state = _readerController.state;
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text:
              '${widget.mangaTitle} - ${state.currentChapter.title} (Hal. ${state.currentPageIndex + 1})',
        ),
      );
    } catch (e) {
      _showSnack('Gagal membagikan halaman: $e');
    }
  }

  Future<void> _saveCurrentPageToGallery() async {
    final file = await _resolveCurrentPageFile();
    if (!mounted) return;
    if (file == null) {
      _showSnack('Gambar halaman belum siap disimpan.');
      return;
    }
    final state = _readerController.state;
    final title =
        '${widget.mangaTitle}_${state.currentChapter.chapter}_p${state.currentPageIndex + 1}'
            .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

    final ok = await _invokeDevice<bool>('saveImageToGallery', {
      'filePath': file.path,
      'title': title,
    });
    if (!mounted) return;
    if (ok == true) {
      _showSnack('Halaman disimpan ke galeri.');
      return;
    }

    // Fallback copy to app documents directory if native gallery channel is unavailable
    try {
      final dir = await getApplicationDocumentsDirectory();
      final out = File('${dir.path}/$title.jpg');
      await file.copy(out.path);
      if (mounted) _showSnack('Disimpan ke ${out.path}');
    } catch (_) {
      if (mounted) _showSnack('Gagal menyimpan gambar ke galeri.');
    }
  }

  void _showSnack(String message) {
    _messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ── Sheets ────────────────────────────────────────────────────────────────

  void _openChapterListSheet() {
    _controlsAutoHideTimer?.cancel();
    final state = _readerController.state;
    ReaderChapterListSheet.show(
      context,
      chapters: state.chapters,
      currentChapter: state.currentChapter,
      onSelectChapter: (ch) => _switchToChapter(ch),
    ).whenComplete(() {
      if (mounted && _readerController.state.showControls) {
        _scheduleControlsAutoHide();
      }
    });
  }

  void _openSettingsSheet() {
    _controlsAutoHideTimer?.cancel();
    final state = _readerController.state;
    ReaderSettingsSheet.show(
      context,
      currentMode: state.readerMode,
      source: widget.source,
      activeCdn: state.activeCdn,
      activeShinigamiServer: state.activeShinigamiServer,
      onModeChanged: (newMode) async {
        if (newMode == state.readerMode) return;
        final targetIdx = state.currentPageIndex;
        final lastProg = state.scrollProgress;
        await _readerController.setReaderMode(newMode);
        if (!mounted) return;
        _pageController.preservePositionAcrossModeChange(
          nextMode: newMode,
          targetPageIndex: targetIdx,
          lastProgress: lastProg,
          totalPages: _readerController.state.totalPages,
          isMounted: () => mounted && !_isExiting,
        );
      },
      onImmersiveChanged: _applyImmersive,
      onKeepScreenOnChanged: _applyKeepScreenOn,
      onSoftkomikCdnChanged: (cdn) async {
        await _readerController.setSoftkomikCdn(cdn);
        if (mounted) _loadChapter(_readerController.state.currentChapter);
      },
      onShinigamiServerChanged: (srv) async {
        await _readerController.setShinigamiServer(srv);
        if (mounted) _loadChapter(_readerController.state.currentChapter);
      },
      onOpenTranslatorControl: () {
        if (!mounted) return;
        setState(() => _showTranslatorBar = true);
      },
    ).whenComplete(() {
      if (mounted && _readerController.state.showControls) {
        _scheduleControlsAutoHide();
      }
    });
  }

  double _computeOverallProgressRatio(
    ReaderState state, {
    double? scrollProgressOverride,
    int? pageIndexOverride,
  }) {
    final totalPages = state.totalPages;
    final pageIdx = pageIndexOverride ?? state.currentPageIndex;
    final scrollProg = scrollProgressOverride ?? state.scrollProgress;
    final chIdx = state.currentChapterIndex;
    final totalChapters = state.chapters.length;

    final overall = ReaderProgressHelper.computeMangaProgress(
      chapterIndex: chIdx,
      totalChapters: totalChapters,
      pageIndex: pageIdx,
      totalPages: totalPages,
      markAsCompleted: false,
      scrollProgress: state.readerMode.isWebtoon ? scrollProg : null,
    );
    if (overall != null) return overall;

    if (totalPages > 1) {
      return state.readerMode.isWebtoon && scrollProg > 0
          ? scrollProg.clamp(0.0, 1.0)
          : (pageIdx / (totalPages - 1)).clamp(0.0, 1.0);
    }
    return totalPages == 1 ? 1.0 : 0.0;
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = _readerController.state;
    final settings = ref.watch(readerSettingsProvider);

    final chIdx = state.currentChapterIndex;
    final chapterPos = chIdx >= 0 ? chIdx + 1 : 1;
    final totalChapters = state.chapters.length;
    final totalPages = state.totalPages;
    final currentPageDisplay =
        totalPages > 0 ? (state.currentPageIndex + 1).clamp(1, totalPages) : 0;

    final progressRatio = _computeOverallProgressRatio(state);
    if (_progressNotifier.value != progressRatio) {
      _progressNotifier.value = progressRatio;
    }

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_savedOnExit) {
          _savedOnExit = true;
          _commitProgressOnExit();
        }
      },
      child: ScaffoldMessenger(
        key: _messengerKey,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              // Main Reader Viewport
              _buildReaderBody(state, settings),

              // Minimalist HUD when controls are hidden
              if (!state.showControls && !state.isLoading && state.error == null)
                ReaderHud(
                  chapterPosition: chapterPos,
                  totalChapters: totalChapters,
                  currentPage: currentPageDisplay,
                  totalPages: totalPages,
                  progressListenable: _progressNotifier,
                  timeListenable: _timeNotifier,
                  batteryListenable: _batteryNotifier,
                ),

              // Chapter transition toast
              Positioned(
                bottom: MediaQuery.viewPaddingOf(context).bottom + 36,
                left: 0,
                right: 0,
                child: ReaderChapterToast(
                  text: state.chapterToastText,
                  visible: state.showChapterToast,
                ),
              ),

              // Translucent M3 Top Bar
              ReaderTopBar(
                visible: state.showControls,
                mangaTitle: widget.mangaTitle,
                chapterTitle: state.currentChapter.title,
                onBack: _exitReader,
                onOpenChapterList: _openChapterListSheet,
                onMenuSelected: (action) {
                  switch (action) {
                    case ReaderTopMenuAction.share:
                      _shareCurrentPage();
                    case ReaderTopMenuAction.saveToGallery:
                      _saveCurrentPageToGallery();
                  }
                },
              ),

              // Translucent M3 Expressive Bottom Bar
              ReaderBottomBar(
                visible: state.showControls,
                currentPageIndex: state.currentPageIndex,
                totalPages: totalPages,
                hasPreviousChapter: state.hasPreviousChapter,
                hasNextChapter: state.hasNextChapter,
                isRtl: state.readerMode.isRtl,
                onPreviousChapter: () => _goToPreviousChapter(startAtEnd: false),
                onNextChapter: _goToNextChapter,
                onOpenChapterList: _openChapterListSheet,
                onOpenSettings: _openSettingsSheet,
                onSliderDragStart: (_) => _controlsAutoHideTimer?.cancel(),
                onSliderChanged: (targetIdx) {
                  final approxProgress = state.totalPages > 1
                      ? (targetIdx / (state.totalPages - 1)).clamp(0.0, 1.0)
                      : 0.0;
                  _readerController.updateState(
                    (s) => s.copyWith(
                      currentPageIndex: targetIdx,
                      scrollProgress: approxProgress,
                    ),
                  );
                  if (state.readerMode.isWebtoon && targetIdx == 0) {
                    _pageController.moveToProgress(0.0, expectedPage: 0);
                  } else {
                    _pageController.moveToPage(targetIdx);
                  }
                },
                onSliderDragEnd: (targetIdx) {
                  final approxProgress = state.totalPages > 1
                      ? (targetIdx / (state.totalPages - 1)).clamp(0.0, 1.0)
                      : 0.0;
                  _readerController.updateState(
                    (s) => s.copyWith(
                      currentPageIndex: targetIdx,
                      scrollProgress: approxProgress,
                    ),
                  );
                  if (state.readerMode.isWebtoon && targetIdx == 0) {
                    _pageController.moveToProgress(0.0, expectedPage: 0);
                  } else {
                    _pageController.moveToPage(targetIdx);
                  }
                  _scheduleControlsAutoHide();
                  _saveCurrentProgress();
                },
              ),

              // Floating Translator Control Bar (draggable anywhere on screen)
              Builder(
                builder: (context) {
                  const barWidth = 188.0;
                  const barHeight = 48.0;
                  const edgePadding = 8.0;
                  final size = MediaQuery.sizeOf(context);
                  final viewPadding = MediaQuery.viewPaddingOf(context);
                  final minX = viewPadding.left + edgePadding;
                  final maxX = (size.width - viewPadding.right - barWidth - edgePadding)
                      .clamp(minX, double.infinity);
                  final minY = viewPadding.top + edgePadding;
                  final maxY = (size.height - viewPadding.bottom - barHeight - edgePadding)
                      .clamp(minY, double.infinity);
                  final defaultBottom = viewPadding.bottom +
                      (state.showControls ? 124.0 : 32.0);
                  final defaultOffset = Offset(
                    ((size.width - barWidth) / 2).clamp(minX, maxX),
                    (size.height - defaultBottom - barHeight).clamp(minY, maxY),
                  );
                  final rawOffset = _translatorBarOffset ?? defaultOffset;
                  final pos = Offset(
                    rawOffset.dx.clamp(minX, maxX),
                    rawOffset.dy.clamp(minY, maxY),
                  );
                  final isVisible = _showTranslatorBar &&
                      !state.isLoading &&
                      state.error == null;

                  return Positioned(
                    left: pos.dx,
                    top: pos.dy,
                    child: IgnorePointer(
                      ignoring: !isVisible,
                      child: GestureDetector(
                        onPanUpdate: (details) {
                          final current = _translatorBarOffset ?? pos;
                          setState(() {
                            _translatorBarOffset = Offset(
                              (current.dx + details.delta.dx).clamp(minX, maxX),
                              (current.dy + details.delta.dy).clamp(minY, maxY),
                            );
                          });
                        },
                        onPanEnd: (_) {
                          final offset = _translatorBarOffset;
                          if (offset != null) {
                            unawaited(_saveTranslatorBarOffset(offset));
                          }
                        },
                        child: TranslatorFloatingBar(
                          visible: isVisible,
                          onSelectPagesToTranslate: () {
                            final chapterPages = state.chapterPages;
                            if (chapterPages == null ||
                                chapterPages.pages.isEmpty) {
                              return;
                            }
                            TranslatePagePickerSheet.show(
                              context,
                              chapterSlug: state.currentChapter.slug,
                              source: widget.source,
                              chapterReferer: chapterPages.referer,
                              pages: chapterPages.pages,
                              currentPageIndex: state.currentPageIndex,
                            );
                          },
                          onClose: () =>
                              setState(() => _showTranslatorBar = false),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReaderBody(ReaderState state, ReaderSettingsState settings) {
    if (state.isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Colors.white),
            SizedBox(height: 14),
            Text(
              'Memuat halaman bab...',
              style: TextStyle(color: Colors.white70, fontSize: 13.5),
            ),
          ],
        ),
      );
    }

    if (state.error != null || state.chapterPages == null) {
      return ErrorView(
        message: state.error ?? 'Gagal memuat halaman bab',
        onRetry: () => _loadChapter(state.currentChapter),
        sourceName: widget.sourceName ?? widget.source,
      );
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerMove: (event) {
        if (event.localDelta.dy.abs() > 10.0 || event.localDelta.dx.abs() > 10.0) {
          _markScrollActivity();
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapUp: (details) {
          // Engine lama (manga_page_view) menangani double-tap & pinch zoom
          // secara internal, jadi single tap bisa langsung dieksekusi 0 ms.
          if (settings.useLegacyEngine) {
            ReaderGestureHandler.handleTap(
              details: details,
              screenWidth: MediaQuery.sizeOf(context).width,
              controlsVisible: state.showControls,
              tapNavigationEnabled: settings.tapNavigationEnabled,
              isRtl: state.readerMode.isRtl,
              onToggleControls: _toggleControls,
              onPrevious: _navigateBackward,
              onNext: _navigateForward,
            );
            return;
          }
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          final prevPos = _lastTapPosition;
          final isDoubleTap = prevPos != null &&
              (nowMs - _lastTapTimeMs) <= _doubleTapWindowMs &&
              (details.localPosition - prevPos).distance <= _doubleTapMaxDistance;
          if (isDoubleTap) {
            _singleTapTimer?.cancel();
            _singleTapTimer = null;
            _lastTapTimeMs = 0;
            _lastTapPosition = null;
            _pageController.toggleDoubleTapZoom(details.localPosition);
            return;
          }
          _lastTapTimeMs = nowMs;
          _lastTapPosition = details.localPosition;
          _singleTapTimer?.cancel();
          final screenWidth = MediaQuery.sizeOf(context).width;
          final controlsVisible = state.showControls;
          final tapNavEnabled = settings.tapNavigationEnabled;
          final isRtl = state.readerMode.isRtl;
          _singleTapTimer = Timer(
            const Duration(milliseconds: _doubleTapWindowMs),
            () {
              _singleTapTimer = null;
              if (!mounted || _isExiting) return;
              ReaderGestureHandler.handleTap(
                details: details,
                screenWidth: screenWidth,
                controlsVisible: controlsVisible,
                tapNavigationEnabled: tapNavEnabled,
                isRtl: isRtl,
                onToggleControls: _toggleControls,
                onPrevious: _navigateBackward,
                onNext: _navigateForward,
              );
            },
          );
        },
        onLongPress: _openSettingsSheet,
        child: _buildMemoizedReaderPageView(state, settings),
      ),
    );
  }

  Widget _buildMemoizedReaderPageView(
    ReaderState state,
    ReaderSettingsState settings,
  ) {
    final prevUseLegacy = _lastUseLegacyEngine;
    final nextUseLegacy = settings.useLegacyEngine;
    final engineChanged = prevUseLegacy != null && prevUseLegacy != nextUseLegacy;
    final chapterPages = state.chapterPages!;
    if (engineChanged && chapterPages.pages.isNotEmpty) {
      final targetIdx = state.currentPageIndex;
      final intraRatio = state.readerMode.isWebtoon
          ? _pageController.currentIntraPageRatio
          : 0.0;
      final totalPages = chapterPages.pages.length;
      final mode = state.readerMode;
      _pageController.useLegacyEngine = nextUseLegacy;
      _lastUseLegacyEngine = nextUseLegacy;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _isExiting) return;
        _pageController.applyResume(
          totalPages: totalPages,
          mode: mode,
          startAtEnd: false,
          initialPage: targetIdx + 1,
          initialPageOffsetRatio: mode.isWebtoon ? intraRatio : null,
          initialPageOffset: 0,
          initialScrollOffset: 0,
          onResumeApplied: () {},
          isMounted: () => mounted && !_isExiting,
        );
      });
    } else {
      _pageController.useLegacyEngine = nextUseLegacy;
      _lastUseLegacyEngine = nextUseLegacy;
    }
    final viewKey = (
      state.currentChapter.slug,
      chapterPages,
      state.readerMode,
      settings.useLegacyEngine,
      settings.pullGestureEnabled,
      state.hasPreviousChapter,
      state.hasNextChapter,
      _pageRetryVersion,
    );
    if (_cachedReaderPageView == null || _cachedReaderPageViewKey != viewKey) {
      _cachedReaderPageViewKey = viewKey;
      _cachedReaderPageView = RepaintBoundary(
        child: ReaderPageView(
          chapterSlug: state.currentChapter.slug,
          source: widget.source,
          chapterPages: chapterPages,
          readerMode: state.readerMode,
          controller: _pageController,
          useLegacyEngine: settings.useLegacyEngine,
          pullGestureEnabled: settings.pullGestureEnabled,
          hasPreviousChapter: state.hasPreviousChapter,
          hasNextChapter: state.hasNextChapter,
          pageRetryCounters: _pageRetryCounters,
          scrollingNotifier: _scrollingNotifier,
          onPageChanged: _onPageChanged,
          onProgressChanged: _onProgressChanged,
          onPreviousChapter: () => _goToPreviousChapter(startAtEnd: true),
          onNextChapter: _goToNextChapter,
          onRetryPage: _retrySinglePage,
          onPageLoaded: (idx) {
            _failedPageIndices.remove(idx);
            _pageController.notifyResumePageLoaded(
              idx,
              isMounted: () => mounted && !_isExiting,
            );
          },
          onPageFailed: (idx) => _failedPageIndices.add(idx),
        ),
      );
    }
    return _cachedReaderPageView!;
  }
}
