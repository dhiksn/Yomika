import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/storage/local_storage.dart';
import '../../shared/widgets/glass_overlay_style.dart';
import '../../shared/widgets/glass_page_scaffold.dart';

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
    final scheme = Theme.of(context).colorScheme;
    GlassDialog.show<void>(
      context: context,
      barrierDismissible: true,
      settings: glassOverlaySettings(context),
      barrierColor: glassOverlayBarrierColor(context),
      maxWidth: 340,
      content: Builder(
        builder: (dialogCtx) {
          final theme = Theme.of(dialogCtx);
          return Material(
            type: MaterialType.transparency,
            child: DefaultTextStyle(
              style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
                color: theme.colorScheme.onSurface,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...options.map((opt) {
                    final isSelected = currentValue == opt['value'];
                    final desc = opt['desc'] as String?;
                    return ListTile(
                      dense: true,
                      visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 1),
                      title: Text(
                        opt['label'] as String,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        ),
                      ),
                      subtitle: desc != null
                          ? Text(
                              desc,
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            )
                          : null,
                      trailing: isSelected
                          ? Icon(
                              Icons.check_circle_rounded,
                              color: theme.colorScheme.primary,
                              size: 20,
                            )
                          : null,
                      onTap: () async {
                        await onSelected(opt['value']);
                        if (!dialogCtx.mounted) return;
                        Navigator.pop(dialogCtx);
                        setState(() {});
                      },
                    );
                  }),
                ],
              ),
            ),
          );
        },
      ),
      actions: [
        GlassDialogAction(
          label: 'Tutup',
          foregroundColor: scheme.primary,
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
    final theme = Theme.of(context);
    final currentOrientation = LocalStorage.getReaderOrientation();
    final isKeepScreenOn = LocalStorage.isKeepScreenOn();
    final currentCdn = LocalStorage.getReaderCdn();
    final currentShinigamiServer = LocalStorage.getShinigamiServer();
    final currentKomikuServer = LocalStorage.getKomikuServer();

    final colorScheme = theme.colorScheme;
    return GlassPageScaffold(
      appBar: GlassAppBar(
        centerTitle: false,
        toolbarHeight: kToolbarHeight,
        surfaceStyle: GlassAppBarSurfaceStyle.fullBlur,
        automaticSurfaceVisibility: false,
        backdropTint: colorScheme.surface.withValues(alpha: 0.86),
        bottomBorder: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          color: colorScheme.onSurface,
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Text(
          'Pengaturan Pembaca',
          style: theme.appBarTheme.titleTextStyle,
        ),
      ),
      body: ListView(
        children: [
          // Navigasi & Layar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
            child: Text(
              'Layar & Orientasi',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.screen_rotation_rounded),
            title: const Text('Orientasi Layar'),
            subtitle: Text(
              currentOrientation == 'portrait'
                  ? 'Terkunci Potret (Portrait)'
                  : currentOrientation == 'landscape'
                      ? 'Terkunci Lanskap (Landscape)'
                      : 'Otomatis (Ikuti Sistem)',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _showOrientationDialog,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.remove_red_eye_outlined),
            title: const Text('Cegah Layar Mati (Keep Screen On)'),
            subtitle: const Text('Pertahankan layar tetap menyala terus selama membaca komik'),
            value: isKeepScreenOn,
            onChanged: (val) async {
              await LocalStorage.setKeepScreenOn(val);
              setState(() {});
            },
          ),

          const Divider(height: 24),

          // Server CDN
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: Text(
              'Server Gambar Pembaca',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: const Text('Server CDN Softkomik'),
            subtitle: Text('${currentCdn.toUpperCase()} (Alternatif bila gambar gagal muat)'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _showCdnDialog,
          ),
          ListTile(
            leading: const Icon(Icons.dns_outlined),
            title: const Text('Server Gambar Shinigami'),
            subtitle: Text('Server $currentShinigamiServer (delivery/storage shngm)'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _showShinigamiServerDialog,
          ),
          ListTile(
            leading: const Icon(Icons.storage_outlined),
            title: const Text('Server Gambar Komiku'),
            subtitle: Text(
              currentKomikuServer == 's1'
                  ? 'Cadangan 1 (image1.komiku.to)'
                  : currentKomikuServer == 's2'
                      ? 'Super Kencang 1 (image2.komiku.to)'
                      : 'Utama (img.komiku.org)',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _showKomikuServerDialog,
          ),
        ],
      ),
    );
  }
}
