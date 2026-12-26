import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import '../../core/storage/local_storage.dart';
import '../../shared/widgets/glass_modal_style.dart';
import 'widgets/ios_settings_widgets.dart';

class ReaderSettingsScreen extends StatefulWidget {
  const ReaderSettingsScreen({super.key});

  @override
  State<ReaderSettingsScreen> createState() => _ReaderSettingsScreenState();
}

class _ReaderSettingsScreenState extends State<ReaderSettingsScreen> {
  void _showChoiceDialog({
    required String title,
    required List<Map<String, dynamic>> options,
    required dynamic currentValue,
    required Future<void> Function(dynamic value) onSelected,
  }) {
    showGlassCompactDialog<void>(
      context: context,
      barrierDismissible: true,
      title: title,
      content: Builder(
        builder: (dialogCtx) {
          final theme = Theme.of(dialogCtx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: options.map((opt) {
              final isSelected = currentValue == opt['value'];
              final desc = opt['desc'] as String?;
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
                subtitle: desc != null
                    ? Text(
                        desc,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    : null,
                trailing: isSelected
                    ? Icon(
                        Icons.check_circle_rounded,
                        color: theme.colorScheme.primary,
                        size: 18,
                      )
                    : null,
                onTap: () async {
                  await onSelected(opt['value']);
                  if (!dialogCtx.mounted) return;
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

  void _showOrientationDialog() {
    _showChoiceDialog(
      title: 'Orientasi Layar Pembaca',
      currentValue: LocalStorage.getReaderOrientation(),
      options: const [
        {'label': 'Otomatis (Ikuti Sistem)', 'value': 'system', 'desc': 'Mengikuti sensor rotasi perangkat'},
        {'label': 'Terkunci Potret (Portrait)', 'value': 'portrait', 'desc': 'Selalu tegak lurus, nyaman untuk satu tangan'},
        {'label': 'Terkunci Lanskap (Landscape)', 'value': 'landscape', 'desc': 'Layar lebar, ideal untuk double-page spread'},
      ],
      onSelected: (value) => LocalStorage.setReaderOrientation(value as String),
    );
  }

  void _showCdnDialog() {
    _showChoiceDialog(
      title: 'Server CDN Gambar Softkomik',
      currentValue: LocalStorage.getReaderCdn(),
      options: const [
        {'label': 'CDN1', 'value': 'cdn1'},
        {'label': 'CDN2', 'value': 'cdn2'},
        {'label': 'CDN3', 'value': 'cdn3'},
      ],
      onSelected: (value) => LocalStorage.setReaderCdn(value as String),
    );
  }

  void _showShinigamiServerDialog() {
    _showChoiceDialog(
      title: 'Default Server Shinigami',
      currentValue: LocalStorage.getShinigamiServer(),
      options: const [
        {'label': 'Server 1 (storage.shngm.id)', 'value': 1},
        {'label': 'Server 2 (delivery.shngm.id)', 'value': 2},
        {'label': 'Server 3 (mirror1.shngm.id)', 'value': 3},
        {'label': 'Server 4 (mirror2.shngm.id)', 'value': 4},
      ],
      onSelected: (value) => LocalStorage.setShinigamiServer(value as int),
    );
  }

  void _showKomikuServerDialog() {
    _showChoiceDialog(
      title: 'Default Server Komiku',
      currentValue: LocalStorage.getKomikuServer(),
      options: const [
        {'label': 'Utama (img.komiku.org)', 'value': 'origin'},
        {'label': 'Cadangan 1 (image1.komiku.to)', 'value': 's1'},
        {'label': 'Super Kencang 1 (image2.komiku.to)', 'value': 's2'},
      ],
      onSelected: (value) => LocalStorage.setKomikuServer(value as String),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentOrientation = LocalStorage.getReaderOrientation();
    final isKeepScreenOn = LocalStorage.isKeepScreenOn();
    final currentCdn = LocalStorage.getReaderCdn();
    final currentShinigamiServer = LocalStorage.getShinigamiServer();
    final currentKomikuServer = LocalStorage.getKomikuServer();

    return IosSettingsScaffold(
      title: 'Pengaturan Pembaca',
      children: [
        const IosSettingsSectionHeader('Layar & Orientasi'),
        IosSettingsGroup(
          children: [
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: Icons.screen_rotation_rounded,
                color: Color(0xFFFF9500),
              ),
              title: 'Orientasi Layar',
              subtitle: currentOrientation == 'portrait'
                  ? 'Terkunci Potret (Portrait)'
                  : currentOrientation == 'landscape'
                      ? 'Terkunci Lanskap (Landscape)'
                      : 'Otomatis (Ikuti Sistem)',
              onTap: _showOrientationDialog,
            ),
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.sun_max_fill,
                color: Color(0xFF34C759),
              ),
              title: 'Cegah Layar Mati (Keep Screen On)',
              subtitle:
                  'Pertahankan layar tetap menyala terus selama membaca komik',
              value: isKeepScreenOn,
              onChanged: (val) async {
                await LocalStorage.setKeepScreenOn(val);
                setState(() {});
              },
            ),
          ],
        ),

        const SizedBox(height: 24),

        const IosSettingsSectionHeader('Server Gambar Pembaca'),
        IosSettingsGroup(
          children: [
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.cloud_fill,
                color: Color(0xFF007AFF),
              ),
              title: 'Server CDN Softkomik',
              subtitle:
                  '${currentCdn.toUpperCase()} (Alternatif bila gambar gagal muat)',
              onTap: _showCdnDialog,
            ),
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: Icons.dns_rounded,
                color: Color(0xFF5856D6),
              ),
              title: 'Server Gambar Shinigami',
              subtitle:
                  'Server $currentShinigamiServer (delivery/storage shngm)',
              onTap: _showShinigamiServerDialog,
            ),
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: Icons.storage_rounded,
                color: Color(0xFF30B0C7),
              ),
              title: 'Server Gambar Komiku',
              subtitle: currentKomikuServer == 's1'
                  ? 'Cadangan 1 (image1.komiku.to)'
                  : currentKomikuServer == 's2'
                      ? 'Super Kencang 1 (image2.komiku.to)'
                      : 'Utama (img.komiku.org)',
              onTap: _showKomikuServerDialog,
            ),
          ],
        ),
      ],
    );
  }
}
