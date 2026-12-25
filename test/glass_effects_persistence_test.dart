import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:manga_app/core/providers/glass_effects_provider.dart';
import 'package:manga_app/core/storage/glass_effects_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('toggle Kurangi efek kaca tersimpan setelah aplikasi dibuka ulang', () async {
    final tempDir = await Directory.systemTemp.createTemp('glass_effects_test_');
    Hive.init(tempDir.path);

    try {
      var box = await Hive.openBox(GlassEffectsPreferences.boxName);
      expect(GlassEffectsPreferences.isReduced(), isFalse);

      final first = ProviderContainer();
      await first.read(glassEffectsProvider.notifier).setReduced(true);
      expect(first.read(glassEffectsProvider), isTrue);
      expect(GlassEffectsPreferences.isReduced(), isTrue);
      first.dispose();
      await box.close();

      // Simulasi aplikasi ditutup lalu dibuka lagi.
      box = await Hive.openBox(GlassEffectsPreferences.boxName);
      expect(GlassEffectsPreferences.isReduced(), isTrue);
      final second = ProviderContainer();
      expect(second.read(glassEffectsProvider), isTrue);
      await second.read(glassEffectsProvider.notifier).setReduced(false);
      second.dispose();
      await box.close();

      box = await Hive.openBox(GlassEffectsPreferences.boxName);
      expect(GlassEffectsPreferences.isReduced(), isFalse);
      await box.close();
    } finally {
      await Hive.close();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    }
  });
}
