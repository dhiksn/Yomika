import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/services/app_update_service.dart';
import '../../shared/widgets/glass_overlay_style.dart';
import '../../shared/widgets/glass_page_scaffold.dart';

class AboutSettingsScreen extends StatefulWidget {
  const AboutSettingsScreen({super.key});

  @override
  State<AboutSettingsScreen> createState() => _AboutSettingsScreenState();
}

class _AboutSettingsScreenState extends State<AboutSettingsScreen> {
  String _versionName = '1.0.0';
  bool _checkingUpdate = false;
  String _updateSubtitle = 'Ketuk untuk memeriksa pembaruan dari GitHub';

  @override
  void initState() {
    super.initState();
    _loadCurrentVersion();
  }

  Future<void> _loadCurrentVersion() async {
    final info = await AppUpdateService.getCurrentVersion();
    if (!mounted) return;
    setState(() {
      _versionName = info.versionName;
    });
  }

  void _showSnack(String message, {Duration duration = const Duration(seconds: 3)}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
        content: Text(message),
        duration: duration,
      ),
    );
  }

  Future<void> _checkForUpdate() async {
    if (_checkingUpdate) return;
    setState(() {
      _checkingUpdate = true;
      _updateSubtitle = 'Memeriksa rilis terbaru dari GitHub...';
    });

    final result = await AppUpdateService.checkForUpdate();
    if (!mounted) return;

    setState(() {
      _checkingUpdate = false;
      _versionName = result.currentVersion.versionName;
    });

    switch (result.status) {
      case AppUpdateStatus.updateAvailable:
        final info = result.updateInfo!;
        setState(() {
          _updateSubtitle = 'Versi ${info.version} tersedia';
        });
        await _showUpdateDialog(info);
        break;
      case AppUpdateStatus.upToDate:
        setState(() {
          _updateSubtitle = 'Aplikasi sudah menggunakan versi terbaru';
        });
        _showSnack('Yomika v${result.currentVersion.versionName} adalah versi terbaru.');
        break;
      case AppUpdateStatus.noRelease:
        setState(() {
          _updateSubtitle = 'Belum ada rilis di GitHub';
        });
        _showSnack('Belum ada rilis yang dipublikasikan di GitHub.');
        break;
      case AppUpdateStatus.noApkAsset:
        final msg = result.errorMessage ?? 'File APK tidak ditemukan pada rilis.';
        setState(() {
          _updateSubtitle = msg;
        });
        _showSnack(msg, duration: const Duration(seconds: 4));
        break;
      case AppUpdateStatus.error:
        final msg = result.errorMessage ?? 'Gagal memeriksa pembaruan.';
        setState(() {
          _updateSubtitle = msg;
        });
        _showSnack(msg, duration: const Duration(seconds: 4));
        break;
    }
  }

  Future<void> _showUpdateDialog(AppUpdateInfo info) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: glassOverlayBarrierColor(context),
      builder: (dialogContext) => UpdateDownloadDialog(info: info),
    );
  }

  Future<void> _openRepository() async {
    final uri = Uri.parse(AppUpdateService.repoUrl);
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        _showSnack('Tidak dapat membuka ${AppUpdateService.repoUrl}');
      }
    } catch (_) {
      _showSnack('Tidak dapat membuka ${AppUpdateService.repoUrl}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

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
          'Tentang',
          style: theme.appBarTheme.titleTextStyle,
        ),
      ),
      body: ListView(
        children: [
          const SizedBox(height: 24),
          // App Logo & Version
          Center(
            child: Column(
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant.withValues(alpha: 0.25),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.2),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(21),
                    child: Image.asset(
                      'assets/icon.png',
                      width: 84,
                      height: 84,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Yomika',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
                ),
                const SizedBox(height: 4),
                Text(
                  'Versi $_versionName',
                  style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const Divider(),

          // Opsi Tentang
          ListTile(
            leading: const Icon(Icons.system_update_rounded),
            title: const Text('Periksa Pembaruan'),
            subtitle: Text(_updateSubtitle),
            trailing: _checkingUpdate
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : null,
            onTap: _checkingUpdate ? null : _checkForUpdate,
          ),
          ListTile(
            leading: const Icon(Icons.code_rounded),
            title: const Text('Kode Sumber & Repositori'),
            subtitle: const Text('github.com/dhiksn/Yomika'),
            onTap: _openRepository,
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Lisensi Open Source'),
            subtitle: const Text('GNU General Public License v3.0'),
            onTap: () {
              showLicensePage(
                context: context,
                applicationName: 'Yomika',
                applicationVersion: _versionName,
                applicationIcon: Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/icon.png',
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              );
            },
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              'Aplikasi pembaca komik/manga gratis, bebas iklan, dan open-source yang terinspirasi oleh Kotatsu Redo.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

enum _DownloadState {
  idle,
  downloading,
  readyToInstall,
  permissionRequired,
  error,
}

class UpdateDownloadDialog extends StatefulWidget {
  final AppUpdateInfo info;

  const UpdateDownloadDialog({super.key, required this.info});

  @override
  State<UpdateDownloadDialog> createState() => _UpdateDownloadDialogState();
}

class _UpdateDownloadDialogState extends State<UpdateDownloadDialog> {
  _DownloadState _state = _DownloadState.idle;
  int _received = 0;
  int _total = 0;
  String? _downloadedPath;
  String? _errorMessage;
  CancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _total = widget.info.apkSizeBytes;
  }

  @override
  void dispose() {
    _cancelToken?.cancel('dialog_closed');
    super.dispose();
  }

  Future<void> _startDownload() async {
    _cancelToken?.cancel();
    final cancelToken = CancelToken();
    setState(() {
      _cancelToken = cancelToken;
      _state = _DownloadState.downloading;
      _received = 0;
      _total = widget.info.apkSizeBytes;
      _errorMessage = null;
    });

    try {
      final path = await AppUpdateService.downloadApk(
        widget.info.apkDownloadUrl,
        widget.info.apkName,
        cancelToken: cancelToken,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            if (total > 0) _total = total;
          });
        },
      );
      if (!mounted) return;
      _downloadedPath = path;
      setState(() {
        _state = _DownloadState.readyToInstall;
      });
      await _triggerInstall();
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        if (!mounted) return;
        setState(() {
          _state = _DownloadState.idle;
        });
        return;
      }
      if (!mounted) return;
      setState(() {
        _state = _DownloadState.error;
        _errorMessage = 'Gagal mengunduh pembaruan. Periksa koneksi internet Anda.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _state = _DownloadState.error;
        _errorMessage = 'Gagal mengunduh pembaruan: $e';
      });
    }
  }

  Future<void> _triggerInstall() async {
    final path = _downloadedPath;
    if (path == null) return;
    try {
      final status = await AppUpdateService.installApk(path);
      if (!mounted) return;
      if (status == 'PERMISSION_REQUIRED') {
        setState(() {
          _state = _DownloadState.permissionRequired;
          _errorMessage =
              'Izinkan Yomika memasang aplikasi dari sumber ini, lalu ketuk "Pasang Sekarang".';
        });
      } else {
        setState(() {
          _state = _DownloadState.readyToInstall;
          _errorMessage = null;
        });
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _state = _DownloadState.error;
        _errorMessage = e.message ?? 'Gagal membuka pemasang APK.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _state = _DownloadState.error;
        _errorMessage = 'Gagal membuka pemasang APK: $e';
      });
    }
  }

  void _cancelOrClose() {
    if (_state == _DownloadState.downloading) {
      _cancelToken?.cancel('user_cancelled');
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = widget.info;
    final progress = _total > 0 ? (_received / _total).clamp(0.0, 1.0) : null;
    final percentText = progress != null ? '${(progress * 100).round()}%' : '';

    final scheme = theme.colorScheme;
    return GlassDialog(
      settings: glassOverlaySettings(context),
      maxWidth: 360,
      content: Material(
        type: MaterialType.transparency,
        child: DefaultTextStyle(
          style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
            color: theme.colorScheme.onSurface,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pembaruan Tersedia (${info.tagName})',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'v${info.currentVersion}  →  v${info.version}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.primary,
                  ),
                ),
            const SizedBox(height: 4),
            Text(
              '${info.apkName} • ${AppUpdateService.formatBytes(info.apkSizeBytes)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (info.releaseNotes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Catatan Rilis',
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 160),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    info.releaseNotes,
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                  ),
                ),
              ),
            ],
            if (_state == _DownloadState.downloading) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(value: progress),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _total > 0
                        ? '${AppUpdateService.formatBytes(_received)} / ${AppUpdateService.formatBytes(_total)}'
                        : AppUpdateService.formatBytes(_received),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    percentText,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
            if (_state == _DownloadState.readyToInstall) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(Icons.check_circle_outline_rounded,
                      size: 18, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Unduhan selesai. Siap dipasang.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (_errorMessage != null &&
                (_state == _DownloadState.error ||
                    _state == _DownloadState.permissionRequired)) ...[
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _state == _DownloadState.error
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
              ),
            ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        GlassDialogAction(
          label: _state == _DownloadState.downloading ? 'Batal' : 'Tutup',
          foregroundColor: scheme.primary,
          onPressed: _cancelOrClose,
        ),
        if (_state == _DownloadState.idle || _state == _DownloadState.error)
          GlassDialogAction(
            label: _state == _DownloadState.error ? 'Unduh Ulang' : 'Unduh & Pasang',
            tintColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
            onPressed: _startDownload,
          ),
        if (_state == _DownloadState.readyToInstall ||
            _state == _DownloadState.permissionRequired)
          GlassDialogAction(
            label: 'Pasang Sekarang',
            tintColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
            onPressed: _triggerInstall,
          ),
      ],
    );
  }
}
