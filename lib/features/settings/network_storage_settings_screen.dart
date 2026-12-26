import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import '../../core/storage/local_storage.dart';
import '../../core/network/parser_channel.dart';
import '../../core/network/app_http_overrides.dart';
import '../../shared/widgets/glass_modal_style.dart';
import '../../shared/widgets/glass_page_scaffold.dart';
import '../../shared/widgets/sliced_page_image.dart';

class NetworkStorageSettingsScreen extends StatefulWidget {
  const NetworkStorageSettingsScreen({super.key});

  @override
  State<NetworkStorageSettingsScreen> createState() => _NetworkStorageSettingsScreenState();
}

class _NetworkStorageSettingsScreenState extends State<NetworkStorageSettingsScreen> {
  void _showChoiceDialog({
    required String title,
    required List<Map<String, dynamic>> options,
    required dynamic currentValue,
    required Future<void> Function(dynamic value, BuildContext dialogCtx) onSelected,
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
                onTap: () => onSelected(opt['value'], dialogCtx),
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

  void _showDohDialog() {
    final current = LocalStorage.getDohProvider();
    final options = [
      {'label': 'Nonaktif (DNS Sistem)', 'value': 'none', 'desc': 'Menggunakan DNS dari operator/ISP Anda'},
      {'label': 'Cloudflare DNS (1.1.1.1)', 'value': 'cloudflare', 'desc': 'DNS cepat, aman, dan anti-sensor'},
      {'label': 'Google Public DNS (8.8.8.8)', 'value': 'google', 'desc': 'DNS global stabil dari Google'},
      {'label': 'AdGuard DNS', 'value': 'adguard', 'desc': 'DNS dengan proteksi filter iklan dan tracker'},
      {'label': 'Quad9 DNS', 'value': 'quad9', 'desc': 'DNS privat dengan proteksi malware'},
      {'label': 'Kustom DoH (URL Sendiri)', 'value': 'custom', 'desc': 'Gunakan server DoH kustom (mis. NextDNS, dsb)'},
    ];

    _showChoiceDialog(
      title: 'DNS over HTTPS (DoH)',
      options: options,
      currentValue: current,
      onSelected: (value, ctx) async {
        Navigator.pop(ctx);
        if (value == 'custom') {
          _showCustomDohDialog();
          return;
        }
        final v = value as String;
        await LocalStorage.setDohProvider(v);
        await ParserChannel.setDohConfig(v);
        if (!mounted) return;
        setState(() {});
        final label = options.firstWhere((o) => o['value'] == v)['label'];
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
            content: Text(v == 'none'
                ? 'DoH dinonaktifkan (DNS Sistem aktif)'
                : 'DoH aktif: $label'),
          ),
        );
      },
    );
  }

  Future<void> _showCustomDohDialog() async {
    final result = await showGlassCompactDialogFrame<String>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _CustomDohDialog(
        initialUrl: LocalStorage.getCustomDohUrl(),
      ),
    );
    if (!mounted || result == null) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
        content: Text(result.isNotEmpty
            ? 'DoH Kustom aktif: $result'
            : 'DoH dinonaktifkan'),
      ),
    );
  }

  void _showImageProxyDialog() {
    final current = LocalStorage.getImageProxy();
    final options = [
      {'label': 'Bawaan Otomatis (wsrv.nl fallback)', 'value': 'default', 'desc': 'Membuka gambar langsung, jika 403/404 otomatis gunakan wsrv.nl'},
      {'label': 'Paksa Gambar via wsrv.nl', 'value': 'wsrv', 'desc': 'Selalu kompres dan lewatkan gambar melalui proxy CDN wsrv.nl'},
      {'label': 'Langsung (Tanpa Proxy)', 'value': 'none', 'desc': 'Hanya unduh gambar langsung dari server sumber'},
    ];

    _showChoiceDialog(
      title: 'Proxy Gambar (Image Proxy)',
      options: options,
      currentValue: current,
      onSelected: (value, ctx) async {
        await LocalStorage.setImageProxy(value as String);
        if (!ctx.mounted) return;
        Navigator.pop(ctx);
        setState(() {});
      },
    );
  }

  Future<void> _showManualProxyDialog() async {
    final saved = await showGlassCompactDialogFrame<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _ManualProxyDialog(
        initialHost: LocalStorage.getManualProxyHost(),
        initialPort: LocalStorage.getManualProxyPort().toString(),
        initialType: LocalStorage.getManualProxyType(),
      ),
    );
    if (!mounted || saved != true) return;
    setState(() {});
    final host = LocalStorage.getManualProxyHost();
    final port = LocalStorage.getManualProxyPort();
    final type = LocalStorage.getManualProxyType();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
        content: Text(host.isNotEmpty
            ? 'Proxy disimpan ($type $host:$port)'
            : 'Proxy dinonaktifkan'),
      ),
    );
  }

  void _confirmClearHistory() {
    final scheme = Theme.of(context).colorScheme;
    BuildContext? dialogContext;
    showGlassCompactDialog<void>(
      context: context,
      barrierDismissible: true,
      title: 'Bersihkan Riwayat Baca',
      content: Builder(
        builder: (dialogCtx) {
          dialogContext = dialogCtx;
          final theme = Theme.of(dialogCtx);
          return Text(
            'Hapus semua riwayat membaca komik secara permanen?',
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              color: theme.colorScheme.onSurface,
            ),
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
          label: 'Hapus',
          tintColor: scheme.error,
          foregroundColor: scheme.onError,
          onPressed: () async {
            final ctx = dialogContext;
            if (ctx != null && ctx.mounted) Navigator.pop(ctx);
            await LocalStorage.clearHistory();
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(behavior: SnackBarBehavior.floating, margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16), content: Text('Riwayat membaca berhasil dibersihkan')),
            );
          },
        ),
      ],
    );
  }

  void _confirmClearFeed() {
    final scheme = Theme.of(context).colorScheme;
    BuildContext? dialogContext;
    showGlassCompactDialog<void>(
      context: context,
      barrierDismissible: true,
      title: 'Bersihkan Umpan Pembaruan',
      content: Builder(
        builder: (dialogCtx) {
          dialogContext = dialogCtx;
          final theme = Theme.of(dialogCtx);
          return Text(
            'Hapus semua daftar pembaruan di Umpan?',
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              color: theme.colorScheme.onSurface,
            ),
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
          label: 'Hapus',
          tintColor: scheme.error,
          foregroundColor: scheme.onError,
          onPressed: () async {
            final ctx = dialogContext;
            if (ctx != null && ctx.mounted) Navigator.pop(ctx);
            await LocalStorage.clearFeed();
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(behavior: SnackBarBehavior.floating, margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16), content: Text('Umpan pembaruan berhasil dibersihkan')),
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentDoh = LocalStorage.getDohProvider();
    final currentImageProxy = LocalStorage.getImageProxy();
    final isSslBypass = LocalStorage.isSslBypassEnabled();
    final isManualProxy = LocalStorage.isManualProxyEnabled();
    final proxyHost = LocalStorage.getManualProxyHost();
    final proxyPort = LocalStorage.getManualProxyPort();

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
          'Penyimpanan & Jaringan',
          style: theme.appBarTheme.titleTextStyle,
        ),
      ),
      body: ListView(
        children: [
          // Pembersihan Data (Data Cleanup)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
            child: Text(
              'Pembersihan Data (Data Cleanup)',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.image_not_supported_outlined),
            title: const Text('Hapus Cache Gambar & Cover'),
            subtitle: const Text('Bersihkan memori disk cache cover manga dan thumbnail'),
            trailing: const Icon(Icons.delete_sweep_outlined, size: 20),
            onTap: () async {
              await DefaultCacheManager().emptyCache();
              await PageSliceCache.instance.clear();
              PaintingBinding.instance.imageCache.clear();
              PaintingBinding.instance.imageCache.clearLiveImages();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(behavior: SnackBarBehavior.floating, margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16), content: Text('Cache gambar berhasil dibersihkan')),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.history_outlined),
            title: const Text('Hapus Riwayat Baca'),
            subtitle: const Text('Bersihkan seluruh daftar riwayat komik yang telah dibaca'),
            trailing: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 20),
            onTap: _confirmClearHistory,
          ),
          ListTile(
            leading: const Icon(Icons.rss_feed_rounded),
            title: const Text('Bersihkan Umpan Pembaruan'),
            subtitle: const Text('Kosongkan semua pemberitahuan bab baru di tab Umpan'),
            trailing: const Icon(Icons.delete_sweep_outlined, color: Colors.redAccent, size: 20),
            onTap: _confirmClearFeed,
          ),

          const Divider(height: 24),

          // Proxy & Keamanan Jaringan
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: Text(
              'Proxy & Keamanan Jaringan',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.security_rounded),
            title: const Text('DNS over HTTPS (DoH)'),
            subtitle: Text(
              currentDoh == 'cloudflare'
                  ? 'Cloudflare (1.1.1.1)'
                  : currentDoh == 'google'
                      ? 'Google Public DNS (8.8.8.8)'
                      : currentDoh == 'adguard'
                          ? 'AdGuard DNS'
                          : currentDoh == 'quad9'
                              ? 'Quad9 DNS'
                              : currentDoh == 'custom'
                                  ? 'Kustom (${LocalStorage.getCustomDohUrl()})'
                                  : 'Nonaktif (DNS Sistem)',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _showDohDialog,
          ),
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: const Text('Proxy Gambar (Image Proxy)'),
            subtitle: Text(
              currentImageProxy == 'wsrv'
                  ? 'Selalu via wsrv.nl'
                  : currentImageProxy == 'none'
                      ? 'Direct (Tanpa Proxy)'
                      : 'Bawaan Otomatis (Fallback wsrv.nl)',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _showImageProxyDialog,
          ),
          ListTile(
            leading: const Icon(Icons.alt_route_rounded),
            title: const Text('Proxy Manual (HTTP / SOCKS)'),
            subtitle: Text(
              isManualProxy && proxyHost.isNotEmpty
                  ? 'Aktif: $proxyHost:$proxyPort'
                  : 'Nonaktif (Koneksi langsung)',
            ),
            trailing: const Icon(Icons.tune_rounded, size: 20),
            onTap: _showManualProxyDialog,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.lock_open_rounded),
            title: const Text('Abaikan Galat SSL (Bypass SSL)'),
            subtitle: const Text('Lewati sertifikat SSL tidak valid atau expired pada web manga'),
            value: isSslBypass,
            onChanged: (val) async {
              await LocalStorage.setSslBypassEnabled(val);
              AppHttpOverrides.install();
              setState(() {});
            },
          ),
        ],
      ),
    );
  }
}

class _CustomDohDialog extends StatefulWidget {
  final String initialUrl;

  const _CustomDohDialog({required this.initialUrl});

  @override
  State<_CustomDohDialog> createState() => _CustomDohDialogState();
}

class _CustomDohDialogState extends State<_CustomDohDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialUrl);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final url = _controller.text.trim();
    if (url.isNotEmpty) {
      await LocalStorage.setDohProvider('custom');
      await LocalStorage.setCustomDohUrl(url);
      await ParserChannel.setDohConfig('custom', customUrl: url);
    } else {
      await LocalStorage.setDohProvider('none');
      await ParserChannel.setDohConfig('none');
    }
    if (!mounted) return;
    Navigator.pop(context, url);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return GlassCompactDialogFrame(
      content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Server DoH Kustom',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Masukkan endpoint URL DNS over HTTPS (DoH):',
                style: TextStyle(fontSize: 12.5, color: scheme.onSurface),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _controller,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  hintText: 'https://dns.nextdns.io/xxxxxx',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
      ),
      actions: [
        GlassCompactDialogAction(
          label: 'Batal',
          onPressed: () => Navigator.pop(context),
        ),
        GlassCompactDialogAction(
          label: 'Simpan',
          isPrimary: true,
          onPressed: _save,
        ),
      ],
    );
  }
}

class _ManualProxyDialog extends StatefulWidget {
  final String initialHost;
  final String initialPort;
  final String initialType;

  const _ManualProxyDialog({
    required this.initialHost,
    required this.initialPort,
    required this.initialType,
  });

  @override
  State<_ManualProxyDialog> createState() => _ManualProxyDialogState();
}

class _ManualProxyDialogState extends State<_ManualProxyDialog> {
  late final TextEditingController _hostController;
  late final TextEditingController _portController;
  late String _type;

  @override
  void initState() {
    super.initState();
    _hostController = TextEditingController(text: widget.initialHost);
    _portController = TextEditingController(text: widget.initialPort);
    _type = widget.initialType;
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final host = _hostController.text.trim();
    final port = int.tryParse(_portController.text.trim()) ?? 8080;
    await LocalStorage.setManualProxy(
      enabled: host.isNotEmpty,
      host: host,
      port: port,
      type: _type,
    );
    AppHttpOverrides.install();
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return GlassCompactDialogFrame(
      content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Konfigurasi Proxy Manual',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text('Protokol:', style: TextStyle(fontSize: 13.5, color: scheme.onSurface)),
                  const SizedBox(width: 14),
                  DropdownButton<String>(
                    value: _type,
                    isDense: true,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'HTTP', child: Text('HTTP')),
                      DropdownMenuItem(value: 'SOCKS5', child: Text('SOCKS5')),
                    ],
                    onChanged: (val) {
                      if (val != null) setState(() => _type = val);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _hostController,
                style: const TextStyle(fontSize: 13.5),
                decoration: const InputDecoration(
                  labelText: 'Alamat Host / IP',
                  hintText: '127.0.0.1',
                  border: OutlineInputBorder(),
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _portController,
                keyboardType: TextInputType.number,
                style: const TextStyle(fontSize: 13.5),
                decoration: const InputDecoration(
                  labelText: 'Port',
                  hintText: '8080',
                  border: OutlineInputBorder(),
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
              ),
            ],
      ),
      actions: [
        GlassCompactDialogAction(
          label: 'Batal',
          onPressed: () => Navigator.pop(context),
        ),
        GlassCompactDialogAction(
          label: 'Simpan',
          isPrimary: true,
          onPressed: _save,
        ),
      ],
    );
  }
}
