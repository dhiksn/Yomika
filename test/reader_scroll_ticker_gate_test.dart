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

class _FakeApiClient extends ApiClient {
  final int totalPages;
  final List<Chapter> allChapters;

  _FakeApiClient({required this.totalPages, required this.allChapters});

  @override
  Future<MangaDetails> getDetails(String source, String slug) async {
    return MangaDetails(
      source: source,
      title: 'Gate Manhwa',
      cover: null,
      author: 'A',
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
        (i) => MangaPage(page: i + 1, url: 'https://example.com/p_$i.png'),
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
    tempDir = await Directory.systemTemp.createTemp('ticker_gate_test_');
    await LocalStorage.init(tempDir.path);
    await LocalStorage.setReaderMode('webtoon');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deviceChannel, (call) async {
      if (call.method == 'getBatteryLevel') return 88;
      return null;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deviceChannel, null);
    await Hive.close()
        .timeout(const Duration(seconds: 1), onTimeout: () => <void>[]);
    if (tempDir.existsSync()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  /// TickerMode yang dipasang pembungkus halaman webtoon (bukan milik
  /// MaterialApp) selalu berisi satu halaman; kita hanya peduli nilainya.
  List<bool> pageGateStates(WidgetTester tester) => tester
      .widgetList<TickerMode>(find.byType(TickerMode))
      .map((w) => w.enabled)
      .toList();

  testWidgets(
    'Webtoon: ticker halaman dibekukan selama scroll dan hidup lagi setelah diam',
    (tester) async {
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const totalPages = 30;
      final chapters = List.generate(
        3,
        (i) => Chapter(chapter: 'ch-${i + 1}', title: 'Bab ${i + 1}', slug: 'ch-${i + 1}'),
      );
      final api = _FakeApiClient(totalPages: totalPages, allChapters: chapters);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Gate Manhwa',
              mangaSlug: 'gate-manhwa',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.first,
            ),
          ),
        ),
      );
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final states = pageGateStates(tester);
      expect(states, isNotEmpty, reason: 'halaman webtoon harus terbangun');
      expect(states.every((enabled) => enabled), isTrue,
          reason: 'sebelum scroll, semua animasi halaman hidup');

      // Drag ke atas (scroll ke bawah) lalu tahan: gate harus menutup.
      final gesture = await tester.startGesture(const Offset(270, 500));
      for (int i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(0, -30));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(pageGateStates(tester), contains(false),
          reason: 'selama scroll, spinner/animasi halaman dibekukan');

      await gesture.up();

      // Fling boleh jalan beberapa detik; tunggu sampai benar-benar diam.
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (pageGateStates(tester).every((enabled) => enabled)) break;
      }

      expect(pageGateStates(tester).every((enabled) => enabled), isTrue,
          reason: 'setelah berhenti menggulir, animasi halaman hidup lagi');
    },
  );
}
