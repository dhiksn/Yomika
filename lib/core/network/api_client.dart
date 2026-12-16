import 'package:dio/dio.dart';
import '../../shared/models/manga_source.dart';
import '../../shared/models/manga_item.dart';
import '../../shared/models/manga_details.dart';
import '../../shared/models/chapter_pages.dart';
import '../../shared/models/genre.dart';
import '../../shared/models/page_slices.dart';
import '../../shared/models/pagination.dart';
import '../storage/local_storage.dart';
import 'doh_resolver.dart';

/// REST API client for manga reader consuming https://manga.dhiksn.my.id/api
class ApiClient {
  static const String defaultBaseUrl = 'https://manga.dhiksn.my.id/api';

  late final Dio _dio;

  ApiClient({String? baseUrl, Dio? customDio}) {
    if (customDio != null) {
      _dio = customDio;
    } else {
      final effectiveBase = _resolveBaseUrl(baseUrl);
      _dio = Dio(
        BaseOptions(
          baseUrl: effectiveBase,
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 20),
          headers: const {
            'Accept': 'application/json',
            'User-Agent': 'MangaReader/1.3.5',
          },
        ),
      );
    }
  }

  static String _resolveBaseUrl(String? customUrl) {
    if (customUrl != null && customUrl.trim().isNotEmpty) {
      return _normalizeUrl(customUrl.trim());
    }
    try {
      final stored = LocalStorage.getBaseUrl().trim();
      if (stored.isNotEmpty) {
        return _normalizeUrl(stored);
      }
    } catch (_) {}
    return defaultBaseUrl;
  }

  static String _normalizeUrl(String url) {
    var clean = url.replaceAll(RegExp(r'/+$'), '');
    if (!clean.endsWith('/api')) {
      clean = '$clean/api';
    }
    return clean;
  }

  String get currentBaseUrl => _dio.options.baseUrl;

  void updateBaseUrl(String newUrl) {
    _dio.options.baseUrl = _normalizeUrl(newUrl);
    _sourcesCache = null;
    _genresCache.clear();
    _temaCache.clear();
    _demografisCache.clear();
  }

  // ── Sources ───────────────────────────────────────────────────────────────

  List<MangaSource>? _sourcesCache;

  Future<List<MangaSource>> getSources({bool forceRefresh = false}) async {
    if (!forceRefresh && _sourcesCache != null && _sourcesCache!.isNotEmpty) {
      return _sourcesCache!;
    }
    try {
      final response = await _dio.get('/sources');
      final body = response.data;
      if (body is Map && body['data'] is List) {
        final list = (body['data'] as List)
            .map((item) => MangaSource.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
        _sourcesCache = list;
        return list;
      }
      return [];
    } catch (_) {
      return _sourcesCache ?? [];
    }
  }

  // ── List pages ────────────────────────────────────────────────────────────

  Future<({List<MangaItem> data, Pagination? pagination})> getPopular(
    String source, {
    int page = 1,
    String? status,
  }) async {
    final queryParams = <String, dynamic>{
      'page': page,
      if (status != null && status.isNotEmpty) 'status': status,
    };
    try {
      final response = await _dio.get(
        '/sources/$source/popular',
        queryParameters: queryParams,
      );
      return _parseListResult(response.data, source);
    } catch (e) {
      return (data: <MangaItem>[], pagination: null);
    }
  }

  Future<({List<MangaItem> data, Pagination? pagination})> getLatest(
    String source, {
    int page = 1,
    String? category,
    String? status,
  }) async {
    final queryParams = <String, dynamic>{
      'page': page,
      'category': category ?? 'all',
      if (status != null && status.isNotEmpty) 'status': status,
    };
    try {
      final response = await _dio.get(
        '/sources/$source/latest',
        queryParameters: queryParams,
      );
      return _parseListResult(response.data, source);
    } catch (e) {
      return (data: <MangaItem>[], pagination: null);
    }
  }

  Future<({List<MangaItem> data, Pagination? pagination})> search(
    String source,
    String query, {
    int page = 1,
  }) async {
    try {
      final response = await _dio.get(
        '/sources/$source/search',
        queryParameters: {
          'q': query,
          'page': page,
        },
      );
      return _parseListResult(response.data, source);
    } catch (e) {
      return (data: <MangaItem>[], pagination: null);
    }
  }

  // ── Unified list query & sort dispatch ───────────────────────────────────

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
    String endpoint;
    final queryParams = <String, dynamic>{
      'page': page,
      if (status != null && status.isNotEmpty) 'status': status,
      if (category != null && category.isNotEmpty) 'category': category,
      if (tema != null && tema.isNotEmpty) 'tema': tema,
      if (demografis != null && demografis.isNotEmpty) 'demografis': demografis,
    };

    if (genre != null && genre.isNotEmpty) {
      endpoint = '/sources/$source/genres/${Uri.encodeComponent(genre)}';
    } else if (type != null && type.isNotEmpty) {
      endpoint = '/sources/$source/types/${Uri.encodeComponent(type)}';
    } else if (sort != null && sort.isNotEmpty) {
      final s = sort.toLowerCase().trim();
      switch (s) {
        case 'popular':
        case 'populer':
          endpoint = '/sources/$source/popular';
          break;
        case 'latest':
        case 'terbaru':
        case 'update':
          endpoint = '/sources/$source/latest';
          break;
        case 'rating':
          endpoint = '/sources/$source/rating';
          break;
        case 'az':
        case 'alphabetical':
          endpoint = '/sources/$source/az';
          break;
        case 'za':
          endpoint = '/sources/$source/za';
          break;
        case 'popular18':
          endpoint = '/sources/$source/popular18';
          break;
        case 'oldest':
        case 'terlama':
          endpoint = '/sources/$source/oldest';
          break;
        case 'newest':
        case 'diperbarui':
          endpoint = '/sources/$source/newest';
          break;
        case 'trending':
          endpoint = '/sources/$source/trending';
          break;
        case 'bookmark':
        case 'favorites':
          endpoint = '/sources/$source/bookmark';
          break;
        case 'list':
          endpoint = '/sources/$source/list';
          break;
        default:
          endpoint = '/sources/$source/$s';
          break;
      }
    } else {
      endpoint = '/sources/$source/latest';
    }

    try {
      final response = await _dio.get(
        endpoint,
        queryParameters: queryParams,
      );
      return _parseListResult(response.data, source);
    } on DioException catch (dioErr) {
      // If specific sort endpoint 404s, try fallback to /latest if different
      if (dioErr.response?.statusCode == 404 && endpoint != '/sources/$source/latest') {
        try {
          final fallbackRes = await _dio.get(
            '/sources/$source/latest',
            queryParameters: queryParams,
          );
          return _parseListResult(fallbackRes.data, source);
        } catch (_) {}
      }
      return (data: <MangaItem>[], pagination: null);
    } catch (_) {
      return (data: <MangaItem>[], pagination: null);
    }
  }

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

  final Map<String, List<Genre>> _genresCache = {};
  final Map<String, List<Genre>> _temaCache = {};
  final Map<String, List<Genre>> _demografisCache = {};

  Future<List<Genre>> getGenres(String source) async {
    if (_genresCache.containsKey(source)) return _genresCache[source]!;
    try {
      final response = await _dio.get('/sources/$source/genres');
      final body = response.data;
      if (body is Map && body['data'] is List) {
        final list = (body['data'] as List)
            .map((item) => Genre.fromJson(item))
            .where((g) => g.name.isNotEmpty)
            .toList();
        if (list.isNotEmpty) _genresCache[source] = list;
        return list;
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  Future<List<Genre>> getTema(String source) async {
    if (_temaCache.containsKey(source)) return _temaCache[source]!;
    try {
      final response = await _dio.get('/sources/$source/tema');
      final body = response.data;
      if (body is Map && body['data'] is List) {
        final list = (body['data'] as List)
            .map((item) => Genre.fromJson(item))
            .where((g) => g.name.isNotEmpty)
            .toList();
        if (list.isNotEmpty) _temaCache[source] = list;
        return list;
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  Future<List<Genre>> getDemografis(String source) async {
    if (_demografisCache.containsKey(source)) return _demografisCache[source]!;
    try {
      final response = await _dio.get('/sources/$source/demografis');
      final body = response.data;
      if (body is Map && body['data'] is List) {
        final list = (body['data'] as List)
            .map((item) => Genre.fromJson(item))
            .where((g) => g.name.isNotEmpty)
            .toList();
        if (list.isNotEmpty) _demografisCache[source] = list;
        return list;
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  Future<({List<MangaItem> data, Pagination? pagination})> getByGenre(
    String source,
    String genre, {
    int page = 1,
    String? status,
  }) async {
    return getList(
      source,
      page: page,
      genre: genre,
      status: status,
    );
  }

  Future<List<String>> getTypes(String source) async {
    try {
      final response = await _dio.get('/sources/$source/types');
      final body = response.data;
      if (body is Map && body['data'] is List) {
        final list = (body['data'] as List)
            .map((t) => t.toString())
            .where((t) => t.isNotEmpty)
            .toList();
        if (list.isNotEmpty) return list;
      }
      return ['manga', 'manhwa', 'manhua'];
    } catch (_) {
      return ['manga', 'manhwa', 'manhua'];
    }
  }

  Future<({List<MangaItem> data, Pagination? pagination})> getByType(
    String source,
    String type, {
    int page = 1,
    String? status,
  }) async {
    return getList(
      source,
      page: page,
      type: type,
      status: status,
    );
  }

  // ── Details & pages ───────────────────────────────────────────────────────

  Future<MangaDetails> getDetails(String source, String slug) async {
    final cleanSlug = _cleanSlug(slug);
    final response = await _dio.get('/sources/$source/manga/${Uri.encodeComponent(cleanSlug)}');
    final body = response.data;
    if (body is Map && body['data'] is Map) {
      final data = Map<String, dynamic>.from(body['data'] as Map);
      if (data['id'] == null && data['slug'] == null) {
        data['id'] = cleanSlug;
      }
      return MangaDetails.fromJson(data, defaultSource: source);
    }
    throw Exception('Gagal memuat detail komik dari sumber $source');
  }

  Future<ChapterPages> getPages(
    String source,
    String slug,
    String chapter, {
    String? cdn,
    Object? server,
  }) async {
    final cleanSlug = _cleanSlug(slug);
    final cleanChapter = _cleanChapter(chapter, cleanSlug);

    final queryParams = <String, dynamic>{};
    if (cdn != null && cdn.isNotEmpty) {
      queryParams['cdn'] = cdn;
    }
    if (server != null) {
      queryParams['server'] = server;
    }

    try {
      final response = await _dio.get(
        '/sources/$source/chapter/${Uri.encodeComponent(cleanSlug)}/${Uri.encodeComponent(cleanChapter)}',
        queryParameters: queryParams.isNotEmpty ? queryParams : null,
      );
      final body = response.data;
      if (body is Map && body['data'] is Map) {
        final data = Map<String, dynamic>.from(body['data'] as Map);
        return ChapterPages.fromJson(data);
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        // Fallback: coba segmen chapter mentah jika berbeda dari cleanChapter
        final rawSeg = _cleanRawSegment(chapter);
        if (rawSeg.isNotEmpty && rawSeg != cleanChapter) {
          try {
            final fallbackRes = await _dio.get(
              '/sources/$source/chapter/${Uri.encodeComponent(cleanSlug)}/${Uri.encodeComponent(rawSeg)}',
              queryParameters: queryParams.isNotEmpty ? queryParams : null,
            );
            final body = fallbackRes.data;
            if (body is Map && body['data'] is Map) {
              final data = Map<String, dynamic>.from(body['data'] as Map);
              return ChapterPages.fromJson(data);
            }
          } catch (_) {}
        }
      }
      rethrow;
    }
    throw Exception('Gagal memuat halaman chapter $chapter dari sumber $source');
  }

  // ── Images & Cache Helpers (drop-in compatibility) ──────────────────────

  Future<PageSlices?> getPageSlices(
    String url, {
    String? referer,
    int? sliceHeight,
  }) async {
    // REST API serves standard webtoon images; slicing fallback to Flutter rendering
    return null;
  }

  Future<void> clearPageSliceCache() async {}

  static Future<void> setDohConfig(String provider, {String? customUrl}) async {
    DohResolver.configure(provider, customUrl: customUrl);
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  static String _cleanSlug(String s) {
    var clean = s.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    if (clean.toLowerCase().startsWith('manga/')) {
      clean = clean.substring(6).replaceAll(RegExp(r'^/+|/+$'), '');
    }
    return clean.replaceAll('/', '~');
  }

  static String _cleanRawSegment(String c) {
    var clean = c.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    if (clean.contains('/')) {
      final parts = clean.split('/');
      clean = parts.lastWhere((p) => p.isNotEmpty, orElse: () => clean);
    }
    clean = clean.replaceAll(RegExp(r'\.(html|htm|php)$', caseSensitive: false), '');
    return clean;
  }

  static String _cleanChapter(String c, [String? mangaSlug]) {
    var clean = _cleanRawSegment(c);

    // Jika ada mangaSlug dan clean diawali oleh mangaSlug, hapus prefix mangaSlug
    if (mangaSlug != null && mangaSlug.isNotEmpty) {
      final cleanManga = _cleanSlug(mangaSlug);
      if (clean.toLowerCase().startsWith('${cleanManga.toLowerCase()}-')) {
        clean = clean.substring(cleanManga.length + 1);
      } else if (clean.toLowerCase().startsWith(cleanManga.toLowerCase())) {
        clean = clean.substring(cleanManga.length);
      }
    }

    // Jika sekarang diawali "chapter-", "ch-", "bab-", "Chapter 2.1", dsb:
    // e.g. "chapter-1" -> "1", "ch-25" -> "25", "Chapter 2.1" -> "2.1"
    final chPrefixMatch = RegExp(
      r'^(?:chapter|ch\.?|bab)[-_\s]*([0-9.]+[a-zA-Z0-9._-]*)$',
      caseSensitive: false,
    ).firstMatch(clean);
    if (chPrefixMatch != null) {
      clean = chPrefixMatch.group(1)!;
    }

    // Jika diawali "Chapter 2.1 - Judul" / "Bab 3: Judul" (ada spasi sebelum pemisah judul)
    final chTitledMatch = RegExp(
      r'^(?:chapter|ch\.?|bab)\s+([0-9]+(?:\.[0-9]+)*)\s+[-–:].*$',
      caseSensitive: false,
    ).firstMatch(clean);
    if (chTitledMatch != null) {
      clean = chTitledMatch.group(1)!;
    }

    // Jika masih mengandung pola "...-chapter-N" atau "-ch-N"
    final midChapterMatch = RegExp(
      r'(?:^|[-_/\s])(?:chapter|ch\.?|bab)[-_\s/]?([0-9.]+[a-zA-Z0-9._-]*)$',
      caseSensitive: false,
    ).firstMatch(clean);
    if (midChapterMatch != null) {
      clean = midChapterMatch.group(1)!;
    }

    return clean;
  }

  ({List<MangaItem> data, Pagination? pagination}) _parseListResult(
    dynamic res,
    String source,
  ) {
    if (res is! Map) {
      return (data: <MangaItem>[], pagination: null);
    }

    final rawList = res['data'] as List? ?? [];
    final data = rawList
        .map((i) => MangaItem.fromJson(Map<String, dynamic>.from(i as Map), defaultSource: source))
        .toList();

    Pagination? pagination;
    if (res['pagination'] is Map) {
      pagination = Pagination.fromJson(Map<String, dynamic>.from(res['pagination'] as Map));
    } else {
      final page = (res['page'] as num?)?.toInt() ?? 1;
      final hasNext = res['hasNextPage'] as bool? ?? false;
      pagination = Pagination(
        page: page,
        hasNextPage: hasNext,
        nextPage: hasNext ? page + 1 : null,
        prevPage: page > 1 ? page - 1 : null,
      );
    }

    return (data: data, pagination: pagination);
  }
}
