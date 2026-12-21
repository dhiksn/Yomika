import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../shared/widgets/predictive_back_bottom_sheet.dart';
import '../../../shared/widgets/reader_mode_icons.dart';
import '../../translator/widgets/translation_settings_sheet.dart';
import '../models/reader_mode.dart';
import '../providers/reader_providers.dart';

/// M3 Expressive Reader Settings Bottom Sheet.
class ReaderSettingsSheet extends ConsumerWidget {
  final ReaderMode currentMode;
  final String source;
  final String activeCdn;
  final int activeShinigamiServer;
  final String activeKomikuServer;
  final ValueChanged<ReaderMode> onModeChanged;
  final ValueChanged<bool> onImmersiveChanged;
  final ValueChanged<bool> onKeepScreenOnChanged;
  final ValueChanged<String> onSoftkomikCdnChanged;
  final ValueChanged<int> onShinigamiServerChanged;
  final ValueChanged<String> onKomikuServerChanged;

  const ReaderSettingsSheet({
    super.key,
    required this.currentMode,
    required this.source,
    required this.activeCdn,
    required this.activeShinigamiServer,
    required this.activeKomikuServer,
    required this.onModeChanged,
    required this.onImmersiveChanged,
    required this.onKeepScreenOnChanged,
    required this.onSoftkomikCdnChanged,
    required this.onShinigamiServerChanged,
    required this.onKomikuServerChanged,
  });

  static Future<void> show(
    BuildContext context, {
    required ReaderMode currentMode,
    required String source,
    required String activeCdn,
    required int activeShinigamiServer,
    required String activeKomikuServer,
    required ValueChanged<ReaderMode> onModeChanged,
    required ValueChanged<bool> onImmersiveChanged,
    required ValueChanged<bool> onKeepScreenOnChanged,
    required ValueChanged<String> onSoftkomikCdnChanged,
    required ValueChanged<int> onShinigamiServerChanged,
    required ValueChanged<String> onKomikuServerChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ReaderSettingsSheet(
        currentMode: currentMode,
        source: source,
        activeCdn: activeCdn,
        activeShinigamiServer: activeShinigamiServer,
        activeKomikuServer: activeKomikuServer,
        onModeChanged: onModeChanged,
        onImmersiveChanged: onImmersiveChanged,
        onKeepScreenOnChanged: onKeepScreenOnChanged,
        onSoftkomikCdnChanged: onSoftkomikCdnChanged,
        onShinigamiServerChanged: onShinigamiServerChanged,
        onKomikuServerChanged: onKomikuServerChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final settings = ref.watch(readerSettingsProvider);
    final notifier = ref.read(readerSettingsProvider.notifier);
    final srcLower = source.trim().toLowerCase();

    final maxHeight = MediaQuery.sizeOf(context).height * 0.5;

    return PredictiveBackBottomSheet(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Material(
          color: const Color(0xFF15181F),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const Text(
                        'Pengaturan Reader',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [

                // Reading Mode & Direction
                Text(
                  'Mode & Arah Baca',
                  style: TextStyle(
                    color: theme.colorScheme.primary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  childAspectRatio: 2.6,
                  children: ReaderMode.values.map((mode) {
                    final selected = mode == currentMode;
                    return Material(
                      color: selected
                          ? theme.colorScheme.primaryContainer
                          : const Color(0xFF1F232C),
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          onModeChanged(mode);
                          Navigator.pop(context);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              ReaderModeIcon(
                                kind: mode.iconKind,
                                size: 20,
                                color: selected
                                    ? theme.colorScheme.onPrimaryContainer
                                    : Colors.white70,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  mode.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: selected
                                        ? theme.colorScheme.onPrimaryContainer
                                        : Colors.white,
                                    fontSize: 13,
                                    fontWeight: selected
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                // Source-specific CDN/Server selectors
                if (srcLower == 'softkomik') ...[
                  const SizedBox(height: 16),
                  Text(
                    'Server CDN Softkomik',
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'cdn1', label: Text('CDN 1')),
                        ButtonSegment(value: 'cdn2', label: Text('CDN 2')),
                        ButtonSegment(value: 'cdn3', label: Text('CDN 3')),
                      ],
                      selected: {activeCdn},
                      onSelectionChanged: (v) {
                        onSoftkomikCdnChanged(v.first);
                        Navigator.pop(context);
                      },
                    ),
                  ),
                ] else if (srcLower == 'shinigami') ...[
                  const SizedBox(height: 16),
                  Text(
                    'Server Gambar Shinigami',
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 1, label: Text('Server 1')),
                        ButtonSegment(value: 2, label: Text('Server 2')),
                      ],
                      selected: {activeShinigamiServer},
                      onSelectionChanged: (v) {
                        onShinigamiServerChanged(v.first);
                        Navigator.pop(context);
                      },
                    ),
                  ),
                ] else if (srcLower == 'komiku') ...[
                  const SizedBox(height: 16),
                  Text(
                    'Server Gambar Komiku',
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: 'origin',
                          label: Text(
                            'Utama',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ButtonSegment(
                          value: 's1',
                          label: Text(
                            'Cadangan 1',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ButtonSegment(
                          value: 's2',
                          label: Text(
                            'Super Kencang',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      selected: {
                        const {'origin', 's1', 's2'}.contains(activeKomikuServer)
                            ? activeKomikuServer
                            : 'origin',
                      },
                      onSelectionChanged: (v) {
                        onKomikuServerChanged(v.first);
                        Navigator.pop(context);
                      },
                    ),
                  ),
                ],

                const SizedBox(height: 8),
                const Divider(color: Colors.white12),

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Mode Immersive',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Sembunyikan status bar dan navigation bar',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  value: settings.immersiveMode,
                  onChanged: (v) {
                    notifier.setImmersiveMode(v);
                    onImmersiveChanged(v);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Layar Tetap Menyala',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Cegah layar mati otomatis saat membaca',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  value: settings.keepScreenOn,
                  onChanged: (v) {
                    notifier.setKeepScreenOn(v);
                    onKeepScreenOnChanged(v);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Navigasi Ketukan (Tap Zones)',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Ketuk kiri/kanan untuk pindah halaman, tengah untuk menu',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  value: settings.tapNavigationEnabled,
                  onChanged: notifier.setTapNavigationEnabled,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Toast Transisi Bab',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Tampilkan notifikasi singkat saat pindah bab',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  value: settings.chapterToastEnabled,
                  onChanged: notifier.setChapterToastEnabled,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Tarik untuk Pindah Bab',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Tarik dari ujung atas/bawah untuk bab sebelum/berikutnya',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  value: settings.pullGestureEnabled,
                  onChanged: notifier.setPullGestureEnabled,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.translate_rounded, color: Colors.white70),
                  title: const Text(
                    'Manga Image Translator',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Atur terjemahan gambar halaman',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                  onTap: () {
                    Navigator.pop(context);
                    TranslationSettingsSheet.show(context);
                  },
                ),
              ],
            ),
          ),
        ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
