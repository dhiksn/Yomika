import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:manga_app/core/services/app_update_service.dart';
import 'package:manga_app/core/theme/glass_theme_bridge.dart';
import 'package:manga_app/features/settings/about_settings_screen.dart';
import 'package:manga_app/shared/widgets/glass_modal_style.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _frames(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

const AppUpdateInfo _baseInfo = AppUpdateInfo(
  tagName: 'v2.0.0',
  version: '2.0.0',
  releaseNotes: 'Perbaikan bug\nFitur baru',
  htmlUrl: 'https://example.com/release',
  apkName: 'app-arm64-v8a-release.apk',
  apkDownloadUrl: 'https://example.com/app.apk',
  apkSizeBytes: 1000,
  currentVersion: '1.4.7',
);

Widget _app({required AppUpdateInfo info, bool compactHelper = false}) {
  return GlassTheme(
    data: GlassThemeBridge.standardTheme,
    child: MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () {
                if (compactHelper) {
                  showGlassCompactDialogFrame<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => UpdateDownloadDialog(info: info),
                  );
                } else {
                  showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => UpdateDownloadDialog(info: info),
                  );
                }
              },
              child: const Text('Buka Update'),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _openUpdate(
  WidgetTester tester, {
  AppUpdateInfo info = _baseInfo,
  bool compactHelper = true,
}) async {
  await tester.pumpWidget(_app(info: info, compactHelper: compactHelper));
  await _frames(tester);

  await tester.tap(find.text('Buka Update'));
  await _frames(tester);
}

void main() {
  tearDown(() {
    AppUpdateService.debugDownloadApkOverride = null;
    AppUpdateService.debugInstallApkOverride = null;
  });

  testWidgets('dialog update AboutSettings menampilkan data dan bisa ditutup', (tester) async {
    await _openUpdate(tester, info: _baseInfo);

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

  testWidgets('dialog update: downloading menampilkan progres lalu Batal membatalkan', (tester) async {
    final completer = Completer<String>();
    CancelToken? capturedToken;
    AppUpdateService.debugDownloadApkOverride = (
      url,
      fileName, {
      onProgress,
      cancelToken,
    }) {
      capturedToken = cancelToken;
      onProgress?.call(250, 1000);
      cancelToken?.whenCancel.then((_) {
        if (!completer.isCompleted) {
          completer.completeError(
            DioException(
              requestOptions: RequestOptions(path: url),
              type: DioExceptionType.cancel,
            ),
          );
        }
      });
      return completer.future;
    };

    await _openUpdate(tester);
    await tester.tap(find.text('Unduh & Pasang'));
    await _frames(tester);

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Batal'), findsOneWidget);
    expect(find.text('Tutup'), findsNothing);
    expect(find.text('Unduh & Pasang'), findsNothing);
    expect(find.text('250 B / 1000 B'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);

    await tester.tap(find.text('Batal'));
    await _frames(tester);

    expect(capturedToken?.isCancelled, isTrue);
    expect(find.text('Batal'), findsNothing);
    expect(find.text('Tutup'), findsOneWidget);
    expect(find.text('Unduh & Pasang'), findsOneWidget);
    expect(find.text('Pembaruan Tersedia (v2.0.0)'), findsOneWidget);
  });

  testWidgets('dialog update: permissionRequired menampilkan pesan dan Pasang Sekarang', (tester) async {
    var installCalls = 0;
    AppUpdateService.debugDownloadApkOverride = (
      url,
      fileName, {
      onProgress,
      cancelToken,
    }) async {
      onProgress?.call(1000, 1000);
      return 'C:\\cache\\updates\\app-arm64-v8a-release.apk';
    };
    AppUpdateService.debugInstallApkOverride = (path) async {
      installCalls++;
      return 'PERMISSION_REQUIRED';
    };

    await _openUpdate(tester);
    await tester.tap(find.text('Unduh & Pasang'));
    await _frames(tester);

    expect(installCalls, 1);
    expect(
      find.text('Izinkan Yomika memasang aplikasi dari sumber ini, lalu ketuk "Pasang Sekarang".'),
      findsOneWidget,
    );
    expect(find.text('Pasang Sekarang'), findsOneWidget);
    expect(find.text('Tutup'), findsOneWidget);
    expect(find.text('Unduh & Pasang'), findsNothing);
    expect(find.text('Unduhan selesai. Siap dipasang.'), findsNothing);

    await tester.tap(find.text('Pasang Sekarang'));
    await _frames(tester);
    expect(installCalls, 2);
  });

  testWidgets('dialog update: readyToInstall menampilkan status selesai', (tester) async {
    var installCalls = 0;
    AppUpdateService.debugDownloadApkOverride = (
      url,
      fileName, {
      onProgress,
      cancelToken,
    }) async {
      onProgress?.call(1000, 1000);
      return 'C:\\cache\\updates\\app-arm64-v8a-release.apk';
    };
    AppUpdateService.debugInstallApkOverride = (path) async {
      installCalls++;
      return 'STARTED';
    };

    await _openUpdate(tester);
    await tester.tap(find.text('Unduh & Pasang'));
    await _frames(tester);

    expect(installCalls, 1);
    expect(find.text('Unduhan selesai. Siap dipasang.'), findsOneWidget);
    expect(find.text('Pasang Sekarang'), findsOneWidget);
    expect(find.text('Tutup'), findsOneWidget);
    expect(find.text('Unduh & Pasang'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('dialog update: error menampilkan pesan gagal dan Unduh Ulang', (tester) async {
    AppUpdateService.debugDownloadApkOverride = (
      url,
      fileName, {
      onProgress,
      cancelToken,
    }) async {
      throw DioException(
        requestOptions: RequestOptions(path: url),
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: RequestOptions(path: url),
          statusCode: 500,
        ),
      );
    };

    await _openUpdate(tester);
    await tester.tap(find.text('Unduh & Pasang'));
    await _frames(tester);

    expect(
      find.text('Gagal mengunduh pembaruan. Periksa koneksi internet Anda.'),
      findsOneWidget,
    );
    expect(find.text('Unduh Ulang'), findsOneWidget);
    expect(find.text('Tutup'), findsOneWidget);
    expect(find.text('Unduh & Pasang'), findsNothing);
  });

  testWidgets('dialog update: release notes panjang tetap rapi dan bisa ditutup', (tester) async {
    final longNotes = List.generate(
      80,
      (i) => 'Baris ${i + 1}: perbaikan stabilitas, performa, dan tampilan aplikasi.',
    ).join('\n');
    final longInfo = AppUpdateInfo(
      tagName: 'v3.0.0',
      version: '3.0.0',
      releaseNotes: longNotes,
      htmlUrl: 'https://example.com/release',
      apkName: 'app-arm64-v8a-release.apk',
      apkDownloadUrl: 'https://example.com/app.apk',
      apkSizeBytes: 1000,
      currentVersion: '1.4.7',
    );

    await _openUpdate(tester, info: longInfo);

    expect(find.text('Catatan Rilis'), findsOneWidget);
    expect(find.text(longNotes), findsOneWidget);
    expect(find.text('Tutup'), findsOneWidget);
    expect(find.text('Unduh & Pasang'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Tutup'));
    await _frames(tester);
    expect(find.text('Pembaruan Tersedia (v3.0.0)'), findsNothing);
  });

  testWidgets('dialog update: back saat download menutup dialog dan membatalkan token', (tester) async {
    final completer = Completer<String>();
    CancelToken? capturedToken;
    AppUpdateService.debugDownloadApkOverride = (
      url,
      fileName, {
      onProgress,
      cancelToken,
    }) {
      capturedToken = cancelToken;
      onProgress?.call(100, 1000);
      cancelToken?.whenCancel.then((_) {
        if (!completer.isCompleted) {
          completer.completeError(
            DioException(
              requestOptions: RequestOptions(path: url),
              type: DioExceptionType.cancel,
            ),
          );
        }
      });
      return completer.future;
    };

    await _openUpdate(tester);
    await tester.tap(find.text('Unduh & Pasang'));
    await _frames(tester);
    expect(find.text('Batal'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.binding.handlePopRoute();
    await _frames(tester);

    expect(capturedToken?.isCancelled, isTrue);
    expect(find.text('Pembaruan Tersedia (v2.0.0)'), findsNothing);
    expect(find.text('Batal'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
