import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:manga_app/core/network/api_client.dart';
import 'package:manga_app/core/providers/app_providers.dart';
import 'package:manga_app/core/storage/local_storage.dart';
import 'package:manga_app/features/reader/manga_reader_screen.dart';
import 'package:manga_app/shared/models/chapter.dart';
import 'package:manga_app/shared/models/chapter_pages.dart';
import 'package:manga_app/shared/models/manga_details.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Kasus nyata: bab terakhir dibaca sampai habis (halaman terakhir adalah
/// halaman kredit/promo yang pendek), lalu reader ditutup dengan tombol back
/// sistem. Yang tersimpan harus ujung bab (page == totalPages, percent 1.0),
/// supaya badge riwayat jadi centang dan "Lanjut" mendarat di halaman terakhir.
class _FakeApiClient extends ApiClient {
  final int totalPages;
  final List<Chapter> allChapters;

  _FakeApiClient({required this.totalPages, required this.allChapters});

  @override
  Future<MangaDetails> getDetails(String source, String slug) async {
    return MangaDetails(
      source: source,
      title: 'Test Manhwa',
      cover: null,
      author: 'Author',
      status: 'Ongoing',
      genres: const [],
      synopsis: '',
      totalChapters: allChapters.length,
      chapters: allChapters,
      similar: const [],
    );
  }

  @override
  Future<ChapterPages> getPages(
    String source,
    String slug,
    String chapter, {
    String? cdn,
    Object? server,
  }) async {
    return ChapterPages(
      manga: slug,
      chapter: chapter,
      totalPages: totalPages,
      pages: List.generate(
        totalPages,
        // URL kosong: halaman memakai placeholder (tanpa jaringan/cache manager),
        // sama seperti suite reader lainnya di repo ini.
        (i) => MangaPage(page: i + 1, url: ''),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const deviceChannel = MethodChannel('org.dhiksn.yomika/device');
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('reader_last_page_');
    await LocalStorage.init(tempDir.path);
    await LocalStorage.setReaderMode('webtoon');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deviceChannel, (call) async {
      if (call.method == 'getBatteryLevel') return 93;
      return null;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deviceChannel, null);
    await Hive.close().timeout(
      const Duration(seconds: 1),
      onTimeout: () => <void>[],
    );
    if (tempDir.existsSync()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  testWidgets(
    'Closing the reader at the end of the last chapter stores page==totalPages and percent 1.0',
    (tester) async {
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const totalPages = 13;
      const mangaSlug = 'test-last-page';
      final chapters = List.generate(
        40,
        (i) => Chapter(
          chapter: 'ch-${i + 1}',
          title: 'Chapter ${i + 1}',
          slug: 'ch-${i + 1}',
        ),
      );
      final api = _FakeApiClient(totalPages: totalPages, allChapters: chapters);

      // Reader dibuka dari riwayat ("Lanjut") tepat di ujung bab terakhir.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MangaReaderScreen(
                          mangaTitle: 'Test Manhwa',
                          mangaSlug: mangaSlug,
                          source: 'komiku',
                          chapters: chapters,
                          initialChapter: chapters.last,
                          initialPage: totalPages,
                          startAtEnd: true,
                        ),
                      ),
                    ),
                    child: const Text('buka'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('buka'));
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      // Keluar selagi resume ke ujung bab masih berjalan (settle timer masih
      // hidup) — inilah momen yang dulu melewatkan commit sama sekali.
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();

      // Tombol back sistem (PopScope) — jalur keluar yang dipakai di HP.
      await tester.binding.handlePopRoute();
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();

      final hist = LocalStorage.getHistoryItem(mangaSlug, source: 'komiku');
      expect(hist, isNotNull);
      expect(hist!['chapterSlug'], chapters.last.slug);
      expect(hist['totalPages'], totalPages);
      expect(hist['page'], totalPages);
      expect(hist['percent'], 1.0);
      expect(hist['chapterNumber'], chapters.length);
      expect(hist['totalChapters'], chapters.length);
      // Badge riwayat membaca field ini: 1.0 → centang, bukan "99%".
      expect(
        LocalStorage.getHistoryProgress(mangaSlug, source: 'komiku'),
        1.0,
      );
    },
  );
}
