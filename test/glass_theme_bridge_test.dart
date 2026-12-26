import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:manga_app/core/providers/glass_effects_provider.dart';
import 'package:manga_app/core/theme/glass_theme_bridge.dart';
import 'package:material_ui/material_ui.dart';

class _TestGlassEffectsNotifier extends GlassEffectsNotifier {
  @override
  bool build() => false;

  @override
  Future<void> setReduced(bool value) async {
    state = value;
  }
}

class _HomePage extends StatelessWidget {
  const _HomePage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const _SecondPage()),
            );
          },
          child: const Text('Buka halaman kedua'),
        ),
      ),
    );
  }
}

class _SecondPage extends StatefulWidget {
  const _SecondPage();

  @override
  State<_SecondPage> createState() => _SecondPageState();
}

class _SecondPageState extends State<_SecondPage> {
  final ScrollController controller = ScrollController();
  int counter = 0;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Halaman kedua')),
      body: Column(
        children: [
          Text('Counter: $counter'),
          ElevatedButton(
            onPressed: () => setState(() => counter++),
            child: const Text('Tambah'),
          ),
          Expanded(
            child: ListView.builder(
              key: const ValueKey('second-list'),
              controller: controller,
              itemCount: 40,
              itemBuilder: (context, index) => ListTile(
                title: Text('Item $index'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

GlassAdaptiveScope _nearestAdaptiveScope(BuildContext context) {
  GlassAdaptiveScope? result;
  context.visitAncestorElements((element) {
    final widget = element.widget;
    if (widget is GlassAdaptiveScope) {
      result = widget;
      return false;
    }
    return true;
  });
  return result!;
}

void main() {
  testWidgets(
    'toggle Kurangi efek kaca mempertahankan Navigator dan state layar',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          glassEffectsProvider.overrideWith(_TestGlassEffectsNotifier.new),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: LiquidGlassWidgets.wrap(
            adaptiveQuality: true,
            adaptiveConfig: GlassThemeBridge.adaptiveConfig,
            theme: GlassThemeBridge.standardTheme,
            brightnessResolver: Theme.maybeBrightnessOf,
            child: MaterialApp(
              builder: (context, child) => GlassThemeBridge(child: child!),
              home: const _HomePage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Buka halaman kedua'));
      await tester.pumpAndSettle();
      expect(find.text('Halaman kedua'), findsOneWidget);

      final navState = tester.state<NavigatorState>(find.byType(Navigator));
      final pageState = tester.state<_SecondPageState>(find.byType(_SecondPage));
      expect(navState.canPop(), isTrue);

      await tester.tap(find.text('Tambah'));
      await tester.pump();
      await tester.tap(find.text('Tambah'));
      await tester.pump();
      expect(pageState.counter, 2);

      await tester.drag(
        find.byKey(const ValueKey('second-list')),
        const Offset(0, -350),
      );
      await tester.pumpAndSettle();
      final offsetBefore = pageState.controller.offset;
      expect(offsetBefore, greaterThan(0));

      await container.read(glassEffectsProvider.notifier).setReduced(true);
      await tester.pumpAndSettle();

      expect(identical(tester.state<NavigatorState>(find.byType(Navigator)), navState), isTrue);
      expect(identical(tester.state<_SecondPageState>(find.byType(_SecondPage)), pageState), isTrue);
      expect(find.text('Halaman kedua'), findsOneWidget);
      expect(navState.canPop(), isTrue);
      expect(pageState.counter, 2);
      expect(pageState.controller.offset, closeTo(offsetBefore, 0.01));

      final pageContext = tester.element(find.byType(_SecondPage));
      expect(
        GlassTheme.of(pageContext).data.qualityFor(pageContext),
        GlassQuality.minimal,
      );
      expect(
        GlassAdaptiveScopeData.maybeOf(pageContext)?.effectiveQuality,
        GlassQuality.minimal,
      );
      var adaptive = _nearestAdaptiveScope(pageContext);
      expect(adaptive.maxQuality, GlassQuality.minimal);
      expect(adaptive.initialQuality, GlassQuality.minimal);
      expect(adaptive.allowStepUp, isFalse);

      await container.read(glassEffectsProvider.notifier).setReduced(false);
      await tester.pumpAndSettle();

      expect(identical(tester.state<NavigatorState>(find.byType(Navigator)), navState), isTrue);
      expect(identical(tester.state<_SecondPageState>(find.byType(_SecondPage)), pageState), isTrue);
      expect(find.text('Halaman kedua'), findsOneWidget);
      expect(navState.canPop(), isTrue);
      expect(pageState.counter, 2);
      expect(pageState.controller.offset, closeTo(offsetBefore, 0.01));

      expect(
        GlassTheme.of(pageContext).data.qualityFor(pageContext),
        GlassQuality.standard,
      );
      adaptive = _nearestAdaptiveScope(pageContext);
      expect(adaptive.maxQuality, GlassQuality.standard);
      expect(adaptive.initialQuality, GlassQuality.standard);
      expect(adaptive.allowStepUp, isTrue);
    },
  );
}
