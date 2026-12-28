import 'package:flutter/services.dart';
import '../../shared/models/chapter_pages.dart';
import '../../shared/models/genre.dart';
import '../../shared/models/manga_details.dart';
import '../../shared/models/manga_item.dart';
import '../../shared/models/manga_source.dart';
import '../../shared/models/pagination.dart';
import 'api_client.dart';
import 'webview_verification_service.dart';
export 'api_client.dart';

/// Multi-channel manga client that routes requests to:
/// - The native Kotlin parser module (`:manga-parsers`) via [MethodChannel]
///   for sources registered in `ParserRegistry`.
/// - The REST API ([ApiClient]) for all other sources (and as fallback when
///   the native channel is unavailable).
class ParserChannel extends ApiClient {
  static const MethodChannel _channel = MethodChannel('org.dhiksn.yomika/manga');

  /// Cached set of lowercase source IDs available in the native parser module.
  static Set<String>? _parserSourceIds;
  static List<MangaSource>? _parserSourcesCache;
  static Future<Set<String>>? _loadingParserSources;

  List<MangaSource>? _mergedSourcesCache;

  ParserChannel({super.baseUrl, super.customDio});

  /// Returns whether [source] is provided by the native Kotlin parser module.
  static Future<bool> isParserSource(String source) async {
    final normalized = source.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    final ids = await _ensureParserSourceIds();
    return ids.contains(normalized);
  }

  /// Synchronously checks cached parser source IDs if already loaded.
  static bool isParserSourceCached(String source) {
    final ids = _parserSourceIds;
    if (ids == null) return false;
    return ids.contains(source.trim().toLowerCase());
  }

  static Future<Set<String>> _ensureParserSourceIds({bool forceRefresh = false}) async {
    if (!forceRefresh && _parserSourceIds != null) {
      return _parserSourceIds!;
    }
    if (!forceRefresh && _loadingParserSources != null) {
      return _loadingParserSources!;
    }

    final future = _loadParserSources();
    _loadingParserSources = future;
    try {
      return await future;
    } finally {
      _loadingParserSources = null;
    }
  }

  static Future<Set<String>> _loadParserSources() async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('getSources');
      if (raw == null) {
        _parserSourceIds = const {};
        _parserSourcesCache = const [];
        return _parserSourceIds!;
      }
      final list = raw
          .whereType<Map>()
          .map((item) => MangaSource.fromJson(Map<String, dynamic>.from(item)))
          .where((s) => s.id.trim().isNotEmpty)
          .toList();
      _parserSourcesCache = list;
      _parserSourceIds = list.map((s) => s.id.trim().toLowerCase()).toSet();
      return _parserSourceIds!;
    } on MissingPluginException {
      _parserSourceIds = const {};
      _parserSourcesCache = const [];
      return _parserSourceIds!;
    } catch (_) {
      return _parserSourceIds ?? const {};
    }
  }

  @override
  void updateBaseUrl(String newUrl) {
    super.updateBaseUrl(newUrl);
    _mergedSourcesCache = null;
  }

  // ── Sources ───────────────────────────────────────────────────────────────

  @override
  Future<List<MangaSource>> getSources({bool forceRefresh = false}) async {
    if (!forceRefresh && _mergedSourcesCache != null && _mergedSourcesCache!.isNotEmpty) {
      return _mergedSourcesCache!;
    }

    final results = await Future.wait<Object?>([
      _ensureParserSourceIds(forceRefresh: forceRefresh),
      super.getSources(forceRefresh: forceRefresh).catchError((_) => <MangaSource>[]),
    ]);

    final parserSources = _parserSourcesCache ?? const <MangaSource>[];
    final restSources = results[1] as List<MangaSource>;

    final merged = <String, MangaSource>{};
    // REST API sources first, then parser sources override matching IDs so
    // native parser metadata/sorts take priority for parser-backed sources.
    for (final s in restSources) {
      final key = s.id.trim().toLowerCase();
      if (key.isNotEmpty) merged[key] = s;
    }
    for (final s in parserSources) {
      final key = s.id.trim().toLowerCase();
      if (key.isNotEmpty) merged[key] = s;
    }

    final list = merged.values.toList();
    if (list.isNotEmpty) {
      _mergedSourcesCache = list;
    }
    return list;
  }

  // ── List pages ────────────────────────────────────────────────────────────

  @override
  Future<({List<MangaItem> data, Pagination? pagination})> getPopular(
    String source, {
    int page = 1,
    String? status,
  }) async {
    if (await isParserSource(source)) {
      return _invokePagedList(
        'getList',
        source,
        {
          'source': source,
          'page': page,
          'sort': 'popular',
          if (status != null && status.isNotEmpty) 'status': status,
        },
      );
    }
    return super.getPopular(source, page: page, status: status);
  }

  @override
  Future<({List<MangaItem> data, Pagination? pagination})> getLatest(
    String source, {
    int page = 1,
    String? category,
    String? status,
  }) async {
    if (await isParserSource(source)) {
      return _invokePagedList(
        'getList',
        source,
        {
          'source': source,
          'page': page,
          'sort': 'latest',
          'category': category ?? 'all',
          if (status != null && status.isNotEmpty) 'status': status,
        },
      );
    }
    return super.getLatest(source, page: page, category: category, status: status);
  }

  @override
  Future<({List<MangaItem> data, Pagination? pagination})> search(
    String source,
    String query, {
    int page = 1,
  }) async {
    if (await isParserSource(source)) {
      return _invokePagedList(
        'search',
        source,
        {
          'source': source,
          'query': query,
          'page': page,
        },
      );
    }
    return super.search(source, query, page: page);
  }

  @override
  Future<({List<MangaItem> data, Pagination? pagination})> getList(
    String source, {
    int page = 1,
    String? sort,
    String? status,
    String? genre,
    String? type,
    String? category,
    String? tema,
    String? demografis,
  }) async {
    final hasRestOnlyFilter = (tema != null && tema.isNotEmpty) ||
        (demografis != null && demografis.isNotEmpty);

    if (!hasRestOnlyFilter && await isParserSource(source)) {
      return _invokePagedList(
        'getList',
        source,
        {
          'source': source,
          'page': page,
          if (sort != null && sort.isNotEmpty) 'sort': sort,
          if (status != null && status.isNotEmpty) 'status': status,
          if (genre != null && genre.isNotEmpty) 'genre': genre,
          if (type != null && type.isNotEmpty) 'type': type,
          if (category != null && category.isNotEmpty) 'category': category,
        },
      );
    }

    return super.getList(
      source,
      page: page,
      sort: sort,
      status: status,
      genre: genre,
      type: type,
      category: category,
      tema: tema,
      demografis: demografis,
    );
  }

  @override
  Future<({List<MangaItem> data, Pagination? pagination})> getBySort(
    String source,
    String sortId, {
    int page = 1,
    String? category,
    String? status,
    String? genre,
    String? type,
    String? tema,
    String? demografis,
  }) async {
    return getList(
      source,
      page: page,
      sort: sortId,
      status: status,
      genre: genre,
      type: type,
      category: category,
      tema: tema,
      demografis: demografis,
    );
  }

  // ── Filters ───────────────────────────────────────────────────────────────

  final Map<String, List<Genre>> _parserGenresCache = {};

  @override
  Future<List<Genre>> getGenres(String source) async {
    if (await isParserSource(source)) {
      final key = source.trim().toLowerCase();
      if (_parserGenresCache.containsKey(key)) {
        return _parserGenresCache[key]!;
      }
      try {
        final raw = await _invokeWithVerification<List<dynamic>>(
          'getGenres',
          {'source': source},
        );
        final list = (raw ?? const [])
            .map((item) => Genre.fromJson(item))
            .where((g) => g.name.isNotEmpty)
            .toList();
        if (list.isNotEmpty) {
          _parserGenresCache[key] = list;
        }
        return list;
      } catch (_) {
        return [];
      }
    }
    return super.getGenres(source);
  }

  @override
  Future<({List<MangaItem> data, Pagination? pagination})> getByGenre(
    String source,
    String genre, {
    int page = 1,
    String? status,
  }) async {
    return getList(source, page: page, genre: genre, status: status);
  }

  @override
  Future<List<String>> getTypes(String source) async {
    if (await isParserSource(source)) {
      try {
        final raw = await _invokeWithVerification<List<dynamic>>(
          'getTypes',
          {'source': source},
        );
        final list = (raw ?? const [])
            .map((t) => t.toString())
            .where((t) => t.isNotEmpty)
            .toList();
        if (list.isNotEmpty) return list;
      } catch (_) {}
      return ['manga', 'manhwa', 'manhua'];
    }
    return super.getTypes(source);
  }

  @override
  Future<({List<MangaItem> data, Pagination? pagination})> getByType(
    String source,
    String type, {
    int page = 1,
    String? status,
  }) async {
    return getList(source, page: page, type: type, status: status);
  }

  // ── Details & pages ───────────────────────────────────────────────────────

  @override
  Future<MangaDetails> getDetails(String source, String slug) async {
    if (await isParserSource(source)) {
      final raw = await _invokeWithVerification<Map<dynamic, dynamic>>(
        'getDetails',
        {'source': source, 'slug': slug},
      );
      if (raw != null) {
        return MangaDetails.fromJson(
          _deepConvertMap(raw),
          defaultSource: source,
        );
      }
      throw Exception('Gagal memuat detail komik dari parser $source');
    }
    return super.getDetails(source, slug);
  }

  @override
  Future<ChapterPages> getPages(
    String source,
    String slug,
    String chapter, {
    String? cdn,
    Object? server,
  }) async {
    if (await isParserSource(source)) {
      final int? serverNum = switch (server) {
        int n => n,
        num n => n.toInt(),
        String s => int.tryParse(s),
        _ => null,
      };
      final raw = await _invokeWithVerification<Map<dynamic, dynamic>>(
        'getPages',
        {
          'source': source,
          'slug': slug,
          'chapter': chapter,
          'server': ?serverNum,
        },
      );
      if (raw != null) {
        return ChapterPages.fromJson(_deepConvertMap(raw));
      }
      throw Exception('Gagal memuat halaman chapter $chapter dari parser $source');
    }
    return super.getPages(source, slug, chapter, cdn: cdn, server: server);
  }

  // ── Network Helpers ───────────────────────────────────────────────────────

  static final RegExp _scrambleParamRegex = RegExp(r'[?&]sc=');
  static const int _maxDescrambledCacheEntries = 150;
  static final Map<String, String> _descrambledPathCache = {};
  static final Map<String, Future<String?>> _descrambledInFlight = {};

  /// Returns `true` when [url] contains a scramble parameter (e.g. Luvyaa `?sc=v2_...`).
  static bool hasScrambleParam(String url) => _scrambleParamRegex.hasMatch(url);

  /// Synchronously returns the cached local file path for a descrambled image,
  /// avoiding placeholder flashes and MethodChannel round-trips while scrolling.
  static String? getCachedDescrambledPath(String url) =>
      _descrambledPathCache[url];

  /// Clears a cached descrambled image path (e.g. when retrying after a failure).
  static void invalidateDescrambledPath(String url) {
    _descrambledPathCache.remove(url);
  }

  /// Downloads and descrambles a scrambled chapter image natively (via `LuvyaaDescramble`),
  /// caching the result on disk and in memory, and deduplicating concurrent requests.
  static Future<String?> fetchDescrambledImage(
    String url, {
    String? referer,
  }) {
    final cached = _descrambledPathCache[url];
    if (cached != null && cached.isNotEmpty) {
      return Future<String?>.value(cached);
    }
    final existing = _descrambledInFlight[url];
    if (existing != null) return existing;

    final future = () async {
      try {
        final path = await _channel.invokeMethod<String>(
          'getDescrambledImage',
          {
            'url': url,
            if (referer != null && referer.isNotEmpty) 'referer': referer,
          },
        );
        if (path != null && path.isNotEmpty) {
          if (_descrambledPathCache.length >= _maxDescrambledCacheEntries) {
            _descrambledPathCache.remove(_descrambledPathCache.keys.first);
          }
          _descrambledPathCache[url] = path;
        }
        return path;
      } catch (_) {
        return null;
      } finally {
        _descrambledInFlight.remove(url);
      }
    }();

    _descrambledInFlight[url] = future;
    return future;
  }

  static Future<void> setDohConfig(String provider, {String? customUrl}) async {
    await ApiClient.setDohConfig(provider, customUrl: customUrl);
    try {
      await _channel.invokeMethod<bool>('setDohConfig', {
        'provider': provider,
        'customUrl': ?customUrl,
      });
    } catch (_) {}
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  static const int _maxVerificationRetries = 2;

  /// Invokes a native parser method and transparently handles HTTP 403/503
  /// verification: show the automatic WebView page, wait for it to pass, then
  /// retry the same parser call with the shared CookieManager + verified UA.
  Future<T?> _invokeWithVerification<T>(
    String method,
    Map<String, dynamic>? args,
  ) async {
    var retries = 0;
    var didVerify = false;
    while (true) {
      try {
        return await _channel.invokeMethod<T>(method, args);
      } on PlatformException catch (error) {
        if (error.code != 'HTTP_VERIFICATION_REQUIRED') rethrow;
        final request = WebViewVerificationRequest.tryParse(error);
        if (request == null) rethrow;

        if (didVerify) {
          // Verification reported success but the parser is still blocked.
          // Another identical WebView session cannot fix a fingerprint/cookie
          // mismatch, so mirror Kotatsu's ineffective-verification cooldown.
          await WebViewVerificationService.notifyVerificationIneffective(
            request.url,
          );
          rethrow;
        }
        if (retries >= _maxVerificationRetries) rethrow;

        final verified = await WebViewVerificationService.verify(request);
        if (!verified) rethrow;

        didVerify = true;
        retries++;
      }
    }
  }

  Future<({List<MangaItem> data, Pagination? pagination})> _invokePagedList(
    String method,
    String source,
    Map<String, dynamic> args,
  ) async {
    try {
      final raw = await _invokeWithVerification<Map<dynamic, dynamic>>(
        method,
        args,
      );
      if (raw == null) {
        return (data: <MangaItem>[], pagination: null);
      }
      final map = _deepConvertMap(raw);
      final rawList = map['data'] as List? ?? const [];
      final data = rawList
          .whereType<Map>()
          .map((i) => MangaItem.fromJson(
                Map<String, dynamic>.from(i),
                defaultSource: source,
              ))
          .toList();
      final page = (map['page'] as num?)?.toInt() ?? (args['page'] as num?)?.toInt() ?? 1;
      final hasNext = map['hasNextPage'] as bool? ?? false;
      final pagination = Pagination(
        page: page,
        hasNextPage: hasNext,
        nextPage: hasNext ? page + 1 : null,
        prevPage: page > 1 ? page - 1 : null,
      );
      return (data: data, pagination: pagination);
    } on PlatformException {
      rethrow;
    } catch (_) {
      return (data: <MangaItem>[], pagination: null);
    }
  }

  static Map<String, dynamic> _deepConvertMap(Map<dynamic, dynamic> input) {
    final out = <String, dynamic>{};
    input.forEach((key, value) {
      out[key.toString()] = _deepConvertValue(value);
    });
    return out;
  }

  static dynamic _deepConvertValue(dynamic value) {
    if (value is Map) {
      return _deepConvertMap(value);
    }
    if (value is List) {
      return value.map(_deepConvertValue).toList();
    }
    return value;
  }
}
