import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/local_storage.dart';
import '../models/page_translation_result.dart';
import '../models/translation_language.dart';
import 'translation_cache_service.dart';

/// Master translation engine backed by manga-api's image translation endpoints
/// (`/api/manga/translate/download` or `/api/torii/translate/download`).
class MangaTranslatorEngine {
  static final TranslationCacheService _cacheService = TranslationCacheService.instance;
  static final Map<String, CancelToken> _activeTokens = {};

  /// Cancels an in-flight translation request for [pageKey].
  static void cancelPage(String pageKey) {
    final token = _activeTokens.remove(pageKey);
    if (token != null && !token.isCancelled) {
      token.cancel('Dibatalkan pengguna');
    }
  }

  /// Cancels all in-flight translation requests.
  static void cancelAll() {
    for (final token in _activeTokens.values) {
      if (!token.isCancelled) {
        token.cancel('Dibatalkan pengguna');
      }
    }
    _activeTokens.clear();
  }

  static String _resolveApiBaseUrl() {
    try {
      final stored = LocalStorage.getBaseUrl().trim();
      if (stored.isNotEmpty) {
        var clean = stored.replaceAll(RegExp(r'/+$'), '');
        if (!clean.endsWith('/api')) {
          clean = '$clean/api';
        }
        return clean;
      }
    } catch (_) {}
    return ApiClient.defaultBaseUrl;
  }

  static String _resolveProvider() {
    try {
      final raw = LocalStorage.getTranslatorEngine().trim().toLowerCase();
      if (raw == 'torii' || raw == 'runemanga') return raw;
    } catch (_) {}
    return 'manga';
  }

  /// Process and translate a single manga page image via manga-api.
  static Future<PageTranslationResult> processPage({
    required File imageFile,
    required String pageKey,
    required TranslationLanguage sourceLanguage,
    required TranslationLanguage targetLanguage,
    String? providerOverride,
    bool bypassCache = false,
  }) async {
    final provider = providerOverride ?? _resolveProvider();

    // 1. Check disk cache first unless explicitly bypassed
    if (!bypassCache) {
      final cachedFile = await _cacheService.getTranslatedImage(
        pageKey,
        targetLang: targetLanguage.code,
        provider: provider,
      );
      if (cachedFile != null) {
        return PageTranslationResult(
          pageKey: pageKey,
          sourceLangCode: sourceLanguage.code,
          targetLangCode: targetLanguage.code,
          timestamp: DateTime.now(),
          translatedImagePath: cachedFile.path,
        );
      }
    }

    final baseUrl = _resolveApiBaseUrl();
    final endpoint = switch (provider) {
      'torii' => '$baseUrl/torii/translate/download',
      'runemanga' => '$baseUrl/runemanga/translate',
      _ => '$baseUrl/manga/translate/download',
    };

    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 25),
        sendTimeout: const Duration(seconds: 45),
        receiveTimeout: const Duration(seconds: 90),
        headers: const {
          'User-Agent': 'MangaReader/1.3.5',
        },
      ),
    );

    final fileName = imageFile.uri.pathSegments.isNotEmpty
        ? imageFile.uri.pathSegments.last
        : 'page.jpg';

    final formData = FormData.fromMap({
      'image': await MultipartFile.fromFile(
        imageFile.path,
        filename: fileName.isNotEmpty ? fileName : 'page.jpg',
      ),
      'to': targetLanguage.code,
      if (provider == 'torii') ...{
        'from': sourceLanguage.code,
        'translator': 'torii-1',
      } else if (provider == 'runemanga') ...{
        'from': sourceLanguage.code,
        'mode': 'translate',
      } else ...{
        'model': 'default',
        'font': 'CCWildWords.otf',
      },
    });

    final cancelToken = CancelToken();
    _activeTokens[pageKey]?.cancel('Diganti permintaan baru');
    _activeTokens[pageKey] = cancelToken;

    try {
      final response = await dio.post<List<int>>(
        endpoint,
        data: formData,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.bytes,
          validateStatus: (status) => status != null && status < 500,
        ),
      );

      final bytes = response.data;
      final contentType =
          (response.headers.value('content-type') ?? '').toLowerCase();

      if (response.statusCode != 200 ||
          bytes == null ||
          bytes.isEmpty ||
          contentType.contains('application/json')) {
        String errMsg = 'Server mengembalikan status ${response.statusCode}';
        if (bytes != null && bytes.isNotEmpty) {
          try {
            final decoded = jsonDecode(utf8.decode(bytes));
            if (decoded is Map && decoded['message'] != null) {
              errMsg = decoded['message'].toString();
            }
          } catch (_) {}
        }
        throw Exception(errMsg);
      }

      String ext = 'webp';
      if (contentType.contains('png')) {
        ext = 'png';
      } else if (contentType.contains('jpeg') || contentType.contains('jpg')) {
        ext = 'jpg';
      }

      final savedFile = await _cacheService.saveTranslatedImage(
        pageKey,
        Uint8List.fromList(bytes),
        targetLang: targetLanguage.code,
        provider: provider,
        ext: ext,
      );

      return PageTranslationResult(
        pageKey: pageKey,
        sourceLangCode: sourceLanguage.code,
        targetLangCode: targetLanguage.code,
        timestamp: DateTime.now(),
        translatedImagePath: savedFile.path,
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        throw Exception('Terjemahan dibatalkan');
      }
      String msg = e.message ?? 'Koneksi ke server terjemahan gagal';
      final data = e.response?.data;
      if (data is List<int> && data.isNotEmpty) {
        try {
          final decoded = jsonDecode(utf8.decode(data));
          if (decoded is Map && decoded['message'] != null) {
            msg = decoded['message'].toString();
          }
        } catch (_) {}
      }
      debugPrint('[MangaTranslatorEngine] DioException: $msg');
      throw Exception(msg);
    } finally {
      if (identical(_activeTokens[pageKey], cancelToken)) {
        _activeTokens.remove(pageKey);
      }
    }
  }
}
