import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'core/storage/local_storage.dart';
import 'core/services/tracker_notification_service.dart';
import 'core/navigation/root_navigator.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/glass_theme_bridge.dart';
import 'core/providers/app_providers.dart';
import 'core/network/app_http_overrides.dart';
import 'core/network/parser_channel.dart';
import 'features/security/security_service.dart';
import 'features/security/app_lock_screen.dart';
import 'features/main/main_screen.dart';
import 'features/splash/splash_screen.dart';

export 'core/navigation/root_navigator.dart' show rootNavigatorKey;

const String trackerPeriodicTaskKey = "org.dhiksn.yomika.tracker_periodic_task";

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final trackerEnabled = prefs.getBool('tracker_enabled') ?? true;
      if (!trackerEnabled) {
        return true;
      }
      final found = await TrackerNotificationService.startBackgroundCheck();
      debugPrint('[Workmanager] Background check selesai, update: $found');
      return true;
    } catch (e) {
      debugPrint('[Workmanager] Gagal menjalankan tugas: $e');
      return false;
    }
  });
}

Future<void> _initDeferredServices() async {
  try {
    await ParserChannel.setDohConfig(
      LocalStorage.getDohProvider(),
      customUrl: LocalStorage.getCustomDohUrl(),
    );
  } catch (e) {
    debugPrint('[ParserChannel] setDohConfig gagal: $e');
  }
  try {
    await TrackerNotificationService.initLocalNotifications();
    TrackerNotificationService.initNavigation(rootNavigatorKey);
  } catch (e) {
    debugPrint('[Notifications] Inisialisasi gagal: $e');
  }
  try {
    await Workmanager().initialize(
      callbackDispatcher,
    );
  } catch (e) {
    debugPrint('[Workmanager] Inisialisasi gagal: $e');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LiquidGlassWidgets.initialize();
  PaintingBinding.instance.imageCache.maximumSizeBytes = 150 << 20; // 150 MB
  PaintingBinding.instance.imageCache.maximumSize = 120;
  await LocalStorage.init();
  // Hanya reset sesi reader aktif jika user benar-benar menghapus aplikasi
  // dari Recent Apps (bukan saat masih di background / di-kill OS < 30 menit).
  try {
    const deviceChannel = MethodChannel('org.dhiksn.yomika/device');
    final taskRemoved =
        await deviceChannel.invokeMethod<bool>('consumeTaskRemoved') ?? false;
    if (taskRemoved) {
      await LocalStorage.clearActiveReaderSession();
    }
  } catch (_) {}
  AppHttpOverrides.install();

  // Hide Android system gesture navigation bar while preserving the top status bar
  SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.manual,
    overlays: [SystemUiOverlay.top],
  );
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );

  runApp(
    ProviderScope(
      child: LiquidGlassWidgets.wrap(
        adaptiveQuality: true,
        adaptiveConfig: GlassThemeBridge.adaptiveConfig,
        theme: GlassThemeBridge.standardTheme,
        brightnessResolver: Theme.maybeBrightnessOf,
        child: const YomikaApp(),
      ),
    ),
  );

  // Jalankan inisialisasi non-kritis di belakang layar supaya splash langsung tampil.
  unawaited(_initDeferredServices());
}

class YomikaApp extends ConsumerStatefulWidget {
  const YomikaApp({super.key});

  @override
  ConsumerState<YomikaApp> createState() => _YomikaAppState();
}

class _YomikaAppState extends ConsumerState<YomikaApp> with WidgetsBindingObserver {
  late final Widget _initialHome;
  String _appTitle = 'Yomika';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SecurityService.init();
    _initialHome = (!LocalStorage.isFirstLaunch() &&
            LocalStorage.hasActiveReaderSession())
        ? const MainScreen()
        : const SplashScreen();
    unawaited(_syncAppLabel());
  }

  Future<void> _syncAppLabel() async {
    try {
      const deviceChannel = MethodChannel('org.dhiksn.yomika/device');
      final label = await deviceChannel.invokeMethod<String>('getAppLabel');
      if (mounted && label != null && label.isNotEmpty && label != _appTitle) {
        setState(() => _appTitle = label);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      SecurityService.onAppPaused();
    } else if (state == AppLifecycleState.resumed) {
      SecurityService.onAppResumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeModeStr = ref.watch(appThemeModeProvider);

    ThemeMode themeMode;
    ThemeData? darkTheme;

    switch (themeModeStr) {
      case 'light':
        themeMode = ThemeMode.light;
        break;
      case 'dark':
        themeMode = ThemeMode.dark;
        darkTheme = AppTheme.darkTheme;
        break;
      case 'amoled':
        themeMode = ThemeMode.dark;
        darkTheme = AppTheme.amoledTheme;
        break;
      default:
        themeMode = ThemeMode.system;
        darkTheme = AppTheme.darkTheme;
        break;
    }

    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: _appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: darkTheme ?? AppTheme.darkTheme,
      themeMode: themeMode,
      builder: (context, child) {
        return GlassThemeBridge(
          child: ValueListenableBuilder<bool>(
            valueListenable: SecurityService.isLockedNotifier,
            builder: (context, isLocked, _) {
              return Stack(
                children: [
                  ?child,
                  if (isLocked) const AppLockScreen(),
                ],
              );
            },
          ),
        );
      },
      home: _initialHome,
    );
  }
}
