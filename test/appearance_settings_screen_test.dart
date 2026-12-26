import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:manga_app/core/providers/glass_effects_provider.dart';
import 'package:manga_app/core/storage/glass_effects_preferences.dart';
import 'package:manga_app/core/storage/local_storage.dart';
import 'package:manga_app/core/theme/glass_theme_bridge.dart';
import 'package:manga_app/features/settings/appearance_settings_screen.dart';
import 'package:manga_app/shared/widgets/glass_modal_style.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestGlassEffectsNotifier extends GlassEffectsNotifier {
  @override
  bool build() => GlassEffectsPreferences.isReduced();

  @override
  Future<void> setReduced(bool value) async {
    state = value;
    await GlassEffectsPreferences.setReduced(value);
  }
}

Future<void> _pumpFrames(WidgetTester tester, {int frames = 10}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapAndFlush(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  await _pumpFrames(tester);
}

Future<void> _pumpAppearance(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        glassEffectsProvider.overrideWith(_TestGlassEffectsNotifier.new),
      ],
      child: LiquidGlassWidgets.wrap(
        theme: GlassThemeBridge.standardTheme,
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          builder: (context, child) => GlassThemeBridge(child: child!),
          home: const AppearanceSettingsScreen(),
        ),
      ),
    ),
  );
  await _pumpFrames(tester, frames: 12);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('appearance_test_');
    await LocalStorage.init(tempDir.path);
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('dialog tema menyimpan pilihan dan bisa ditutup', (tester) async {
    await _pumpAppearance(tester);

    await tester.tap(find.text('Tema Gelap / Terang'));
    await _pumpFrames(tester);
    expect(find.byType(GlassCompactDialogFrame), findsOneWidget);

    await _tapAndFlush(tester, find.text('Mode Gelap (Dark)'));
    expect(find.byType(GlassCompactDialogFrame), findsNothing);
    expect(LocalStorage.getThemeMode(), 'dark');
    expect(find.text('Mode Gelap'), findsOneWidget);

    await tester.tap(find.text('Tema Gelap / Terang'));
    await _pumpFrames(tester);
    await tester.tap(find.text('Tutup'));
    await _pumpFrames(tester);
    expect(find.byType(GlassCompactDialogFrame), findsNothing);
    expect(LocalStorage.getThemeMode(), 'dark');
  });

  testWidgets('dialog format tanggal menyimpan pilihan dan bisa ditutup', (tester) async {
    await _pumpAppearance(tester);

    await tester.tap(find.text('Format Tanggal Bab'));
    await _pumpFrames(tester);
    await _tapAndFlush(tester, find.text('Selalu Tanggal Kalender (Absolut)'));
    expect(find.byType(GlassCompactDialogFrame), findsNothing);
    expect(LocalStorage.getChapterDateFormat(), 'absolute');
    expect(find.text('Selalu Tanggal Kalender'), findsOneWidget);

    await tester.tap(find.text('Format Tanggal Bab'));
    await _pumpFrames(tester);
    expect(find.byType(GlassCompactDialogFrame), findsOneWidget);
    await tester.tapAt(const Offset(2, 2));
    await _pumpFrames(tester);
    expect(find.byType(GlassCompactDialogFrame), findsNothing);
    expect(LocalStorage.getChapterDateFormat(), 'absolute');
  });

  testWidgets('dialog urutan bab menyimpan pilihan dan bisa ditutup', (tester) async {
    await _pumpAppearance(tester);

    await tester.tap(find.text('Urutan Bab Default'));
    await _pumpFrames(tester);
    await _tapAndFlush(tester, find.text('Terlama ke Terbaru (Menaik)'));
    expect(find.byType(GlassCompactDialogFrame), findsNothing);
    expect(LocalStorage.getChapterSortAscending(), isTrue);
    expect(find.text('Terlama ke Terbaru (Menaik)'), findsOneWidget);

    await tester.tap(find.text('Urutan Bab Default'));
    await _pumpFrames(tester);
    await tester.tap(find.text('Tutup'));
    await _pumpFrames(tester);
    expect(find.byType(GlassCompactDialogFrame), findsNothing);
    expect(LocalStorage.getChapterSortAscending(), isTrue);
  });

  testWidgets('dialog PIN memvalidasi, menyimpan, dan bisa ditutup', (tester) async {
    await _pumpAppearance(tester);
    await tester.scrollUntilVisible(
      find.text('Kunci Aplikasi (PIN Lock)'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await _pumpFrames(tester);

    await tester.tap(find.text('Kunci Aplikasi (PIN Lock)'));
    await _pumpFrames(tester);
    expect(find.byType(GlassCompactDialogFrame), findsOneWidget);
    await tester.tap(find.text('Batal'));
    await _pumpFrames(tester);
    expect(find.byType(GlassCompactDialogFrame), findsNothing);
    expect(LocalStorage.isAppLockEnabled(), isFalse);

    await tester.tap(find.text('Kunci Aplikasi (PIN Lock)'));
    await _pumpFrames(tester);
    expect(find.byType(GlassCompactDialogFrame), findsOneWidget);

    await tester.enterText(find.byType(TextField), '12');
    await tester.tap(find.text('Simpan'));
    await _pumpFrames(tester);
    expect(find.byType(GlassCompactDialogFrame), findsOneWidget);
    expect(find.text('PIN harus 4 digit angka'), findsOneWidget);
    expect(LocalStorage.isAppLockEnabled(), isFalse);

    await tester.enterText(find.byType(TextField), '1234');
    await _tapAndFlush(tester, find.text('Simpan'));
    expect(find.byType(GlassCompactDialogFrame), findsNothing);
    expect(LocalStorage.isAppLockEnabled(), isTrue);
    expect(LocalStorage.getAppLockPin(), '1234');
  });

  testWidgets('switch Kurangi efek kaca mengubah dan menyimpan state', (tester) async {
    await _pumpAppearance(tester);

    final toggle = find.descendant(
      of: find.ancestor(
        of: find.text('Kurangi efek kaca'),
        matching: find.byType(GlassListTile),
      ),
      matching: find.byType(CupertinoSwitch),
    );
    expect(toggle, findsOneWidget);
    expect(tester.widget<CupertinoSwitch>(toggle).value, isFalse);

    await _tapAndFlush(tester, find.text('Kurangi efek kaca'));
    expect(tester.widget<CupertinoSwitch>(toggle).value, isTrue);
    expect(GlassEffectsPreferences.isReduced(), isTrue);
    expect(
      GlassAdaptiveScopeData.maybeOf(
        tester.element(find.byType(AppearanceSettingsScreen)),
      )?.effectiveQuality,
      GlassQuality.minimal,
    );

    await _tapAndFlush(tester, find.text('Kurangi efek kaca'));
    expect(tester.widget<CupertinoSwitch>(toggle).value, isFalse);
    expect(GlassEffectsPreferences.isReduced(), isFalse);
  });
}
