import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/app_update_service.dart';
import '../../core/storage/local_storage.dart';
import '../../shared/widgets/glass_page_scaffold.dart';
import 'appearance_settings_screen.dart';
import 'sources_settings_screen.dart';
import 'reader_settings_screen.dart';
import 'network_storage_settings_screen.dart';
import 'tracker_settings_screen.dart';
import 'services_settings_screen.dart';
import 'backup_settings_screen.dart';
import 'about_settings_screen.dart';
import 'widgets/ios_settings_widgets.dart' show IosSettingsPageRoute;
import '../security/security_settings_screen.dart';
import '../translator/widgets/glass_translation_settings_sheet.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final GlassLargeTitleController _titleController =
      GlassLargeTitleController();
  String? _versionName;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    final info = await AppUpdateService.getCurrentVersion();
    if (!mounted) return;
    setState(() {
      _versionName = info.versionName;
    });
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final currentTheme = ref.watch(appThemeModeProvider);
    final isAppLock = LocalStorage.isAppLockEnabled();
    final readerOrientation = LocalStorage.getReaderOrientation();
    final isTracker = LocalStorage.isTrackerEnabled();
    final trackerFreq = LocalStorage.getTrackerFrequencyHours();
    final doh = LocalStorage.getDohProvider();
    final isSync = LocalStorage.isSyncEnabled();
    final syncEmail = LocalStorage.getSyncEmail();

    final backgroundColor = theme.scaffoldBackgroundColor;
    final cardColor = isDark
        ? theme.colorScheme.surfaceContainerHigh
        : const Color(0xFFFFFFFF);
    final headerColor = isDark
        ? const Color(0xFF98989D)
        : const Color(0xFF6D6D72);
    final titleColor = isDark
        ? const Color(0xFFF2F2F7)
        : const Color(0xFF000000);
    final subtitleColor = theme.colorScheme.onSurfaceVariant;

    final themeSummary = currentTheme == 'amoled'
        ? 'AMOLED'
        : currentTheme == 'dark'
            ? 'Gelap'
            : currentTheme == 'light'
                ? 'Terang'
                : 'Sistem';

    final orientationSummary = readerOrientation == 'portrait'
        ? 'Potret'
        : readerOrientation == 'landscape'
            ? 'Lanskap'
            : 'Otomatis';

    final syncSummary = isSync && syncEmail != null
        ? 'Sinkronisasi aktif ($syncEmail)'
        : 'Sinkronisasi riwayat, favorit, dan pelacak';

    const toolbarHeight = 48.0;
    final topInset = MediaQuery.paddingOf(context).top;

    return RepaintBoundary(
      child: GlassPageScaffold(
      backgroundColor: backgroundColor,
      extendBody: true,
      appBar: GlassAppBar.pinned(
        centerTitle: true,
        toolbarHeight: toolbarHeight,
        buttonSize: 36.0,
        largeTitleController: _titleController,
        surfaceStyle: GlassAppBarSurfaceStyle.fullBlur,
        automaticSurfaceVisibility: true,
        backdropBlurSigma: 0.0,
        backdropTint: backgroundColor.withValues(
          alpha: isDark ? 0.92 : 0.94,
        ),
        groupBackdrop: false,
        title: Text(
          'Pengaturan',
          style: TextStyle(
            color: titleColor,
            fontSize: 17,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
          ),
        ),
      ),
      body: RepaintBoundary(
        child: CustomScrollView(
        controller: _titleController.scrollController,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(height: topInset + toolbarHeight + 4),
          ),
          GlassLargeTitle(
            text: 'Pengaturan',
            controller: _titleController,
            color: titleColor,
            padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 14),
          ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Umum
                _buildSectionHeader('UMUM', headerColor),
                GlassGroupedSection(
                  surfaceStyle: GlassSurfaceStyle.solid,
                  color: cardColor,
                  dividerIndent: 60,
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _buildSettingsTile(
                      context: context,
                      icon: CupertinoIcons.paintbrush_fill,
                      iconBgColor: const Color(0xFF5856D6),
                      title: 'Tampilan',
                      subtitle: 'Tema: $themeSummary',
                      titleColor: titleColor,
                      subtitleColor: subtitleColor,
                      destination: const AppearanceSettingsScreen(),
                    ),
                    _buildSettingsTile(
                      context: context,
                      icon: CupertinoIcons.shield_lefthalf_fill,
                      iconBgColor: const Color(0xFF007AFF),
                      title: 'Keamanan dan privasi',
                      subtitle: isAppLock
                          ? 'Kunci aplikasi: Aktif (Sidik Jari / PIN)'
                          : 'Kunci aplikasi: Nonaktif',
                      titleColor: titleColor,
                      subtitleColor: subtitleColor,
                      destination: const SecuritySettingsScreen(),
                    ),
                  ],
                ),

                const SizedBox(height: 24),

                // 2. Sumber & Pembaca
                _buildSectionHeader('SUMBER & PEMBACA', headerColor),
                GlassGroupedSection(
                  surfaceStyle: GlassSurfaceStyle.solid,
                  color: cardColor,
                  dividerIndent: 60,
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _buildSettingsTile(
                      context: context,
                      icon: CupertinoIcons.globe,
                      iconBgColor: const Color(0xFF32ADE6),
                      title: 'Sumber manga',
                      subtitle: 'Kelola sumber, pin, dan penanganan tautan web',
                      titleColor: titleColor,
                      subtitleColor: subtitleColor,
                      destination: const SourcesSettingsScreen(),
                    ),
                    _buildSettingsTile(
                      context: context,
                      icon: CupertinoIcons.book_fill,
                      iconBgColor: const Color(0xFFFF9500),
                      title: 'Pengaturan pembaca',
                      subtitle:
                          'Orientasi: $orientationSummary • Cegah layar mati',
                      titleColor: titleColor,
                      subtitleColor: subtitleColor,
                      destination: const ReaderSettingsScreen(),
                    ),
                    _buildSettingsTile(
                      context: context,
                      icon: Icons.translate_rounded,
                      iconBgColor: const Color(0xFFAF52DE),
                      title: 'Manga Auto Translator',
                      subtitle: LocalStorage.isAutoTranslateEnabled()
                          ? 'Aktif (${LocalStorage.getTranslatorSourceLang().toUpperCase()} → ${LocalStorage.getTranslatorTargetLang().toUpperCase()}) • Model Offline'
                          : 'Penerjemah balon manga otomatis via Google ML Kit',
                      titleColor: titleColor,
                      subtitleColor: subtitleColor,
                      onTapCustom: () =>
                          showGlassTranslationSettingsSheet(context),
                    ),
                  ],
                ),

                const SizedBox(height: 24),

                // 3. Data & Jaringan
                _buildSectionHeader('DATA & JARINGAN', headerColor),
                GlassGroupedSection(
                  surfaceStyle: GlassSurfaceStyle.solid,
                  color: cardColor,
                  dividerIndent: 60,
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _buildSettingsTile(
                      context: context,
                      icon: Icons.storage_rounded,
                      iconBgColor: const Color(0xFF30B0C7),
                      title: 'Penyimpanan dan jaringan',
                      subtitle:
                          'Pembersihan data • DoH: ${doh != 'none' ? doh.toUpperCase() : 'Nonaktif'}',
                      titleColor: titleColor,
                      subtitleColor: subtitleColor,
                      destination: const NetworkStorageSettingsScreen(),
                    ),
                    _buildSettingsTile(
                      context: context,
                      icon: CupertinoIcons.arrow_2_circlepath,
                      iconBgColor: const Color(0xFF34C759),
                      title: 'Periksa bab baru',
                      subtitle: isTracker
                          ? 'Aktif (tiap $trackerFreq jam) • Notifikasi'
                          : 'Nonaktif',
                      titleColor: titleColor,
                      subtitleColor: subtitleColor,
                      destination: const TrackerSettingsScreen(),
                    ),
                    _buildSettingsTile(
                      context: context,
                      icon: CupertinoIcons.cloud_fill,
                      iconBgColor: const Color(0xFF007AFF),
                      title: 'Layanan',
                      subtitle: syncSummary,
                      titleColor: titleColor,
                      subtitleColor: subtitleColor,
                      destination: const ServicesSettingsScreen(),
                    ),
                    _buildSettingsTile(
                      context: context,
                      icon: Icons.settings_backup_restore_rounded,
                      iconBgColor: const Color(0xFF5E5CE6),
                      title: 'Pencadangan dan pemulihan',
                      subtitle:
                          'Ekspor / impor data favorit, riwayat, dan kategori',
                      titleColor: titleColor,
                      subtitleColor: subtitleColor,
                      destination: const BackupSettingsScreen(),
                    ),
                  ],
                ),

                const SizedBox(height: 24),

                // 4. Aplikasi
                _buildSectionHeader('APLIKASI', headerColor),
                GlassGroupedSection(
                  surfaceStyle: GlassSurfaceStyle.solid,
                  color: cardColor,
                  dividerIndent: 60,
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _buildSettingsTile(
                      context: context,
                      icon: CupertinoIcons.info_circle_fill,
                      iconBgColor: const Color(0xFF8E8E93),
                      title: 'Tentang',
                      subtitle: _versionName != null
                          ? 'Versi $_versionName • Cek pembaruan'
                          : 'Cek pembaruan',
                      titleColor: titleColor,
                      subtitleColor: subtitleColor,
                      destination: const AboutSettingsScreen(),
                    ),
                  ],
                ),

                SizedBox(height: MediaQuery.paddingOf(context).bottom + 32),
              ],
            ),
          ),
        ],
      ),
      ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, Color color) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(32, 0, 20, 7),
      child: Text(
        title,
        style: TextStyle(
          color: color,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _buildSettingsTile({
    required BuildContext context,
    required IconData icon,
    required Color iconBgColor,
    required String title,
    required String subtitle,
    required Color titleColor,
    required Color subtitleColor,
    Widget? destination,
    VoidCallback? onTapCustom,
  }) {
    return GlassListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      leading: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: iconBgColor,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          icon,
          color: Colors.white,
          size: 18,
        ),
      ),
      title: Text(title),
      titleStyle: TextStyle(
        color: titleColor,
        fontSize: 15.5,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.2,
      ),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitleStyle: TextStyle(
        color: subtitleColor,
        fontSize: 12.5,
        height: 1.25,
      ),
      trailing: GlassListTile.chevron,
      onTap: () {
        if (onTapCustom != null) {
          onTapCustom();
        } else if (destination != null) {
          Navigator.push(
            context,
            IosSettingsPageRoute(builder: (_) => destination),
          );
        }
      },
    );
  }
}
