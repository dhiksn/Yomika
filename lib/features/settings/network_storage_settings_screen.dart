import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/storage/local_storage.dart';
import '../../core/network/parser_channel.dart';
import '../../core/network/app_http_overrides.dart';
import '../../shared/widgets/glass_modal_style.dart';
import 'widgets/ios_settings_widgets.dart';

class NetworkStorageSettingsScreen extends StatefulWidget {
  const NetworkStorageSettingsScreen({super.key});

  @override
  State<NetworkStorageSettingsScreen> createState() => _NetworkStorageSettingsScreenState();
}

class _NetworkStorageSettingsScreenState extends State<NetworkStorageSettingsScreen> {
  static const _apkomikExpiryPrefKey = 'apkomik_cf_expiry_iso';
  String _apkomikExpiryIso = '';

  @override
  void initState() {
    super.initState();
    _loadApkomikExpiry();
  }

  Future<void> _loadApkomikExpiry() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final val = prefs.getString(_apkomikExpiryPrefKey) ?? '';
      if (mounted) {
        setState(() => _apkomikExpiryIso = val);
      }
    } catch (_) {}
  }

  static String _formatExpiryLocal(DateTime utcOrLocal) {
    final local = utcOrLocal.toLocal();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    String two(int n) => n.toString().padLeft(2, '0');
    final d = two(local.day);
    final m = months[local.month - 1];
    final y = local.year;
    final hh = two(local.hour);
    final mm = two(local.minute);
    final ss = two(local.second);
    return '$d $m $y • $hh:$mm:$ss';
  }

  static String _formatExpiryStatus(String isoRaw) {
    final parsed = DateTime.tryParse(isoRaw.trim());
    if (parsed == null) return '';
    final local = parsed.toLocal();
    final diff = local.difference(DateTime.now());
    final formatted = _formatExpiryLocal(local);
    if (diff.isNegative) {
      return 'Kedaluwarsa ($formatted)';
    }
    final days = diff.inDays;
    final hours = diff.inHours % 24;
    if (days > 0) {
      return 'Exp: $formatted (sisa $days hr $hours j)';
    }
    final mins = diff.inMinutes % 60;
    return 'Exp: $formatted (sisa $hours j $mins m)';
  }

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
    final currentDoh = LocalStorage.getDohProvider();
    final currentImageProxy = LocalStorage.getImageProxy();
    final isSslBypass = LocalStorage.isSslBypassEnabled();
    final isManualProxy = LocalStorage.isManualProxyEnabled();
    final proxyHost = LocalStorage.getManualProxyHost();
    final proxyPort = LocalStorage.getManualProxyPort();

    return IosSettingsScaffold(
      title: 'Penyimpanan & Jaringan',
      children: [
        const IosSettingsSectionHeader('Pembersihan Data (Data Cleanup)'),
        IosSettingsGroup(
          children: [
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: Icons.image_not_supported_rounded,
                color: Color(0xFF30B0C7),
              ),
              title: 'Hapus Cache Gambar & Cover',
              subtitle:
                  'Bersihkan memori disk cache cover manga dan thumbnail',
              onTap: () async {
                await DefaultCacheManager().emptyCache();
                PaintingBinding.instance.imageCache.clear();
                PaintingBinding.instance.imageCache.clearLiveImages();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    behavior: SnackBarBehavior.floating,
                    margin: EdgeInsets.only(left: 16, right: 16, bottom: 16),
                    content: Text('Cache gambar berhasil dibersihkan'),
                  ),
                );
              },
            ),
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.clock_fill,
                color: Color(0xFFFF3B30),
              ),
              title: 'Hapus Riwayat Baca',
              subtitle:
                  'Bersihkan seluruh daftar riwayat komik yang telah dibaca',
              onTap: _confirmClearHistory,
            ),
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: Icons.rss_feed_rounded,
                color: Color(0xFFFF9500),
              ),
              title: 'Bersihkan Umpan Pembaruan',
              subtitle:
                  'Kosongkan semua pemberitahuan bab baru di tab Umpan',
              onTap: _confirmClearFeed,
            ),
          ],
        ),

        const SizedBox(height: 24),

        const IosSettingsSectionHeader('Proxy & Keamanan Jaringan'),
        IosSettingsGroup(
          children: [
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.shield_fill,
                color: Color(0xFF007AFF),
              ),
              title: 'DNS over HTTPS (DoH)',
              subtitle: currentDoh == 'cloudflare'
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
              onTap: _showDohDialog,
            ),
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.photo_fill,
                color: Color(0xFF5856D6),
              ),
              title: 'Proxy Gambar (Image Proxy)',
              subtitle: currentImageProxy == 'wsrv'
                  ? 'Selalu via wsrv.nl'
                  : currentImageProxy == 'none'
                      ? 'Direct (Tanpa Proxy)'
                      : 'Bawaan Otomatis (Fallback wsrv.nl)',
              onTap: _showImageProxyDialog,
            ),
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: Icons.alt_route_rounded,
                color: Color(0xFF34C759),
              ),
              title: 'Proxy Manual (HTTP / SOCKS)',
              subtitle: isManualProxy && proxyHost.isNotEmpty
                  ? 'Aktif: $proxyHost:$proxyPort'
                  : 'Nonaktif (Koneksi langsung)',
              onTap: _showManualProxyDialog,
            ),
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: Icons.cookie_outlined,
                color: Color(0xFFFF9500),
              ),
              title: 'Cookie Cloudflare & UA (Apkomik)',
              subtitle: _apkomikExpiryIso.isNotEmpty &&
                      DateTime.tryParse(_apkomikExpiryIso) != null
                  ? _formatExpiryStatus(_apkomikExpiryIso)
                  : 'Pasang cf_clearance & User-Agent manual untuk bypass 403',
              onTap: () async {
                await showDialog<void>(
                  context: context,
                  builder: (_) => const Center(child: _ApkomikCookieDialog()),
                );
                await _loadApkomikExpiry();
              },
            ),
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.lock_open_fill,
                color: Color(0xFF8E8E93),
              ),
              title: 'Abaikan Galat SSL (Bypass SSL)',
              subtitle:
                  'Lewati sertifikat SSL tidak valid atau expired pada web manga',
              value: isSslBypass,
              onChanged: (val) async {
                await LocalStorage.setSslBypassEnabled(val);
                AppHttpOverrides.install();
                setState(() {});
              },
            ),
          ],
        ),
      ],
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

class _ApkomikCookieDialog extends StatefulWidget {
  const _ApkomikCookieDialog();

  @override
  State<_ApkomikCookieDialog> createState() => _ApkomikCookieDialogState();
}

class _ApkomikCookieDialogState extends State<_ApkomikCookieDialog> {
  static const _targetUrl = 'https://01.apkomik.com/';
  static const _expiryPrefKey = 'apkomik_cf_expiry_iso';
  final _cookieController = TextEditingController();
  final _uaController = TextEditingController();
  final _expiryController = TextEditingController();
  String _defaultUa = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cfg = await ParserChannel.getParserHttpConfig(_targetUrl);
    String savedExpiry = '';
    try {
      final prefs = await SharedPreferences.getInstance();
      savedExpiry = prefs.getString(_expiryPrefKey) ?? '';
    } catch (_) {}
    if (!mounted) return;
    _cookieController.text = cfg['cookie'] ?? '';
    _uaController.text = cfg['userAgent'] ?? '';
    _expiryController.text = savedExpiry;
    setState(() {
      _defaultUa = cfg['defaultUserAgent'] ?? '';
      _loading = false;
    });
  }

  @override
  void dispose() {
    _cookieController.dispose();
    _uaController.dispose();
    _expiryController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cookie = _cookieController.text.trim();
    final ua = _uaController.text.trim();
    final expiry = _expiryController.text.trim();
    if (cookie.isEmpty) {
      await ParserChannel.clearCustomCookie(_targetUrl);
    } else {
      await ParserChannel.setCustomCookie(_targetUrl, cookie);
    }
    if (ua.isEmpty) {
      await ParserChannel.clearVerifiedUserAgent(_targetUrl);
    } else {
      await ParserChannel.setVerifiedUserAgent(_targetUrl, ua);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (expiry.isEmpty) {
        await prefs.remove(_expiryPrefKey);
      } else {
        await prefs.setString(_expiryPrefKey, expiry);
      }
    } catch (_) {}
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Cookie & User-Agent Apkomik disimpan'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final parsedExpiry = DateTime.tryParse(_expiryController.text.trim());
    final isExpired =
        parsedExpiry != null && parsedExpiry.toLocal().isBefore(DateTime.now());
    final expiryPreview = parsedExpiry != null
        ? _NetworkStorageSettingsScreenState._formatExpiryStatus(
            _expiryController.text.trim(),
          )
        : null;

    return GlassCompactDialogFrame(
      title: 'Cookie & UA Apkomik',
      content: _loading
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Tempel nilai cf_clearance (atau string Cookie lengkap), User-Agent, dan waktu expired cookie (opsional).',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _cookieController,
                  maxLines: 3,
                  minLines: 1,
                  style: const TextStyle(fontSize: 12.5),
                  decoration: const InputDecoration(
                    labelText: 'Cookie / cf_clearance',
                    hintText: 'cf_clearance=xxxx... atau isi tokennya saja',
                    border: OutlineInputBorder(),
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _uaController,
                  maxLines: 3,
                  minLines: 1,
                  style: const TextStyle(fontSize: 12.5),
                  decoration: InputDecoration(
                    labelText: 'User-Agent (opsional)',
                    hintText: _defaultUa.isNotEmpty
                        ? _defaultUa
                        : 'Kosongkan untuk UA Android bawaan',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _expiryController,
                  maxLines: 1,
                  style: const TextStyle(fontSize: 12.5),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Waktu Expired (ISO-8601, opsional)',
                    hintText: '2027-12-29T22:58:10.990Z',
                    border: OutlineInputBorder(),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
                if (expiryPreview != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        isExpired
                            ? Icons.warning_amber_rounded
                            : Icons.schedule_rounded,
                        size: 14,
                        color: isExpired ? scheme.error : scheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          expiryPreview,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: isExpired ? scheme.error : scheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
      actions: [
        GlassCompactDialogAction(
          label: 'Hapus',
          isDestructive: true,
          onPressed: () async {
            await ParserChannel.clearCustomCookie(_targetUrl);
            await ParserChannel.clearVerifiedUserAgent(_targetUrl);
            try {
              final prefs = await SharedPreferences.getInstance();
              await prefs.remove(_expiryPrefKey);
            } catch (_) {}
            if (!context.mounted) return;
            Navigator.pop(context);
          },
        ),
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
