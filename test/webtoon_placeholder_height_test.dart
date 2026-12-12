import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:manga_app/core/storage/local_storage.dart';
import 'package:manga_app/features/reader/manga_reader_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Placeholder webtoon harus memakai rasio gambar aslinya, supaya saat gambar
/// selesai dimuat tingginya tidak berubah dan konten tidak "glitch"/bergeser.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('webtoonPlaceholderHeight', () {
    test('memakai rasio asli gambar', () {
      expect(
        webtoonPlaceholderHeight(
          displayWidth: 400,
          fallbackHeight: 1200,
          pixelSize: const Size(800, 2400),
        ),
        1200,
      );
      expect(
        webtoonPlaceholderHeight(
          displayWidth: 400,
          fallbackHeight: 1200,
          pixelSize: const Size(800, 1200),
        ),
        600,
      );
    });

    test('fallback kalau ukuran asli belum diketahui atau tidak valid', () {
      expect(
        webtoonPlaceholderHeight(displayWidth: 400, fallbackHeight: 1200),
        1200,
      );
      expect(
        webtoonPlaceholderHeight(
          displayWidth: 400,
          fallbackHeight: 1200,
          pixelSize: const Size(0, 0),
        ),
        1200,
      );
      expect(
        webtoonPlaceholderHeight(
          displayWidth: 0,
          fallbackHeight: 1200,
          pixelSize: const Size(800, 2400),
        ),
        1200,
      );
    });
  });

  group('LocalStorage page pixel size', () {
    late Directory tempDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('page_size_test_');
      await LocalStorage.init(tempDir.path);
    });

    tearDown(() async {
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

    test('menyimpan dan membaca kembali dimensi halaman', () async {
      const url = 'https://cdn.example.com/ch-1/001.jpg';
      expect(LocalStorage.getPagePixelSize(url), isNull);

      await LocalStorage.savePagePixelSize(url, 800, 2400);

      final size = LocalStorage.getPagePixelSize(url);
      expect(size, isNotNull);
      expect(size!.width, 800);
      expect(size.height, 2400);
    });

    test('url kosong tidak menyimpan apa pun', () async {
      await LocalStorage.savePagePixelSize('', 800, 2400);
      expect(LocalStorage.getPagePixelSize(''), isNull);
    });
  });
}