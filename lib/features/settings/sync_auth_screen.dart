import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/services/sync_service.dart';
import '../../core/storage/local_storage.dart';
import '../../shared/models/content_mode.dart';
import '../../shared/widgets/glass_modal_style.dart';
import '../../shared/widgets/glass_page_scaffold.dart';
import 'widgets/ios_settings_widgets.dart';

class SyncAuthScreen extends StatefulWidget {
  final String? modeId;
  const SyncAuthScreen({super.key, this.modeId});

  @override
  State<SyncAuthScreen> createState() => _SyncAuthScreenState();
}

class _SyncAuthScreenState extends State<SyncAuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isObscure = true;
  bool _isLoading = false;
  String? _errorMessage;

  String get _currentModeId => widget.modeId ?? LocalStorage.getActiveContentModeId();

  ContentMode get _currentMode {
    final modes = LocalStorage.getContentModes();
    return modes.firstWhere(
      (m) => m.id == _currentModeId,
      orElse: () => ContentMode.normal,
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _showChangeServerDialog() async {
    final saved = await showGlassCompactDialogFrame<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _ChangeServerDialog(
        initialUrl: LocalStorage.getSyncServerUrl(modeId: _currentModeId),
        modeId: _currentModeId,
      ),
    );
    if (saved == true && mounted) {
      setState(() {});
    }
  }

  void _showForgotPasswordDialog() {
    showGlassCompactDialogFrame<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _ForgotPasswordDialog(
        initialEmail: _emailController.text.trim(),
        modeId: _currentModeId,
      ),
    );
  }

  Future<void> _handleAuth() async {
    if (!_formKey.currentState!.validate()) return;

    final email = _emailController.text.trim();
    final password = _passwordController.text;

    final allModes = LocalStorage.getContentModes();
    for (final other in allModes) {
      if (other.id != _currentModeId) {
        final otherEmail = LocalStorage.getSyncEmail(modeId: other.id);
        if (otherEmail != null && otherEmail.toLowerCase() == email.toLowerCase()) {
          setState(() {
            _isLoading = false;
            _errorMessage = 'Akun "$email" sedang digunakan di mode "${other.name}". Server Kotatsu tidak mendukung pemisahan mode konten dalam satu akun yang sama. Gunakan akun Kotatsu yang berbeda untuk mode ${_currentMode.name} agar komik tidak bercampur.';
          });
          return;
        }
      }
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await SyncService.login(
        email: email,
        password: password,
        modeId: _currentModeId,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(behavior: SnackBarBehavior.floating, margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
          content: Text('Berhasil masuk sebagai $email di mode ${_currentMode.name}!'),
          backgroundColor: Colors.green[700],
        ),
      );

      // Jalankan sinkronisasi pertama kali di background dengan notifikasi progres
      SyncService.syncNow(modeId: _currentModeId, showNotification: true);

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = IosSettingsPalette.of(context);
    final currentServer = LocalStorage.getSyncServerUrl(modeId: _currentModeId);
    const toolbarHeight = 48.0;
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    final isDark = theme.brightness == Brightness.dark;
    return GlassPageScaffold(
      backgroundColor: palette.backgroundColor,
      extendBody: true,
      appBar: GlassAppBar.pinned(
        centerTitle: true,
        toolbarHeight: toolbarHeight,
        buttonSize: 36.0,
        surfaceStyle: GlassAppBarSurfaceStyle.fullBlur,
        automaticSurfaceVisibility: true,
        backdropBlurSigma: 0.0,
        backdropTint: palette.backgroundColor.withValues(
          alpha: isDark ? 0.92 : 0.94,
        ),
        groupBackdrop: false,
        title: Text(
          'Masuk Akun (${_currentMode.name})',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.titleColor,
            fontSize: 17,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
          ),
        ),
      ),
      body: RepaintBoundary(
        child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.only(
          top: topInset + toolbarHeight + 12,
          bottom: bottomInset + 24,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header Icon & Title
              Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: const Color(0xFF007AFF).withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    CupertinoIcons.cloud_fill,
                    size: 34,
                    color: Color(0xFF007AFF),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Sinkronisasi Data Anda',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                  color: palette.titleColor,
                ),
              ),
              const SizedBox(height: 6),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color:
                        theme.colorScheme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Mode: ${_currentMode.name}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  'Masuk ke akun yang sudah ada atau buat akun baru untuk menyinkronkan komik favorit, riwayat baca, dan progress antar seluruh perangkat Anda.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: palette.subtitleColor,
                    height: 1.35,
                  ),
                ),
              ),

              const SizedBox(height: 18),

              // Server Indicator Card
              const IosSettingsSectionHeader('Server Sinkronisasi'),
              IosSettingsGroup(
                children: [
                  IosSettingsTile(
                    leading: const IosSettingsIconBadge(
                      icon: Icons.dns_rounded,
                      color: Color(0xFF32ADE6),
                    ),
                    title: 'Alamat Server',
                    subtitle: currentServer,
                    trailing: TextButton(
                      onPressed: _showChangeServerDialog,
                      child: const Text('Ganti',
                          style: TextStyle(fontSize: 13)),
                    ),
                    onTap: _showChangeServerDialog,
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // Error Banner
              if (_errorMessage != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 20,
                          color: theme.colorScheme.onErrorContainer,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: TextStyle(
                              fontSize: 13,
                              color: theme.colorScheme.onErrorContainer,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Form Fields Group
              const IosSettingsSectionHeader('Kredensial Akun'),
              IosSettingsGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          textInputAction: TextInputAction.next,
                          decoration: InputDecoration(
                            labelText: 'Email',
                            hintText: 'nama@domain.com',
                            prefixIcon:
                                const Icon(Icons.email_outlined, size: 20),
                            suffixIcon: _emailController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear_rounded,
                                        size: 18),
                                    onPressed: () {
                                      _emailController.clear();
                                      setState(() {});
                                    },
                                  )
                                : null,
                            border: const OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.all(Radius.circular(12)),
                            ),
                            isDense: true,
                          ),
                          validator: (val) {
                            final str = val?.trim() ?? '';
                            if (str.isEmpty) {
                              return 'Email tidak boleh kosong';
                            }
                            if (!str.contains('@') || !str.contains('.')) {
                              return 'Format email tidak valid';
                            }
                            return null;
                          },
                          onChanged: (_) {
                            if (_errorMessage != null) {
                              setState(() => _errorMessage = null);
                            }
                          },
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _isObscure,
                          autofillHints: const [AutofillHints.password],
                          textInputAction: TextInputAction.done,
                          decoration: InputDecoration(
                            labelText: 'Kata Sandi',
                            helperText:
                                'Panjang 2 - 24 karakter (persyaratan Kotatsu Server)',
                            prefixIcon: const Icon(Icons.lock_outline_rounded,
                                size: 20),
                            suffixIcon: IconButton(
                              icon: Icon(_isObscure
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined),
                              onPressed: () =>
                                  setState(() => _isObscure = !_isObscure),
                            ),
                            border: const OutlineInputBorder(
                              borderRadius:
                                  BorderRadius.all(Radius.circular(12)),
                            ),
                            isDense: true,
                          ),
                          validator: (val) {
                            final str = val ?? '';
                            if (str.isEmpty) {
                              return 'Kata sandi tidak boleh kosong';
                            }
                            if (str.length < 2 || str.length > 24) {
                              return 'Kata sandi harus terdiri dari 2 - 24 karakter';
                            }
                            return null;
                          },
                          onFieldSubmitted: (_) => _handleAuth(),
                          onChanged: (_) {
                            if (_errorMessage != null) {
                              setState(() => _errorMessage = null);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _showForgotPasswordDialog,
                    child: const Text('Lupa Kata Sandi?',
                        style: TextStyle(fontSize: 13)),
                  ),
                ),
              ),

              const SizedBox(height: 6),

              // Submit Button
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  height: 50,
                  child: FilledButton(
                    onPressed: _isLoading ? null : _handleAuth,
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Masuk / Buat Akun',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // Info Card (Kotatsu Account Behavior)
              IosSettingsGroup(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const IosSettingsIconBadge(
                          icon: CupertinoIcons.info,
                          color: Color(0xFF8E8E93),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Jika email Anda belum pernah terdaftar di server, server akan otomatis mendaftarkannya saat proses masuk pertama kali.',
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.subtitleColor,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _ForgotPasswordDialog extends StatefulWidget {
  final String initialEmail;
  final String modeId;

  const _ForgotPasswordDialog({
    required this.initialEmail,
    required this.modeId,
  });

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  late final TextEditingController _emailCtrl;
  bool _isSending = false;
  String? _statusMsg;
  bool _isSuccess = false;

  @override
  void initState() {
    super.initState();
    _emailCtrl = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_isSending) return;
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) return;
    setState(() {
      _isSending = true;
      _statusMsg = null;
    });
    try {
      await SyncService.forgotPassword(email: email, modeId: widget.modeId);
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _isSuccess = true;
        _statusMsg = 'Instruksi pemulihan telah dikirim (periksa email Anda).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _isSuccess = false;
        _statusMsg = e.toString().replaceAll('Exception: ', '');
      });
    }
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
                'Lupa Kata Sandi',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Masukkan email akun sinkronisasi Anda untuk mengirimkan permintaan pemulihan kata sandi ke server.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  labelText: 'Email',
                  prefixIcon: Icon(Icons.email_outlined, size: 20),
                  border: OutlineInputBorder(),
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                ),
              ),
              if (_isSending) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Mengirim permintaan...',
                        style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ],
              if (_statusMsg != null) ...[
                const SizedBox(height: 8),
                Text(
                  _statusMsg!,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: _isSuccess ? scheme.primary : scheme.error,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
      ),
      actions: [
        GlassCompactDialogAction(
          label: 'Tutup',
          onPressed: () => Navigator.pop(context),
        ),
        GlassCompactDialogAction(
          label: 'Kirim',
          isPrimary: true,
          onPressed: _isSending ? null : _send,
        ),
      ],
    );
  }
}

class _ChangeServerDialog extends StatefulWidget {
  final String initialUrl;
  final String modeId;

  const _ChangeServerDialog({
    required this.initialUrl,
    required this.modeId,
  });

  @override
  State<_ChangeServerDialog> createState() => _ChangeServerDialogState();
}

class _ChangeServerDialogState extends State<_ChangeServerDialog> {
  late final TextEditingController _customCtrl;
  bool _isTesting = false;
  String? _testMsg;
  bool? _isOnline;

  static const _presets = [
    {'name': 'Server Resmi Kotatsu', 'url': 'https://sync.kotatsuredo.app'},
    {'name': 'Cringe Studios Server', 'url': 'https://kotatsu.cringe-studios.com'},
    {'name': 'Dhiksn Server', 'url': 'https://sync.dhiksn.my.id'},
  ];

  @override
  void initState() {
    super.initState();
    _customCtrl = TextEditingController(text: widget.initialUrl);
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final target = _customCtrl.text.trim();
    if (target.isEmpty) return;
    setState(() {
      _isTesting = true;
      _testMsg = null;
    });
    final res = await SyncService.testConnection(target);
    if (!mounted) return;
    setState(() {
      _isTesting = false;
      _isOnline = res.isOnline;
      _testMsg = res.message;
    });
  }

  Future<void> _save() async {
    final target = _customCtrl.text.trim();
    if (target.isNotEmpty) {
      await LocalStorage.setSyncServerUrl(target, modeId: widget.modeId);
      if (!mounted) return;
      Navigator.pop(context, true);
    } else {
      Navigator.pop(context, false);
    }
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
                  'Alamat Server Sinkronisasi',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Pilih server resmi atau gunakan VPS / domain mandiri:',
                  style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                ..._presets.map((p) {
                  final isSel = _customCtrl.text.trim() == p['url'];
                  return ListTile(
                    dense: true,
                    visualDensity: const VisualDensity(horizontal: -2, vertical: -3),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                    title: Text(
                      p['name']!,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(p['url']!, style: const TextStyle(fontSize: 11)),
                    trailing: isSel
                        ? Icon(Icons.check_circle_rounded, color: scheme.primary, size: 18)
                        : null,
                    onTap: () {
                      setState(() {
                        _customCtrl.text = p['url']!;
                        _testMsg = null;
                        _isOnline = null;
                      });
                    },
                  );
                }),
                const Divider(height: 14),
                Text(
                  'Server Mandiri / VPS:',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _customCtrl,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: 'https://sync.dhiksn.my.id',
                    hintStyle: TextStyle(fontSize: 12.5),
                    prefixIcon: Icon(Icons.dns_outlined, size: 20),
                    border: OutlineInputBorder(),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  ),
                  onChanged: (_) {
                    if (_testMsg != null) {
                      setState(() {
                        _testMsg = null;
                        _isOnline = null;
                      });
                    } else {
                      setState(() {});
                    }
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      ),
                      onPressed: _isTesting ? null : _testConnection,
                      icon: _isTesting
                          ? const SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.network_ping_rounded, size: 15),
                      label: const Text('Tes Koneksi', style: TextStyle(fontSize: 11.5)),
                    ),
                    const SizedBox(width: 8),
                    if (_testMsg != null)
                      Expanded(
                        child: Text(
                          _testMsg!,
                          style: TextStyle(
                            fontSize: 11,
                            color: _isOnline == true ? scheme.primary : scheme.error,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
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
