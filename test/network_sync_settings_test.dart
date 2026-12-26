import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:manga_app/core/storage/local_storage.dart';
import 'package:manga_app/core/theme/glass_theme_bridge.dart';
import 'package:manga_app/features/settings/network_storage_settings_screen.dart';
import 'package:manga_app/features/settings/sync_auth_screen.dart';
import 'package:manga_app/shared/models/content_mode.dart';
import 'package:manga_app/shared/widgets/glass_modal_style.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpFrames(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapAndFlush(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(const Duration(milliseconds: 350));
  });
  await _pumpFrames(tester);
}

Widget _app(Widget home) {
  return GlassTheme(
    data: GlassThemeBridge.standardTheme,
    child: MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: home,
    ),
  );
}

class _PendingHttpOverrides extends HttpOverrides {
  final void Function() onRequest;
  final Completer<HttpClientRequest> requestCompleter =
      Completer<HttpClientRequest>();

  _PendingHttpOverrides(this.onRequest);

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _PendingHttpClient(this);
  }
}

class _PendingHttpClient implements HttpClient {
  final _PendingHttpOverrides _overrides;

  _PendingHttpClient(this._overrides);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    _overrides.onRequest();
    return _overrides.requestCompleter.future;
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late HttpOverrides? previousOverrides;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('network_sync_test_');
    await LocalStorage.init(tempDir.path);
    previousOverrides = HttpOverrides.current;
  });

  tearDown(() async {
    HttpOverrides.global = previousOverrides;
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('DoH kustom: kosong menonaktifkan, URL valid tersimpan', (tester) async {
    await tester.pumpWidget(_app(const NetworkStorageSettingsScreen()));
    await _pumpFrames(tester);

    await tester.tap(find.text('DNS over HTTPS (DoH)'));
    await _pumpFrames(tester);
    expect(find.byType(GlassCompactDialogFrame), findsOneWidget);
    await tester.ensureVisible(find.text('Kustom DoH (URL Sendiri)'));
    await _pumpFrames(tester, frames: 4);
    await tester.tap(find.text('Kustom DoH (URL Sendiri)'));
    await _pumpFrames(tester);
    expect(find.text('Server DoH Kustom'), findsOneWidget);

    await _tapAndFlush(tester, find.text('Simpan'));
    expect(find.text('Server DoH Kustom'), findsNothing);
    expect(LocalStorage.getDohProvider(), 'none');
    expect(LocalStorage.getCustomDohUrl(), '');

    await tester.tap(find.text('DNS over HTTPS (DoH)'));
    await _pumpFrames(tester);
    await tester.ensureVisible(find.text('Kustom DoH (URL Sendiri)'));
    await _pumpFrames(tester, frames: 4);
    await tester.tap(find.text('Kustom DoH (URL Sendiri)'));
    await _pumpFrames(tester);
    await tester.enterText(
      find.descendant(
        of: find.byType(GlassCompactDialogFrame),
        matching: find.byType(TextField),
      ),
      'https://dns.example.test/dns-query',
    );
    await _tapAndFlush(tester, find.text('Simpan'));
    expect(LocalStorage.getDohProvider(), 'custom');
    expect(LocalStorage.getCustomDohUrl(), 'https://dns.example.test/dns-query');
  });

  testWidgets('proxy manual tersimpan dengan host, port, dan protokol', (tester) async {
    await tester.pumpWidget(_app(const NetworkStorageSettingsScreen()));
    await _pumpFrames(tester);

    await tester.tap(find.text('Proxy Manual (HTTP / SOCKS)'));
    await _pumpFrames(tester);
    expect(find.text('Konfigurasi Proxy Manual'), findsOneWidget);

    await tester.tap(find.byType(DropdownButton<String>));
    await _pumpFrames(tester, frames: 6);
    await tester.tap(find.text('SOCKS5').last);
    await _pumpFrames(tester);

    final fields = find.descendant(
      of: find.byType(GlassCompactDialogFrame),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '10.0.0.5');
    await tester.enterText(fields.at(1), '8888');
    await _tapAndFlush(tester, find.text('Simpan'));

    expect(find.text('Konfigurasi Proxy Manual'), findsNothing);
    expect(LocalStorage.isManualProxyEnabled(), isTrue);
    expect(LocalStorage.getManualProxyHost(), '10.0.0.5');
    expect(LocalStorage.getManualProxyPort(), 8888);
    expect(LocalStorage.getManualProxyType(), 'SOCKS5');
  });

  testWidgets('Batal tidak mengubah pengaturan DoH maupun proxy', (tester) async {
    await tester.pumpWidget(_app(const NetworkStorageSettingsScreen()));
    await _pumpFrames(tester);

    await tester.tap(find.text('DNS over HTTPS (DoH)'));
    await _pumpFrames(tester);
    await tester.ensureVisible(find.text('Kustom DoH (URL Sendiri)'));
    await _pumpFrames(tester, frames: 4);
    await tester.tap(find.text('Kustom DoH (URL Sendiri)'));
    await _pumpFrames(tester);
    await tester.enterText(
      find.descendant(
        of: find.byType(GlassCompactDialogFrame),
        matching: find.byType(TextField),
      ),
      'https://tidak-disimpan.test/dns-query',
    );
    await tester.tap(find.text('Batal'));
    await _pumpFrames(tester);
    expect(LocalStorage.getDohProvider(), 'cloudflare');
    expect(LocalStorage.getCustomDohUrl(), '');

    await tester.tap(find.text('Proxy Manual (HTTP / SOCKS)'));
    await _pumpFrames(tester);
    final fields = find.descendant(
      of: find.byType(GlassCompactDialogFrame),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '192.168.1.9');
    await tester.enterText(fields.at(1), '9999');
    await tester.tap(find.text('Batal'));
    await _pumpFrames(tester);
    expect(LocalStorage.isManualProxyEnabled(), isFalse);
    expect(LocalStorage.getManualProxyHost(), '');
    expect(LocalStorage.getManualProxyPort(), 8080);
  });

  testWidgets('dialog alamat server menyimpan preset dan Batal tidak mengubah', (tester) async {
    await tester.pumpWidget(
      _app(const SyncAuthScreen(modeId: ContentMode.defaultNormalId)),
    );
    await _pumpFrames(tester);

    final initialUrl = LocalStorage.getSyncServerUrl(
      modeId: ContentMode.defaultNormalId,
    );
    await tester.tap(find.text('Ganti'));
    await _pumpFrames(tester);
    expect(find.text('Alamat Server Sinkronisasi'), findsOneWidget);

    await tester.tap(find.text('Dhiksn Server'));
    await _pumpFrames(tester);
    final field = tester.widget<TextField>(
      find.descendant(
        of: find.byType(GlassCompactDialogFrame),
        matching: find.byType(TextField),
      ),
    );
    expect(field.controller?.text, 'https://sync.dhiksn.my.id');
    await _tapAndFlush(tester, find.text('Simpan'));
    expect(
      LocalStorage.getSyncServerUrl(modeId: ContentMode.defaultNormalId),
      'https://sync.dhiksn.my.id',
    );
    expect(find.text('Alamat Server Sinkronisasi'), findsNothing);

    await tester.tap(find.text('Ganti'));
    await _pumpFrames(tester);
    await tester.tap(find.text('Server Resmi Kotatsu'));
    await _pumpFrames(tester);
    await tester.tap(find.text('Batal'));
    await _pumpFrames(tester);
    expect(
      LocalStorage.getSyncServerUrl(modeId: ContentMode.defaultNormalId),
      'https://sync.dhiksn.my.id',
    );
    expect(initialUrl, isNot('https://sync.dhiksn.my.id'));
  });

  testWidgets('lupa kata sandi: Kirim disabled saat loading dan tidak dobel', (tester) async {
    await tester.runAsync(() async {
      await LocalStorage.setSyncServerUrl(
        'https://fake.test',
        modeId: ContentMode.defaultNormalId,
      );
    });
    var requests = 0;
    final pendingOverrides = _PendingHttpOverrides(() => requests++);
    HttpOverrides.global = pendingOverrides;

    await tester.pumpWidget(
      _app(const SyncAuthScreen(modeId: ContentMode.defaultNormalId)),
    );
    await _pumpFrames(tester);

    await tester.scrollUntilVisible(
      find.text('Lupa Kata Sandi?'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await _pumpFrames(tester);
    await tester.tap(find.text('Lupa Kata Sandi?'));
    await _pumpFrames(tester);
    expect(find.text('Lupa Kata Sandi'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byType(GlassCompactDialogFrame),
        matching: find.byType(TextField),
      ),
      'user@example.com',
    );
    await tester.tap(find.text('Kirim'));
    await _pumpFrames(tester, frames: 4);

    expect(find.text('Mengirim permintaan...'), findsOneWidget);
    expect(requests, 1);
    var dialog = tester.widget<GlassCompactDialogFrame>(find.byType(GlassCompactDialogFrame));
    expect(
      dialog.actions.firstWhere((a) => a.label == 'Kirim').onPressed,
      isNull,
    );

    await tester.tap(find.text('Kirim'));
    await _pumpFrames(tester, frames: 4);
    expect(requests, 1);
    expect(find.text('Mengirim permintaan...'), findsOneWidget);
    dialog = tester.widget<GlassCompactDialogFrame>(find.byType(GlassCompactDialogFrame));
    expect(
      dialog.actions.firstWhere((a) => a.label == 'Kirim').onPressed,
      isNull,
    );

    await tester.tap(find.text('Tutup'));
    await _pumpFrames(tester);
    expect(find.byType(GlassCompactDialogFrame), findsNothing);

    await tester.runAsync(() async {
      pendingOverrides.requestCompleter.completeError(
        const SocketException('fake network stop'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await _pumpFrames(tester);
  });
}
