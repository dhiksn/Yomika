import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import '../../core/services/tracker_notification_service.dart';
import '../../core/storage/local_storage.dart';
import '../../shared/widgets/glass_modal_style.dart';
import '../feed/feed_provider.dart';
import 'widgets/ios_settings_widgets.dart';

class TrackerSettingsScreen extends StatefulWidget {
  const TrackerSettingsScreen({super.key});

  @override
  State<TrackerSettingsScreen> createState() => _TrackerSettingsScreenState();
}

class _TrackerSettingsScreenState extends State<TrackerSettingsScreen>
    with WidgetsBindingObserver {
  bool _areNotificationsEnabled = true;
  bool _isIgnoringBatteryOptimizations = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissions();
    }
  }

  Future<void> _checkPermissions() async {
    final notifEnabled = await TrackerNotificationService.hasPermission();
    final batteryIgnored = await TrackerNotificationService.isIgnoringBatteryOptimizations();
    if (mounted) {
      setState(() {
        _areNotificationsEnabled = notifEnabled;
        _isIgnoringBatteryOptimizations = batteryIgnored;
      });
    }
  }
  void _showFrequencyDialog() {
    final current = LocalStorage.getTrackerFrequencyHours();
    final options = [
      {'hours': 1, 'label': 'Setiap 1 jam', 'desc': 'Pengecekan sangat cepat (disarankan)'},
      {'hours': 2, 'label': 'Setiap 2 jam', 'desc': 'Pengecekan berkala'},
      {'hours': 6, 'label': 'Setiap 6 jam', 'desc': 'Hemat baterai'},
      {'hours': 12, 'label': 'Setiap 12 jam (2x sehari)', 'desc': 'Pagi dan malam'},
      {'hours': 24, 'label': 'Setiap 24 jam (1x sehari)', 'desc': 'Hanya sekali sehari'},
    ];

    showGlassCompactDialog<void>(
      context: context,
      barrierDismissible: true,
      content: Builder(
        builder: (dialogCtx) {
          final theme = Theme.of(dialogCtx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Frekuensi Pengecekan Bab',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              ...options.map((opt) {
                final isSelected = current == opt['hours'];
                return ListTile(
                  dense: true,
                  visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  minVerticalPadding: 2,
                  title: Text(
                    opt['label'] as String,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(
                    opt['desc'] as String,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: isSelected
                      ? Icon(
                          Icons.check_circle_rounded,
                          color: theme.colorScheme.primary,
                          size: 18,
                        )
                      : null,
                  onTap: () async {
                    await LocalStorage.setTrackerFrequencyHours(opt['hours'] as int);
                    await FeedUpdateNotifier.syncTrackedMangaConfig();
                    if (!dialogCtx.mounted) return;
                    Navigator.pop(dialogCtx);
                    setState(() {});
                  },
                );
              }),
            ],
          );
        },
      ),
      actions: [
        GlassCompactDialogAction(
          label: 'Tutup',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isTrackerEnabled = LocalStorage.isTrackerEnabled();
    final frequencyHours = LocalStorage.getTrackerFrequencyHours();
    final isWifiOnly = LocalStorage.isTrackerWifiOnly();

    return IosSettingsScaffold(
      title: 'Periksa Bab Baru',
      children: [
        const IosSettingsSectionHeader('Otomatisasi Pelacak (Tracker)'),
        IosSettingsGroup(
          children: [
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.arrow_2_circlepath,
                color: Color(0xFF34C759),
              ),
              title: 'Sakelar Pelacak Background',
              subtitle:
                  'Otomatis periksa rilis bab baru untuk seluruh komik di Favorit',
              value: isTrackerEnabled,
              onChanged: (val) async {
                await LocalStorage.setTrackerEnabled(val);
                await FeedUpdateNotifier.syncTrackedMangaConfig();
                setState(() {});
              },
            ),
            IosSettingsTile(
              enabled: isTrackerEnabled,
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.timer,
                color: Color(0xFFFF9500),
              ),
              title: 'Frekuensi Pengecekan',
              subtitle: frequencyHours == 1
                  ? 'Setiap 1 jam'
                  : frequencyHours == 2
                      ? 'Setiap 2 jam'
                      : frequencyHours == 6
                          ? 'Setiap 6 jam'
                          : frequencyHours == 12
                              ? 'Setiap 12 jam (2x sehari)'
                              : 'Setiap 24 jam (1x sehari)',
              onTap: isTrackerEnabled ? _showFrequencyDialog : null,
            ),
          ],
        ),

        const SizedBox(height: 24),

        const IosSettingsSectionHeader('Notifikasi & Jaringan'),
        IosSettingsGroup(
          children: [
            IosSettingsTile(
              enabled: isTrackerEnabled,
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.bell_fill,
                color: Color(0xFFFF3B30),
              ),
              title: 'Pengaturan notifikasi',
              subtitle: _areNotificationsEnabled
                  ? 'Anda akan menerima notifikasi tentang pembaruan manga yang Anda baca'
                  : 'Anda tidak akan menerima notifikasi tetapi bab baru akan disorot dalam daftar',
              onTap: isTrackerEnabled
                  ? () async {
                      await TrackerNotificationService
                          .openNotificationSettings();
                      _checkPermissions();
                    }
                  : null,
            ),
            IosSettingsTile(
              enabled: isTrackerEnabled,
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.battery_charging,
                color: Color(0xFF30B0C7),
              ),
              title: 'Pengoptimalan Baterai',
              subtitle: _isIgnoringBatteryOptimizations
                  ? 'Tanpa batasan — Yomika dapat memeriksa bab baru otomatis meski aplikasi ditutup'
                  : 'Dibatasi sistem — Ketuk untuk izinkan aktivitas latar belakang agar pembaruan tidak terbunuh',
              trailing: _isIgnoringBatteryOptimizations
                  ? Icon(
                      Icons.check_circle_rounded,
                      color: theme.colorScheme.primary,
                      size: 20,
                    )
                  : Icon(
                      Icons.warning_amber_rounded,
                      color: theme.colorScheme.error,
                      size: 20,
                    ),
              onTap: isTrackerEnabled
                  ? () async {
                      await TrackerNotificationService
                          .requestIgnoreBatteryOptimizations();
                      await _checkPermissions();
                    }
                  : null,
            ),
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.wifi,
                color: Color(0xFF007AFF),
              ),
              title: 'Hanya Menggunakan Wi-Fi',
              subtitle:
                  'Jangan gunakan kuota data seluler untuk pemeriksaan berkala',
              value: isWifiOnly,
              onChanged: isTrackerEnabled
                  ? (val) async {
                      await LocalStorage.setTrackerWifiOnly(val);
                      await FeedUpdateNotifier.syncTrackedMangaConfig();
                      setState(() {});
                    }
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}
