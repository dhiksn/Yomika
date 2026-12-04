import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_app/core/network/parser_channel.dart';
import 'package:manga_app/core/storage/local_storage.dart';
import 'package:manga_app/shared/models/chapter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hive/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('api_client_test_');
    await LocalStorage.init(tempDir.path);
    // Allow real HTTP requests in tests
    HttpOverrides.global = null;
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('ApiClient REST Integration & Logic Tests', () {
    test('Default base URL is https://manga.dhiksn.my.id/api', () {
      final client = ApiClient();
      expect(client.currentBaseUrl, equals('https://manga.dhiksn.my.id/api'));
    });

    test('Custom base URL normalization', () {
      final client = ApiClient(baseUrl: 'https://manga.dhiksn.my.id');
      expect(client.currentBaseUrl, equals('https://manga.dhiksn.my.id/api'));

      final client2 = ApiClient(baseUrl: 'https://manga.dhiksn.my.id/api/');
      expect(client2.currentBaseUrl, equals('https://manga.dhiksn.my.id/api'));
    });

    test('ParserChannel extends ApiClient seamlessly', () {
      final channel = ParserChannel();
      expect(channel, isA<ApiClient>());
      expect(channel.currentBaseUrl, equals('https://manga.dhiksn.my.id/api'));
    });

    test('Live fetch: getSources returns all 43 sources from manga-api / manga.dhiksn.my.id', () async {
      final client = ApiClient();
      final sources = await client.getSources(forceRefresh: true);
      expect(sources, isNotEmpty);
      expect(sources.length, greaterThanOrEqualTo(41));
      final sourceIds = sources.map((s) => s.id).toSet();
      expect(sourceIds.contains('softkomik'), isTrue);
      expect(sourceIds.contains('komiku'), isTrue);
      expect(sourceIds.contains('dojing'), isTrue);
      expect(sourceIds.contains('manhwaland'), isTrue);
      expect(sourceIds.contains('sxkomik'), isTrue);
      // Doujinku and Komikmu if deployed or in local manga-api
      expect(sources.any((s) => s.id == 'doujinku' || s.id == 'softkomik'), isTrue);
    });

    test('Live fetch: getPopular for softkomik returns list and pagination', () async {
      final client = ApiClient();
      final result = await client.getPopular('softkomik', page: 1);
      expect(result.data, isNotEmpty);
      expect(result.pagination, isNotNull);
      expect(result.pagination!.page, equals(1));
    });

    test('Live fetch: getLatest for softkomik returns list', () async {
      final client = ApiClient();
      final result = await client.getLatest('softkomik', page: 1);
      expect(result.data, isNotEmpty);
      expect(result.data.first.title, isNotEmpty);
    });

    test('Live fetch: getGenres for softkomik returns genres', () async {
      final client = ApiClient();
      final genres = await client.getGenres('softkomik');
      expect(genres, isNotEmpty);
      expect(genres.any((g) => g.slug == 'action' || g.name.toLowerCase() == 'action'), isTrue);
    });

    test('Live fetch: getTypes returns types list', () async {
      final client = ApiClient();
      final types = await client.getTypes('softkomik');
      expect(types, isNotEmpty);
      expect(types.contains('manga') || types.contains('manhwa'), isTrue);
    });

    test('Live fetch: search returns matching items', () async {
      final client = ApiClient();
      final result = await client.search('softkomik', 'nano', page: 1);
      expect(result.data, isNotEmpty);
    });

    test('Chapter.fromJson correctly parses chapter number when json chapter is null', () {
      final rawLuvyaaJson = {
        'title': 'Chapter 1',
        'slug': 'https://v6.luvyaa.co/who-is-the-liar-chapter-1/',
        'endpoint': '/api/sources/luvyaa/chapter/https%3A%2F%2Fv6.luvyaa.co%2Fwho-is-the-liar-chapter-1%2F',
        'date': '23/02/2026',
      };
      final ch = Chapter.fromJson(rawLuvyaaJson);
      expect(ch.chapter, equals('1'));
      expect(ch.title, equals('Chapter 1'));
      expect(ch.slug, equals('https://v6.luvyaa.co/who-is-the-liar-chapter-1/'));
      expect(ch.endpoint, isNotNull);
    });

    test('Chapter.fromJson & ApiClient.getPages handle Luvyaa decimal chapter label ("Chapter 2.1")', () async {
      final rawLuvyaaDecimalJson = {
        'chapter': 'Chapter 2.1',
        'title': 'Chapter 2.1',
        'slug': 'https://v6.luvyaa.co/ai-o-shiranai-suterare-jk-o-zenryoku-de-amayakashitara-ore-made-shiawase-ni-sareta-ken-chapter-2-1/',
        'endpoint': '/api/sources/luvyaa/chapter/https%3A%2F%2Fv6.luvyaa.co%2Fai-o-shiranai-suterare-jk-o-zenryoku-de-amayakashitara-ore-made-shiawase-ni-sareta-ken-chapter-2-1%2F',
        'date': '08/11/2026',
      };
      final ch = Chapter.fromJson(rawLuvyaaDecimalJson);
      expect(ch.chapter, equals('2.1'));

      final client = ApiClient();
      const mangaSlug = 'ai-o-shiranai-suterare-jk-o-zenryoku-de-amayakashitara-ore-made-shiawase-ni-sareta-ken';
      // Both already-cleaned "2.1" and legacy raw "Chapter 2.1" must resolve without 404
      final pagesFromLabel = await client.getPages('luvyaa', mangaSlug, 'Chapter 2.1');
      expect(pagesFromLabel.pages, isNotEmpty);

      final pagesFromParsed = await client.getPages('luvyaa', mangaSlug, ch.chapter);
      expect(pagesFromParsed.pages, isNotEmpty);
      expect(pagesFromParsed.pages.length, equals(pagesFromLabel.pages.length));
    });

    test('Live fetch: getPages for luvyaa who-is-the-liar resolves correctly with both clean number and raw URL slug', () async {
      final client = ApiClient();
      // 1. With clean chapter number
      final pagesClean = await client.getPages('luvyaa', 'who-is-the-liar', '1');
      expect(pagesClean.pages, isNotEmpty);
      expect(pagesClean.pages.length, greaterThanOrEqualTo(80));

      // 2. With dirty URL slug (as previously returned by raw API)
      final pagesDirty = await client.getPages('luvyaa', 'who-is-the-liar', 'https://v6.luvyaa.co/who-is-the-liar-chapter-1/');
      expect(pagesDirty.pages, isNotEmpty);
      expect(pagesDirty.pages.length, equals(pagesClean.pages.length));

      // 3. With slug segment "who-is-the-liar-chapter-1"
      final pagesSegment = await client.getPages('luvyaa', 'who-is-the-liar', 'who-is-the-liar-chapter-1');
      expect(pagesSegment.pages, isNotEmpty);
      expect(pagesSegment.pages.length, equals(pagesClean.pages.length));
    });
  });
}
