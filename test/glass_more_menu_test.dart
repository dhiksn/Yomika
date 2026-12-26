import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:manga_app/core/theme/glass_theme_bridge.dart';
import 'package:manga_app/shared/widgets/glass_more_menu.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pumpFrames(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget _app(Widget home) {
  return ProviderScope(
    child: LiquidGlassWidgets.wrap(
      theme: GlassThemeBridge.standardTheme,
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (context, child) => GlassThemeBridge(child: child!),
        home: home,
      ),
    ),
  );
}

void main() {
  testWidgets('GlassMoreMenu tampil sebagai GlassMenu dan memanggil aksi', (
    tester,
  ) async {
    final selected = <String>[];

    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Center(
            child: GlassMoreMenu<String>(
              tooltip: 'Opsi lainnya',
              items: const [
                GlassMoreMenuItem(
                  value: 'satu',
                  label: 'Aksi Satu',
                  icon: Icons.edit_outlined,
                ),
                GlassMoreMenuItem(
                  value: 'dua',
                  label: 'Hapus',
                  icon: Icons.delete_outline_rounded,
                  isDestructive: true,
                ),
              ],
              onSelected: selected.add,
            ),
          ),
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byType(GlassMenu), findsOneWidget);
    expect(
      tester.widget<GlassMenu>(find.byType(GlassMenu)).enableContinuousSwipe,
      isTrue,
    );
    expect(find.byTooltip('Opsi lainnya'), findsOneWidget);
    expect(find.text('Aksi Satu'), findsNothing);

    await tester.tap(find.byTooltip('Opsi lainnya'));
    await _pumpFrames(tester, frames: 16);

    expect(find.text('Aksi Satu'), findsOneWidget);
    expect(find.text('Hapus'), findsOneWidget);

    await tester.tap(find.text('Aksi Satu'));
    await _pumpFrames(tester, frames: 16);

    expect(selected, ['satu']);
  });
}
