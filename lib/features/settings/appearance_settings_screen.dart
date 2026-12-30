import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/glass_effects_provider.dart';
import '../../core/storage/local_storage.dart';
import '../../shared/widgets/glass_modal_style.dart';
import 'widgets/ios_settings_widgets.dart';

class AppearanceSettingsScreen extends ConsumerStatefulWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  ConsumerState<AppearanceSettingsScreen> createState() => _AppearanceSettingsScreenState();
}

class _AppearanceSettingsScreenState extends ConsumerState<AppearanceSettingsScreen> {
  void _showThemeDialog() {
    final currentTheme = ref.read(appThemeModeProvider);
    final themeOptions = [
      {'label': 'Ikuti Sistem', 'value': 'system', 'desc': 'Mengikuti tema perangkat Android Anda'},
      {'label': 'Mode Terang (Light)', 'value': 'light', 'desc': 'Tema terang yang bersih dan cerah'},
      {'label': 'Mode Gelap (Dark)', 'value': 'dark', 'desc': 'Mengurangi ketegangan mata di malam hari'},
      {'label': 'AMOLED (Pure Black)', 'value': 'amoled', 'desc': 'Latar belakang hitam murni hemat daya'},
    ];

    showGlassCompactDialog<void>(
      context: context,
      barrierDismissible: true,
      title: 'Tema Aplikasi',
      content: Builder(
        builder: (dialogCtx) {
          final theme = Theme.of(dialogCtx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: themeOptions.map((opt) {
              final isSelected = currentTheme == opt['value'];
              return ListTile(
                dense: true,
                visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 1),
                title: Text(
                  opt['label']!,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    color: isSelected ? theme.colorScheme.primary : theme.colorScheme.onSurface,
                  ),
                ),
                subtitle: Text(
                  opt['desc']!,
                  style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                ),
                trailing: isSelected ? Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary, size: 20) : null,
                onTap: () {
                  ref.read(appThemeModeProvider.notifier).setTheme(opt['value']!);
                  Navigator.pop(dialogCtx);
                  setState(() {});
                },
              );
            }).toList(),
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

  void _showPinDialog() {
    final pinController = TextEditingController();
    final currentPin = LocalStorage.getAppLockPin();
    BuildContext? dialogContext;

    showGlassCompactDialog<void>(
      context: context,
      barrierDismissible: true,
      title: currentPin == null ? 'Buat PIN Kunci Aplikasi' : 'Ubah PIN Kunci Aplikasi',
      content: Builder(
        builder: (dialogCtx) {
          dialogContext = dialogCtx;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Masukkan 4 digit PIN keamanan:',
                style: TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pinController,
                keyboardType: TextInputType.number,
                maxLength: 4,
                obscureText: true,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, letterSpacing: 10, fontWeight: FontWeight.bold),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: 10),
                  counterText: '',
                  hintText: '••••',
                ),
              ),
            ],
          );
        },
      ),
      actions: [
        GlassCompactDialogAction(
          label: 'Batal',
          onPressed: () {
            final ctx = dialogContext;
            if (ctx != null && ctx.mounted) Navigator.pop(ctx);
          },
        ),
        GlassCompactDialogAction(
          label: 'Simpan',
          isPrimary: true,
          onPressed: () async {
            final pin = pinController.text.trim();
            if (pin.length == 4) {
              await LocalStorage.setAppLockPin(pin);
              final ctx = dialogContext;
              if (ctx == null || !ctx.mounted) return;
              Navigator.pop(ctx);
              setState(() {});
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(behavior: SnackBarBehavior.floating, margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16), content: Text('PIN Kunci Aplikasi berhasil diperbarui')),
              );
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(behavior: SnackBarBehavior.floating, margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16), content: Text('PIN harus 4 digit angka')),
              );
            }
          },
        ),
      ],
    );
  }

  void _showChapterSortDialog() {
    final currentSort = LocalStorage.getChapterSortAscending();
    final sortOptions = [
      {
        'label': 'Terbaru ke Terlama (Menurun)',
        'value': false,
        'desc': 'Bab terbaru berada di posisi paling atas (default)',
      },
      {
        'label': 'Terlama ke Terbaru (Menaik)',
        'value': true,
        'desc': 'Bab paling awal / chapter 1 berada di posisi paling atas',
      },
    ];

    showGlassCompactDialog<void>(
      context: context,
      barrierDismissible: true,
      title: 'Urutan Bab Default',
      content: Builder(
        builder: (dialogCtx) {
          final theme = Theme.of(dialogCtx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: sortOptions.map((opt) {
              final isSelected = currentSort == opt['value'];
              return ListTile(
                dense: true,
                visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                title: Text(
                  opt['label']! as String,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    color: isSelected ? theme.colorScheme.primary : theme.colorScheme.onSurface,
                  ),
                ),
                subtitle: Text(
                  opt['desc']! as String,
                  style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                ),
                trailing: isSelected ? Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary, size: 20) : null,
                onTap: () async {
                  await LocalStorage.setChapterSortAscending(opt['value']! as bool);
                  if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                  if (mounted) setState(() {});
                },
              );
            }).toList(),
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

  void _showEndBannerFontDialog() {
    final current = LocalStorage.getEndBannerFontStyle();
    final options = [
      {
        'value': 'regular',
        'label': 'Anime Ace Regular',
        'desc': 'Tegas dan bersih',
        'weight': FontWeight.w400,
        'style': FontStyle.normal,
      },
      {
        'value': 'bold',
        'label': 'Anime Ace Bold',
        'desc': 'Tebal dan seimbang (default)',
        'weight': FontWeight.w700,
        'style': FontStyle.normal,
      },
      {
        'value': 'italic',
        'label': 'Anime Ace Italic',
        'desc': 'Miring bergaya komik/manga',
        'weight': FontWeight.w400,
        'style': FontStyle.italic,
      },
    ];

    showGlassCompactDialog<void>(
      context: context,
      barrierDismissible: true,
      title: 'Font Teks END',
      content: Builder(
        builder: (dialogCtx) {
          final theme = Theme.of(dialogCtx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: options.map((opt) {
              final val = opt['value'] as String;
              final isSelected = current == val;
              return ListTile(
                dense: true,
                visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        opt['label'] as String,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                          color: isSelected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    Text(
                      'END',
                      style: TextStyle(
                        fontFamily: 'AnimeAce',
                        fontSize: 15,
                        fontWeight: opt['weight'] as FontWeight,
                        fontStyle: opt['style'] as FontStyle,
                        color: isSelected
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  opt['desc'] as String,
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                trailing: isSelected
                    ? Icon(
                        Icons.check_circle_rounded,
                        color: theme.colorScheme.primary,
                        size: 20,
                      )
                    : null,
                onTap: () async {
                  await LocalStorage.setEndBannerFontStyle(val);
                  if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                  if (mounted) setState(() {});
                },
              );
            }).toList(),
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
    final currentTheme = ref.watch(appThemeModeProvider);
    final reduceGlass = ref.watch(glassEffectsProvider);
    final navbarBlur = ref.watch(navbarGlassBlurProvider);
    final isFloatingNav = LocalStorage.isFloatingNavEnabled();
    final isShowLabels = LocalStorage.isShowNavLabels();
    final isAppLock = LocalStorage.isAppLockEnabled();
    final isSortAscending = LocalStorage.getChapterSortAscending();
    final endFontStyle = LocalStorage.getEndBannerFontStyle();

    return IosSettingsScaffold(
      title: 'Tampilan',
      children: [
        const IosSettingsSectionHeader('Tema & Warna'),
        IosSettingsGroup(
          children: [
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.paintbrush_fill,
                color: Color(0xFF5856D6),
              ),
              title: 'Tema Gelap / Terang',
              subtitle: currentTheme == 'amoled'
                  ? 'AMOLED (Pure Black)'
                  : currentTheme == 'dark'
                      ? 'Mode Gelap'
                      : currentTheme == 'light'
                          ? 'Mode Terang'
                          : 'Mengikuti Sistem',
              onTap: _showThemeDialog,
            ),
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.sparkles,
                color: Color(0xFF32ADE6),
              ),
              title: 'Kurangi efek kaca',
              subtitle:
                  'Gunakan kualitas kaca minimal tanpa shader untuk menghemat GPU',
              value: reduceGlass,
              onChanged: (val) async {
                await ref.read(glassEffectsProvider.notifier).setReduced(val);
              },
            ),
          ],
        ),

        const SizedBox(height: 24),

        const IosSettingsSectionHeader('Detail Manga & Reader'),
        IosSettingsGroup(
          children: [
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: Icons.sort_rounded,
                color: Color(0xFFFF9500),
              ),
              title: 'Urutan Bab Default',
              subtitle: isSortAscending
                  ? 'Terlama ke Terbaru (Menaik)'
                  : 'Terbaru ke Terlama (Menurun)',
              onTap: _showChapterSortDialog,
            ),
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: Icons.text_fields_rounded,
                color: Color(0xFFAF52DE),
              ),
              title: 'Font Teks END',
              subtitle: endFontStyle == 'italic'
                  ? 'Anime Ace Italic'
                  : endFontStyle == 'regular'
                      ? 'Anime Ace Regular'
                      : 'Anime Ace Bold',
              onTap: _showEndBannerFontDialog,
            ),
          ],
        ),

        const SizedBox(height: 24),

        const IosSettingsSectionHeader('Bagian Layar Utama'),
        IosSettingsGroup(
          children: [
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.compass_fill,
                color: Color(0xFF007AFF),
              ),
              title: 'Bilah Navigasi Mengambang',
              subtitle:
                  'Tampilkan navbar bergaya kapsul melayang (Floating Navbar)',
              value: isFloatingNav,
              onChanged: (val) async {
                await LocalStorage.setFloatingNavEnabled(val);
                setState(() {});
              },
            ),
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.drop_fill,
                color: Color(0xFF5AC8FA),
              ),
              title: 'Efek Blur Kaca di Navbar',
              subtitle: navbarBlur
                  ? 'Aktif (Liquid Glass dengan blur, bisa lebih berat saat scroll)'
                  : 'Nonaktif (Transparan ringan tanpa blur, lebih smooth)',
              value: navbarBlur,
              onChanged: (val) async {
                await ref.read(navbarGlassBlurProvider.notifier).setEnabled(val);
              },
            ),
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.tag_fill,
                color: Color(0xFF34C759),
              ),
              title: 'Tampilkan Label di Navbar',
              subtitle: 'Menampilkan teks judul di bawah ikon navbar',
              value: isShowLabels,
              onChanged: (val) async {
                await LocalStorage.setShowNavLabels(val);
                setState(() {});
              },
            ),
          ],
        ),

        const SizedBox(height: 24),

        const IosSettingsSectionHeader('Privasi & Kunci Aplikasi'),
        IosSettingsGroup(
          children: [
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.lock_fill,
                color: Color(0xFF8E8E93),
              ),
              title: 'Kunci Aplikasi (PIN Lock)',
              subtitle: isAppLock
                  ? 'Aplikasi diproteksi dengan 4-digit PIN'
                  : 'Buka aplikasi tanpa kode keamanan',
              value: isAppLock,
              onChanged: (val) async {
                if (val) {
                  _showPinDialog();
                } else {
                  await LocalStorage.setAppLockPin(null);
                  setState(() {});
                }
              },
            ),
            if (isAppLock)
              IosSettingsTile(
                leading: const IosSettingsIconBadge(
                  icon: CupertinoIcons.pencil,
                  color: Color(0xFF5E5CE6),
                ),
                title: 'Ubah PIN Keamanan',
                subtitle: 'Ganti 4-digit PIN yang tersimpan',
                onTap: _showPinDialog,
              ),
          ],
        ),
      ],
    );
  }
}
