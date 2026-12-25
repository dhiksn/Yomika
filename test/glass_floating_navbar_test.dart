import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:manga_app/core/theme/glass_theme_bridge.dart';
import 'package:manga_app/shared/widgets/floating_navbar.dart';
import 'package:manga_app/shared/widgets/glass_floating_navbar.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pumpFrames(WidgetTester tester, {int frames = 8}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

List<FloatingNavbarItem> _items({int badge = 5}) => [
      const FloatingNavbarItem(
        icon: Icons.history_rounded,
        activeIcon: Icons.history_toggle_off_rounded,
        label: 'Riwayat',
        svgAsset: 'assets/history.svg',
      ),
      const FloatingNavbarItem(
        icon: Icons.favorite_border_rounded,
        activeIcon: Icons.favorite_rounded,
        label: 'Disukai',
      ),
      const FloatingNavbarItem(
        icon: Icons.explore_outlined,
        activeIcon: Icons.explore_rounded,
        label: 'Jelajah',
      ),
      FloatingNavbarItem(
        icon: Icons.rss_feed_rounded,
        activeIcon: Icons.rss_feed_rounded,
        label: 'Umpan',
        badgeCount: badge,
      ),
    ];

Widget _app(Widget child) {
  return LiquidGlassWidgets.wrap(
    theme: GlassThemeBridge.standardTheme,
    child: MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('bottom nav kaca mempertahankan tap, tap ulang, badge, SVG, dan label', (tester) async {
    var index = 0;
    final taps = <int>[];
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => GlassFloatingNavbar(
            currentIndex: index,
            items: _items(),
            onTap: (value) {
              taps.add(value);
              setState(() => index = value);
            },
          ),
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.text('Riwayat'), findsWidgets);
    expect(find.text('Disukai'), findsWidgets);
    expect(find.text('Jelajah'), findsWidgets);
    expect(find.text('Umpan'), findsWidgets);
    expect(find.text('+5'), findsWidgets);

    final barRect = tester.getRect(find.byType(GlassTabBar));
    expect(barRect.width, lessThan(800));

    Offset tabCenter(int i) => Offset(
          barRect.left + barRect.width * (i + 0.5) / 4,
          barRect.center.dy,
        );

    await tester.tapAt(tabCenter(1));
    await _pumpFrames(tester);
    expect(index, 1);
    expect(taps, [1]);

    // Tap ulang tab yang sama tetap memanggil callback dan memicu animasi.
    await tester.tapAt(tabCenter(1));
    await _pumpFrames(tester);
    expect(index, 1);
    expect(taps, [1, 1]);

    await tester.tapAt(tabCenter(3));
    await _pumpFrames(tester);
    expect(index, 3);
    expect(taps, [1, 1, 3]);
  });

  testWidgets('label bisa disembunyikan dan mode non-floating selebar layar', (tester) async {
    final items = _items(badge: 0);
    await tester.pumpWidget(
      _app(
        GlassFloatingNavbar(
          currentIndex: 0,
          items: items,
          showLabels: false,
          onTap: (_) {},
        ),
      ),
    );
    await _pumpFrames(tester);
    expect(find.text('Riwayat'), findsNothing);
    expect(find.text('Disukai'), findsNothing);
    expect(find.text('Jelajah'), findsNothing);
    expect(find.text('Umpan'), findsNothing);
    final floatingSize = tester.getSize(find.byType(GlassTabBar));
    expect(floatingSize.width, lessThan(800));
    expect(tester.getSize(find.byType(GlassFloatingNavbar)).height, 76);

    await tester.pumpWidget(
      _app(
        GlassFloatingNavbar(
          currentIndex: 0,
          items: items,
          isFloating: false,
          showLabels: true,
          onTap: (_) {},
        ),
      ),
    );
    await _pumpFrames(tester);
    expect(find.text('Riwayat'), findsWidgets);
    final dockedSize = tester.getSize(find.byType(GlassTabBar));
    expect(dockedSize.width, 800);
    expect(tester.getSize(find.byType(GlassFloatingNavbar)).height, 72);
  });

  testWidgets('bottom nav kaca bersembunyi saat search dibuka dan muncul lagi', (tester) async {
    final searchOpen = ValueNotifier<bool>(false);
    addTearDown(searchOpen.dispose);
    await tester.pumpWidget(
      _app(
        GlassFloatingNavbar(
          currentIndex: 0,
          items: _items(),
          searchOpenNotifier: searchOpen,
          onTap: (_) {},
        ),
      ),
    );
    await _pumpFrames(tester);

    SlideTransition slide() => tester.widget<SlideTransition>(
          find
              .ancestor(
                of: find.byType(GlassTabBar),
                matching: find.byType(SlideTransition),
              )
              .first,
        );

    expect(slide().position.value.dy, 0);

    searchOpen.value = true;
    await _pumpFrames(tester, frames: 6);
    expect(slide().position.value.dy, greaterThan(0));

    searchOpen.value = false;
    await _pumpFrames(tester, frames: 6);
    expect(slide().position.value.dy, 0);
  });
}
