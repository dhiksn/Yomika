import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/storage/local_storage.dart';
import '../../shared/widgets/glass_modal_style.dart';
import '../../shared/widgets/glass_page_scaffold.dart';
import 'security_service.dart';

class SecuritySettingsScreen extends StatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  State<SecuritySettingsScreen> createState() => _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends State<SecuritySettingsScreen> {
  bool _canCheckBiometrics = false;

  @override
  void initState() {
    super.initState();
    _checkDeviceSupport();
  }

  Future<void> _checkDeviceSupport() async {
    final canAuth = await SecurityService.canAuthenticate();
    if (mounted) {
      setState(() {
        _canCheckBiometrics = canAuth;
      });
    }
  }

  Future<void> _toggleAppLock(bool enable) async {
    if (enable) {
      // Require verification before turning on
      final success = await SecurityService.authenticate(
        reason: 'Konfirmasi biometrik untuk mengaktifkan kunci aplikasi',
      );
      if (!success) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: EdgeInsets.only(left: 16, right: 16, bottom: 16),
            content: Text('Verifikasi gagal. Kunci aplikasi tidak diaktifkan.'),
          ),
        );
        return;
      }
    }

    await LocalStorage.setAppLockEnabled(enable);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
        content: Text(enable
            ? 'Kunci aplikasi diaktifkan'
            : 'Kunci aplikasi dinonaktifkan'),
      ),
    );
  }

  void _showTimeoutDialog() {
    final current = LocalStorage.getAppLockTimeout();
    final options = [
      {'label': 'Seketika (Saat berpindah aplikasi)', 'value': 0},
      {'label': 'Setelah 1 menit di latar belakang', 'value': 1},
      {'label': 'Setelah 5 menit di latar belakang', 'value': 5},
      {'label': 'Setelah 15 menit di latar belakang', 'value': 15},
      {'label': 'Setelah 30 menit di latar belakang', 'value': 30},
    ];

    showGlassCompactDialog<void>(
      context: context,
      barrierDismissible: true,
      title: 'Waktu Kunci Otomatis',
      content: Builder(
        builder: (dialogCtx) {
          final theme = Theme.of(dialogCtx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: options.map((opt) {
              final isSelected = current == opt['value'];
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
                trailing: isSelected
                    ? Icon(
                        Icons.check_circle_rounded,
                        color: theme.colorScheme.primary,
                        size: 18,
                      )
                    : null,
                onTap: () async {
                  await LocalStorage.setAppLockTimeout(opt['value'] as int);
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

  void _showSetPinDialog() {
    final controller = TextEditingController();
    final hasPin = LocalStorage.getInAppPin().isNotEmpty;
    BuildContext? dialogContext;
    showGlassCompactDialog<void>(
      context: context,
      barrierDismissible: true,
      title: 'Atur PIN Cadangan',
      content: Builder(
        builder: (dialogCtx) {
          dialogContext = dialogCtx;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Masukkan 4-6 angka PIN sebagai alternatif jika biometrik tidak dapat membaca sidik jari:',
                style: TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                style: const TextStyle(fontSize: 20, letterSpacing: 8, fontWeight: FontWeight.bold),
                decoration: const InputDecoration(
                  hintText: 'PIN Baru',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          );
        },
      ),
      actions: [
        if (hasPin)
          GlassCompactDialogAction(
            label: 'Hapus PIN',
            isDestructive: true,
            onPressed: () async {
              await LocalStorage.setInAppPin('');
              final ctx = dialogContext;
              if (ctx == null || !ctx.mounted) return;
              Navigator.pop(ctx);
              setState(() {});
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  behavior: SnackBarBehavior.floating,
                  margin: EdgeInsets.only(left: 16, right: 16, bottom: 16),
                  content: Text('PIN cadangan dihapus'),
                ),
              );
            },
          ),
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
            final pin = controller.text.trim();
            if (pin.length >= 4) {
              await LocalStorage.setInAppPin(pin);
              final ctx = dialogContext;
              if (ctx == null || !ctx.mounted) return;
              Navigator.pop(ctx);
              setState(() {});
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  behavior: SnackBarBehavior.floating,
                  margin: EdgeInsets.only(left: 16, right: 16, bottom: 16),
                  content: Text('PIN cadangan berhasil disimpan'),
                ),
              );
            }
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isLock = LocalStorage.isAppLockEnabled();
    final isBiometric = LocalStorage.isBiometricEnabled();
    final timeout = LocalStorage.getAppLockTimeout();
    final hasPin = LocalStorage.getInAppPin().isNotEmpty;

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
          'Keamanan & Privasi',
          style: (theme.appBarTheme.titleTextStyle ?? const TextStyle()).copyWith(
            fontWeight: FontWeight.bold,
            color: colorScheme.onSurface,
          ),
        ),
      ),
      body: ListView(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.lock_outline_rounded),
            title: const Text('Kunci Aplikasi (App Lock)'),
            subtitle: const Text('Minta verifikasi sidik jari atau PIN saat membuka aplikasi'),
            value: isLock,
            onChanged: _toggleAppLock,
          ),
          if (isLock) ...[
            const Divider(height: 1),
            SwitchListTile(
              secondary: const Icon(Icons.fingerprint_rounded),
              title: const Text('Autentikasi Biometrik'),
              subtitle: Text(
                _canCheckBiometrics
                    ? 'Gunakan sidik jari atau pemindai wajah perangkat'
                    : 'Sensor biometrik tidak terdeteksi pada perangkat ini',
              ),
              value: isBiometric,
              onChanged: _canCheckBiometrics
                  ? (val) async {
                      await LocalStorage.setBiometricEnabled(val);
                      setState(() {});
                    }
                  : null,
            ),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text('Waktu Kunci Otomatis'),
              subtitle: Text(
                timeout == 0
                    ? 'Seketika saat berpindah aplikasi'
                    : 'Setelah $timeout menit di latar belakang',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _showTimeoutDialog,
            ),
            ListTile(
              leading: const Icon(Icons.pin_rounded),
              title: const Text('PIN Cadangan Dalam Aplikasi'),
              subtitle: Text(
                hasPin
                    ? 'PIN cadangan telah diatur (Ketuk untuk ubah/hapus)'
                    : 'Atur PIN darurat jika sidik jari gagal',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _showSetPinDialog,
            ),
          ],
        ],
      ),
    );
  }
}
