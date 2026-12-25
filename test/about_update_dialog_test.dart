import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:manga_app/core/services/app_update_service.dart';
import 'package:manga_app/core/theme/glass_theme_bridge.dart';
import 'package:manga_app/features/settings/about_settings_screen.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _frames(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('dialog update AboutSettings menampilkan data dan bisa ditutup', (tester) async {
    const info = AppUpdateInfo(
      tagName: 'v2.0.0',
      version: '2.0.0',
      releaseNotes: 'Perbaikan bug\nFitur baru',
      htmlUrl: 'https://example.com/release',
      apkName: 'app-arm64-v8a-release.apk',
      apkDownloadUrl: 'https://example.com/app.apk',
      apkSizeBytes: 12345678,
      currentVersion: '1.4.7',
    );

    await tester.pumpWidget(
      GlassTheme(
        data: GlassThemeBridge.standardTheme,
        child: MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => const UpdateDownloadDialog(info: info),
                    );
                  },
                  child: const Text('Buka Update'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await _frames(tester);

    await tester.tap(find.text('Buka Update'));
    await _frames(tester);

    expect(find.text('Pembaruan Tersedia (v2.0.0)'), findsOneWidget);
    expect(find.text('v1.4.7  →  v2.0.0'), findsOneWidget);
    expect(find.textContaining('app-arm64-v8a-release.apk'), findsOneWidget);
    expect(find.text('Catatan Rilis'), findsOneWidget);
    expect(find.text('Perbaikan bug\nFitur baru'), findsOneWidget);
    expect(find.text('Tutup'), findsOneWidget);
    expect(find.text('Unduh & Pasang'), findsOneWidget);

    await tester.tap(find.text('Tutup'));
    await _frames(tester);
    expect(find.text('Pembaruan Tersedia (v2.0.0)'), findsNothing);
  });
}
