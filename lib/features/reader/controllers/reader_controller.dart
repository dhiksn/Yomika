import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/services/network_service.dart';
import '../../../core/storage/local_storage.dart';
import '../../../shared/models/chapter.dart';
import '../../../shared/models/chapter_pages.dart';
import '../models/reader_mode.dart';
import '../models/reader_state.dart';
import '../utils/reader_progress_helper.dart';

/// Coordinates chapter list fetching, page fetching, CDN/server selection,
/// and chapter transitions without coupling directly to UI widgets.
class ReaderController extends ChangeNotifier {
  final WidgetRef ref;
  final String mangaSlug;
  final String source;

  ReaderState _state;
  ReaderState get state => _state;

  int _fetchEpoch = 0;
  bool _disposed = false;

  ReaderController({
    required this.ref,
    required this.mangaSlug,
    required this.source,
    required List<Chapter> initialChapters,
    required Chapter initialChapter,
    required ReaderMode initialMode,
  }) : _state = ReaderState(
          currentChapter: initialChapter,
          chapters: Chapter.sortChronological(initialChapters),
          readerMode: initialMode,
          activeCdn: _safeRead(() => LocalStorage.getReaderCdn(), 'cdn1'),
          activeShinigamiServer:
              _safeRead(() => LocalStorage.getShinigamiServer(), 1),
          activeKomikuServer:
              _safeRead(() => LocalStorage.getKomikuServer(), 'origin'),
        );

  static T _safeRead<T>(T Function() fn, T fallback) {
    try {
      return fn();
    } catch (_) {
      return fallback;
    }
  }

  void updateState(ReaderState Function(ReaderState s) updater) {
    if (_disposed) return;
    _state = updater(_state);
    notifyListeners();
  }

  /// Updates [scrollProgress] on the state snapshot without triggering a
  /// full widget tree rebuild on every scroll frame.
  void updateScrollProgressSilently(double progress) {
    if (_disposed) return;
    _state = _state.copyWith(scrollProgress: progress);
  }

  Future<({
    ChapterPages? pages,
    int resolvedInitPage,
    double? resolvedRatio,
    bool resolvedStartAtEnd,
  })> loadChapter({
    required Chapter chapter,
    required bool isInitial,
    required int widgetInitialPage,
    required double? widgetInitialRatio,
    required bool widgetStartAtEnd,
  }) async {
    final epoch = ++_fetchEpoch;
    updateState(
      (s) => s.copyWith(
        currentChapter: chapter,
        isLoading: true,
        clearError: true,
        currentPageIndex: 0,
        scrollProgress: 0.0,
      ),
    );

    try {
      final cleanSlug = ReaderProgressHelper.cleanSlug(mangaSlug);
      final effectiveSlug = cleanSlug.isNotEmpty ? cleanSlug : mangaSlug;

      if (_state.chapters.length <= 1 ||
          ReaderProgressHelper.isChapterHashOrInvalid(chapter)) {
        await _fetchFullChapterList(effectiveSlug, epoch);
        if (_disposed || epoch != _fetchEpoch) {
          return (
            pages: null,
            resolvedInitPage: 0,
            resolvedRatio: null,
            resolvedStartAtEnd: false,
          );
        }
      }

      final srcLower = source.trim().toLowerCase();
      final isSoftkomik = srcLower == 'softkomik';
      final isShinigami = srcLower == 'shinigami';
      final isKomiku = srcLower == 'komiku';

      final api = ref.read(parserChannelProvider);
      final pages = await api.getPages(
        source,
        effectiveSlug,
        _state.currentChapter.chapter,
        cdn: isSoftkomik ? _state.activeCdn : null,
        server: isShinigami
            ? _state.activeShinigamiServer
            : (isKomiku ? _state.activeKomikuServer : null),
      );

      if (_disposed || epoch != _fetchEpoch) {
        return (
          pages: null,
          resolvedInitPage: 0,
          resolvedRatio: null,
          resolvedStartAtEnd: false,
        );
      }

      int initPage = widgetInitialPage;
      double? initRatio = widgetInitialRatio;
      bool startAtEnd = widgetStartAtEnd;

      // Fallback history match when opened without explicit initialPage
      if (!startAtEnd && isInitial && initPage <= 0 && (initRatio == null || initRatio <= 0)) {
        final hist = _safeRead(
          () =>
              LocalStorage.getHistoryItem(effectiveSlug, source: source) ??
              LocalStorage.getHistoryItem(mangaSlug, source: source),
          null,
        );
        if (hist != null &&
            ReaderProgressHelper.doesHistoryMatchChapter(_state.currentChapter, hist)) {
          final histPage = (hist['page'] as num?)?.toInt() ?? 1;
          final histTotal = (hist['totalPages'] as num?)?.toInt() ?? 1;
          final chDone = histTotal > 1 && histPage >= histTotal;
          final chIdx = _state.currentChapterIndex;
          final isLastCh =
              _state.chapters.length > 1 && chIdx == _state.chapters.length - 1;
          if (chDone && isLastCh) {
            startAtEnd = true;
          } else {
            initPage = histPage;
            initRatio = (hist['pageOffsetRatio'] as num?)?.toDouble();
          }
        }
      }

      final totalPages = pages.pages.length;
      int initialIndex = 0;
      if (startAtEnd && totalPages > 0) {
        initialIndex = totalPages - 1;
      } else if (initPage > 0 && totalPages > 0) {
        initialIndex = (initPage - 1).clamp(0, totalPages - 1);
      }

      updateState(
        (s) => s.copyWith(
          chapterPages: pages,
          isLoading: false,
          clearError: true,
          currentPageIndex: initialIndex,
          scrollProgress: startAtEnd ? 1.0 : (initRatio ?? 0.0),
        ),
      );

      return (
        pages: pages,
        resolvedInitPage: initPage,
        resolvedRatio: initRatio,
        resolvedStartAtEnd: startAtEnd,
      );
    } catch (e) {
      if (_disposed || epoch != _fetchEpoch) {
        return (
          pages: null,
          resolvedInitPage: 0,
          resolvedRatio: null,
          resolvedStartAtEnd: false,
        );
      }
      final msg = NetworkService.isNetworkError(e) && !NetworkService.isConnected
          ? 'Tidak ada koneksi internet.\nPeriksa sambungan Wi-Fi atau data seluler Anda.'
          : e.toString();
      updateState((s) => s.copyWith(isLoading: false, error: msg));
      return (
        pages: null,
        resolvedInitPage: 0,
        resolvedRatio: null,
        resolvedStartAtEnd: false,
      );
    }
  }

  Future<void> _fetchFullChapterList(String cleanSlug, int epoch) async {
    try {
      final api = ref.read(parserChannelProvider);
      final details = await api.getDetails(source, cleanSlug);
      if (_disposed || epoch != _fetchEpoch || details.chapters.isEmpty) return;

      final sorted = Chapter.sortChronological(details.chapters);
      int matchedIdx =
          ReaderProgressHelper.findChapterIndex(sorted, _state.currentChapter);

      if (matchedIdx < 0) {
        final hist = _safeRead(
          () =>
              LocalStorage.getHistoryItem(cleanSlug, source: source) ??
              LocalStorage.getHistoryItem(mangaSlug, source: source),
          null,
        );
        if (hist != null) {
          for (int i = 0; i < sorted.length; i++) {
            if (ReaderProgressHelper.doesHistoryMatchChapter(sorted[i], hist)) {
              matchedIdx = i;
              break;
            }
          }
          if (matchedIdx < 0 &&
              ReaderProgressHelper.isChapterHashOrInvalid(
                _state.currentChapter,
              )) {
            final pct = (hist['percent'] as num?)?.toDouble();
            if (pct != null && pct > 0) {
              matchedIdx = (pct * sorted.length)
                  .floor()
                  .clamp(0, sorted.length - 1);
            }
          }
        }
      }

      updateState(
        (s) => s.copyWith(
          chapters: sorted,
          currentChapter: matchedIdx >= 0 ? sorted[matchedIdx] : s.currentChapter,
        ),
      );
    } catch (_) {
      // Keep existing chapter list if details fetch fails
    }
  }

  Future<void> setReaderMode(ReaderMode mode) async {
    updateState((s) => s.copyWith(readerMode: mode));
    try {
      await LocalStorage.setReaderMode(mode.storageValue, source: source);
    } catch (_) {}
  }

  Future<void> setSoftkomikCdn(String cdn) async {
    updateState((s) => s.copyWith(activeCdn: cdn));
    try {
      await LocalStorage.setReaderCdn(cdn);
    } catch (_) {}
  }

  Future<void> setShinigamiServer(int server) async {
    updateState((s) => s.copyWith(activeShinigamiServer: server));
    try {
      await LocalStorage.setShinigamiServer(server);
    } catch (_) {}
  }

  Future<void> setKomikuServer(String server) async {
    updateState((s) => s.copyWith(activeKomikuServer: server));
    try {
      await LocalStorage.setKomikuServer(server);
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _fetchEpoch++;
    super.dispose();
  }
}
