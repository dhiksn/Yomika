import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons, CupertinoPageRoute, CupertinoSwitch;
import 'package:material_ui/material_ui.dart';
import '../../core/storage/local_storage.dart';
import '../../shared/models/content_mode.dart';
import 'sync_settings_screen.dart';
import 'reading_stats_screen.dart';
import 'widgets/ios_settings_widgets.dart';

class ServicesSettingsScreen extends StatefulWidget {
  const ServicesSettingsScreen({super.key});

  @override
  State<ServicesSettingsScreen> createState() => _ServicesSettingsScreenState();
}

class _ServicesSettingsScreenState extends State<ServicesSettingsScreen> {
  String _buildSyncSubtitle() {
    final modeId = LocalStorage.getActiveContentModeId();
    final mode = LocalStorage.getContentModes().firstWhere(
      (m) => m.id == modeId,
      orElse: () => ContentMode.normal,
    );
    final isSync = LocalStorage.isSyncEnabled(modeId: modeId);
    final email = LocalStorage.getSyncEmail(modeId: modeId);
    if (!isSync || email == null) {
      return 'Mode: ${mode.name} • Masuk akun untuk sinkronisasi';
    }
    final List<String> targets = [];
    if (LocalStorage.isSyncFavoritesEnabled(modeId: modeId)) targets.add('Favorit');
    if (LocalStorage.isSyncHistoryEnabled(modeId: modeId)) targets.add('Riwayat');
    final targetsStr = targets.isNotEmpty ? ' (${targets.join(', ')})' : '';
    return 'Mode: ${mode.name} • $email$targetsStr';
  }

  @override
  Widget build(BuildContext context) {
    final isSuggestions = LocalStorage.isSuggestionsEnabled();
    final isRelated = LocalStorage.isRelatedMangaEnabled();
    final isStats = LocalStorage.isReadingStatsEnabled();
    final isReadingTime = LocalStorage.isReadingTimeEstimationEnabled();

    return IosSettingsScaffold(
      title: 'Layanan',
      children: [
        const IosSettingsSectionHeader('Akun & Sinkronisasi'),
        IosSettingsGroup(
          children: [
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.cloud_fill,
                color: Color(0xFF007AFF),
              ),
              title: 'Sinkronisasi',
              subtitle: _buildSyncSubtitle(),
              onTap: () async {
                await Navigator.push(
                  context,
                  CupertinoPageRoute(
                    builder: (_) => const SyncSettingsScreen(),
                  ),
                );
                if (mounted) setState(() {});
              },
            ),
          ],
        ),

        const SizedBox(height: 24),

        const IosSettingsSectionHeader('Saran & Statistik'),
        IosSettingsGroup(
          children: [
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.sparkles,
                color: Color(0xFFFF9500),
              ),
              title: 'Saran bacaan',
              subtitle:
                  'Tampilkan rekomendasi bacaan di halaman penjelajahan',
              value: isSuggestions,
              onChanged: (val) async {
                await LocalStorage.setSuggestionsEnabled(val);
                setState(() {});
              },
            ),
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.square_grid_2x2_fill,
                color: Color(0xFF5856D6),
              ),
              title: 'Manga terkait',
              subtitle: 'Tampilkan judul yang serupa di layar rincian manga',
              value: isRelated,
              onChanged: (val) async {
                await LocalStorage.setRelatedMangaEnabled(val);
                setState(() {});
              },
            ),
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.chart_bar_fill,
                color: Color(0xFF34C759),
              ),
              title: 'Statistik membaca',
              subtitle: isStats
                  ? 'Kumpulkan statistik bab & waktu membaca (Ketuk untuk melihat)'
                  : 'Pelacakan statistik bacaan dinonaktifkan',
              trailing: CupertinoSwitch(
                value: isStats,
                onChanged: (val) async {
                  await LocalStorage.setReadingStatsEnabled(val);
                  setState(() {});
                },
              ),
              onTap: () async {
                await Navigator.push(
                  context,
                  CupertinoPageRoute(
                    builder: (_) => const ReadingStatsScreen(),
                  ),
                );
                if (mounted) setState(() {});
              },
            ),
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.clock_fill,
                color: Color(0xFF30B0C7),
              ),
              title: 'Perkiraan waktu membaca',
              subtitle:
                  'Estimasi durasi waktu yang dibutuhkan untuk menyelesaikan tiap bab',
              value: isReadingTime,
              onChanged: (val) async {
                await LocalStorage.setReadingTimeEstimationEnabled(val);
                setState(() {});
              },
            ),
          ],
        ),
      ],
    );
  }
}
