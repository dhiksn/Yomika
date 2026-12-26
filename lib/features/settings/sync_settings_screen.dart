import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons, CupertinoPageRoute;
import 'package:material_ui/material_ui.dart';
import '../../core/services/sync_service.dart';
import '../../core/storage/local_storage.dart';
import '../../shared/models/content_mode.dart';
import '../../shared/widgets/glass_modal_style.dart';
import 'sync_auth_screen.dart';
import 'widgets/ios_settings_widgets.dart';

class SyncSettingsScreen extends StatefulWidget {
  final String? modeId;
  const SyncSettingsScreen({super.key, this.modeId});

  @override
  State<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends State<SyncSettingsScreen> {
  bool _isSyncing = false;
  String? _syncStatusMessage;

  String get _currentModeId => widget.modeId ?? LocalStorage.getActiveContentModeId();

  ContentMode get _currentMode {
    final modes = LocalStorage.getContentModes();
    return modes.firstWhere(
      (m) => m.id == _currentModeId,
      orElse: () => ContentMode.normal,
    );
  }

  String _formatLastSync(int timestamp) {
    if (timestamp <= 0) return 'Belum pernah disinkronkan';
    final dt = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final now = DateTime.now();
    final isToday = dt.year == now.year && dt.month == now.month && dt.day == now.day;
    final timeStr = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    if (isToday) {
      return 'Hari ini pukul $timeStr';
    }
    return '${dt.day}/${dt.month}/${dt.year} $timeStr';
  }

  Future<void> _openAuthScreen() async {
    final result = await Navigator.push<bool>(
      context,
      CupertinoPageRoute(builder: (_) => SyncAuthScreen(modeId: _currentModeId)),
    );
    if (result == true && mounted) {
      setState(() {});
    }
  }

  void _showServerDialog() {
    final currentUrl = LocalStorage.getSyncServerUrl(modeId: _currentModeId);
    final customCtrl = TextEditingController(text: currentUrl);
    bool isTesting = false;
    String? testStatusMessage;
    bool? isOnline;

    final presets = [
      {'name': 'Server Resmi Kotatsu', 'url': 'https://sync.kotatsuredo.app'},
      {'name': 'Cringe Studios Server', 'url': 'https://kotatsu.cringe-studios.com'},
      {'name': 'Dhiksn Server', 'url': 'https://sync.dhiksn.my.id'},
    ];

    showGlassCompactDialogFrame<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return GlassCompactDialogFrame(
            title: 'Alamat Server Sinkronisasi',
            content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Gunakan server resmi atau server mandiri yang Anda host di VPS sendiri:',
                    style: TextStyle(fontSize: 12.5, color: Colors.grey),
                  ),
                  const SizedBox(height: 8),
                  ...presets.map((p) {
                    final isSel = customCtrl.text.trim() == p['url'];
                    return ListTile(
                      dense: true,
                      visualDensity: const VisualDensity(horizontal: -2, vertical: -3),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                      title: Text(p['name']!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      subtitle: Text(p['url']!, style: const TextStyle(fontSize: 11)),
                      trailing: isSel ? const Icon(Icons.check_circle_rounded, color: Colors.green, size: 18) : null,
                      onTap: () {
                        setDialogState(() {
                          customCtrl.text = p['url']!;
                          testStatusMessage = null;
                          isOnline = null;
                        });
                      },
                    );
                  }),
                  const Divider(height: 14),
                  const Text(
                    'Server Mandiri / VPS Kustom:',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: customCtrl,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'https://sync.domain.com atau http://IP:8080',
                      hintStyle: TextStyle(fontSize: 12.5),
                      prefixIcon: Icon(Icons.dns_outlined, size: 20),
                      border: OutlineInputBorder(),
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    ),
                    onChanged: (_) {
                      if (testStatusMessage != null) {
                        setDialogState(() {
                          testStatusMessage = null;
                          isOnline = null;
                        });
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
                        onPressed: isTesting
                            ? null
                            : () async {
                                final target = customCtrl.text.trim();
                                if (target.isEmpty) return;
                                setDialogState(() {
                                  isTesting = true;
                                  testStatusMessage = null;
                                });
                                final res = await SyncService.testConnection(target);
                                setDialogState(() {
                                  isTesting = false;
                                  isOnline = res.isOnline;
                                  testStatusMessage = res.message;
                                });
                              },
                        icon: isTesting
                            ? const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.network_check_rounded, size: 15),
                        label: const Text('Uji Koneksi Server', style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                  if (testStatusMessage != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: (isOnline == true ? Colors.green : Colors.red).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: (isOnline == true ? Colors.green : Colors.red).withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isOnline == true ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                            color: isOnline == true ? Colors.green : Colors.red,
                            size: 15,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              testStatusMessage!,
                              style: TextStyle(
                                fontSize: 11,
                                color: isOnline == true ? Colors.green[800] : Colors.red[800],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  const Text(
                    'Anda dapat menjalankan kotatsu-syncserver dengan Docker di VPS Anda lalu masukkan IP & port-nya di sini.',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ],
            ),
            actions: [
              GlassCompactDialogAction(
                label: 'Batal',
                onPressed: () => Navigator.pop(ctx),
              ),
              GlassCompactDialogAction(
                label: 'Simpan',
                isPrimary: true,
                onPressed: () async {
                  final target = customCtrl.text.trim();
                  if (target.isNotEmpty) {
                    await LocalStorage.setSyncServerUrl(SyncService.normalizeUrl(target), modeId: _currentModeId);
                  }
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  if (!mounted) return;
                  setState(() {});
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _showFrequencyDialog() {
    final current = LocalStorage.getSyncPeriodHours(modeId: _currentModeId);
    final options = [
      {'hours': 1, 'label': 'Setiap 1 jam'},
      {'hours': 3, 'label': 'Setiap 3 jam'},
      {'hours': 6, 'label': 'Setiap 6 jam (Standar Kotatsu)'},
      {'hours': 12, 'label': 'Setiap 12 jam'},
      {'hours': 24, 'label': 'Setiap 24 jam'},
      {'hours': 0, 'label': 'Manual saja (Nonaktif)'},
    ];

    showGlassCompactDialog<void>(
      context: context,
      barrierDismissible: true,
      title: 'Frekuensi Sinkronisasi',
      actions: const [],
      content: Builder(
        builder: (dialogCtx) {
          final theme = Theme.of(dialogCtx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: options.map((opt) {
              final isSelected = current == opt['hours'];
              return ListTile(
                dense: true,
                visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                minVerticalPadding: 2,
                title: Text(
                  opt['label'] as String,
                  style: TextStyle(fontSize: 13, fontWeight: isSelected ? FontWeight.bold : FontWeight.w500),
                ),
                trailing: isSelected ? Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary, size: 18) : null,
                onTap: () async {
                  await LocalStorage.setSyncPeriodHours(opt['hours'] as int, modeId: _currentModeId);
                  if (!dialogCtx.mounted) return;
                  Navigator.pop(dialogCtx);
                  if (!mounted) return;
                  setState(() {});
                },
              );
            }).toList(),
          );
        },
      ),
    );
  }

  Future<void> _triggerSync() async {
    setState(() {
      _isSyncing = true;
      _syncStatusMessage = 'Menghubungkan ke server...';
    });

    final res = await SyncService.syncNow(
      modeId: _currentModeId,
      onProgress: (step) {
        if (mounted) {
          setState(() {
            _syncStatusMessage = step;
          });
        }
      },
    );

    if (mounted) {
      setState(() {
        _isSyncing = false;
        _syncStatusMessage = null;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(behavior: SnackBarBehavior.floating, margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
          content: Text(res.message),
          backgroundColor: res.success ? Colors.green[700] : Colors.red[700],
        ),
      );
    }
  }

  Future<void> _confirmDeleteServerHistory() async {
    final scheme = Theme.of(context).colorScheme;
    final confirm = await showGlassCompactDialog<bool>(
      context: context,
      barrierDismissible: true,
      title: 'Hapus Riwayat di Server?',
      content: Text(
        'Semua riwayat bacaan Anda di server akun cloud dan di perangkat ini akan dihapus secara permanen. Tindakan ini tidak dapat dibatalkan.',
        style: TextStyle(fontSize: 13, height: 1.35, color: scheme.onSurface),
      ),
      actions: [
        GlassCompactDialogAction(
          label: 'Batal',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        GlassCompactDialogAction(
          label: 'Hapus Permanen',
          tintColor: scheme.error,
          foregroundColor: scheme.onError,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );

    if (confirm != true || !mounted) return;

    setState(() {
      _isSyncing = true;
      _syncStatusMessage = 'Menghapus riwayat di server...';
    });

    final res = await SyncService.clearServerHistory(modeId: _currentModeId);

    if (mounted) {
      setState(() {
        _isSyncing = false;
        _syncStatusMessage = null;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(behavior: SnackBarBehavior.floating, margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
          content: Text(res.message),
          backgroundColor: res.success ? Colors.green[700] : Colors.red[700],
        ),
      );
    }
  }

  Future<void> _confirmDeleteServerFavorites() async {
    final scheme = Theme.of(context).colorScheme;
    final confirm = await showGlassCompactDialog<bool>(
      context: context,
      barrierDismissible: true,
      title: 'Hapus Favorit di Server?',
      content: Text(
        'Semua komik favorit Anda di server akun cloud dan di perangkat ini akan dihapus secara permanen. Kategori Anda akan tetap tersimpan. Tindakan ini tidak dapat dibatalkan.',
        style: TextStyle(fontSize: 13, height: 1.35, color: scheme.onSurface),
      ),
      actions: [
        GlassCompactDialogAction(
          label: 'Batal',
          onPressed: () => Navigator.of(context).pop(false),
        ),
        GlassCompactDialogAction(
          label: 'Hapus Permanen',
          tintColor: scheme.error,
          foregroundColor: scheme.onError,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );

    if (confirm != true || !mounted) return;

    setState(() {
      _isSyncing = true;
      _syncStatusMessage = 'Menghapus favorit di server...';
    });

    final res = await SyncService.clearServerFavorites(modeId: _currentModeId);

    if (mounted) {
      setState(() {
        _isSyncing = false;
        _syncStatusMessage = null;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(behavior: SnackBarBehavior.floating, margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
          content: Text(res.message),
          backgroundColor: res.success ? Colors.green[700] : Colors.red[700],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = IosSettingsPalette.of(context);
    final isSyncEnabled = LocalStorage.isSyncEnabled(modeId: _currentModeId);
    final email = LocalStorage.getSyncEmail(modeId: _currentModeId);
    final serverUrl = LocalStorage.getSyncServerUrl(modeId: _currentModeId);
    final lastSyncTime = LocalStorage.getLastSyncTime(modeId: _currentModeId);
    final isSyncFavs = LocalStorage.isSyncFavoritesEnabled(modeId: _currentModeId);
    final isSyncHist = LocalStorage.isSyncHistoryEnabled(modeId: _currentModeId);
    final periodHours = LocalStorage.getSyncPeriodHours(modeId: _currentModeId);

    return IosSettingsScaffold(
      title: 'Sinkronisasi (${_currentMode.name})',
      children: [
        // 1. Account status card
        IosSettingsGroup(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: isSyncEnabled
                              ? const Color(0xFF007AFF).withValues(alpha: 0.16)
                              : const Color(0xFFFF9500).withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isSyncEnabled
                              ? Icons.cloud_done_rounded
                              : CupertinoIcons.cloud_fill,
                          color: isSyncEnabled
                              ? const Color(0xFF007AFF)
                              : const Color(0xFFFF9500),
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    isSyncEnabled
                                        ? (email ?? 'Akun Terhubung')
                                        : 'Belum Masuk Akun',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15.5,
                                      color: palette.titleColor,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    _currentMode.name,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              isSyncEnabled
                                  ? 'Server: $serverUrl'
                                  : 'Masuk akun untuk menyinkronkan data mode ${_currentMode.name}',
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.subtitleColor,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (!isSyncEnabled)
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _openAuthScreen,
                            icon: const Icon(Icons.login_rounded, size: 18),
                            label: const Text('Masuk / Daftar Akun'),
                          ),
                        )
                      else ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () async {
                              final confirm = await showGlassCompactDialog<bool>(
                                context: context,
                                barrierDismissible: true,
                                title: 'Keluar Akun?',
                                content: Text(
                                  'Data lokal mode "${_currentMode.name}" di perangkat Anda tidak akan terhapus, tetapi sinkronisasi akan dihentikan.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.35,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                actions: [
                                  GlassCompactDialogAction(
                                    label: 'Batal',
                                    onPressed: () =>
                                        Navigator.of(context).pop(false),
                                  ),
                                  GlassCompactDialogAction(
                                    label: 'Keluar',
                                    isPrimary: true,
                                    onPressed: () =>
                                        Navigator.of(context).pop(true),
                                  ),
                                ],
                              );
                              if (confirm == true) {
                                await SyncService.logout(modeId: _currentModeId);
                                setState(() {});
                              }
                            },
                            icon: const Icon(Icons.logout_rounded, size: 18),
                            label: const Text('Keluar Akun'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _isSyncing ? null : _triggerSync,
                            icon: _isSyncing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.sync_rounded, size: 18),
                            label: Text(_isSyncing ? 'Proses...' : 'Sinkronkan'),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (_syncStatusMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _syncStatusMessage!,
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 24),

        // 2. Data yang disinkronkan
        const IosSettingsSectionHeader('Data yang Disinkronkan'),
        IosSettingsGroup(
          children: [
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.heart_fill,
                color: Color(0xFFFF2D55),
              ),
              title: 'Favorit & Kategori',
              subtitle: 'Koleksi manga favorit dan kategori folder Anda',
              value: isSyncFavs,
              onChanged: (val) async {
                await LocalStorage.setSyncFavoritesEnabled(val,
                    modeId: _currentModeId);
                setState(() {});
              },
            ),
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.clock_fill,
                color: Color(0xFF5856D6),
              ),
              title: 'Riwayat Bacaan & Progres',
              subtitle: 'Bab terakhir dan posisi halaman yang telah dibaca',
              value: isSyncHist,
              onChanged: (val) async {
                await LocalStorage.setSyncHistoryEnabled(val,
                    modeId: _currentModeId);
                setState(() {});
              },
            ),
          ],
        ),

        const SizedBox(height: 24),

        // 3. Konfigurasi Server & Jadwal
        const IosSettingsSectionHeader('Konfigurasi Server & Waktu'),
        IosSettingsGroup(
          children: [
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: Icons.dns_rounded,
                color: Color(0xFF32ADE6),
              ),
              title: 'Alamat Server',
              subtitle: serverUrl,
              trailing: Icon(
                CupertinoIcons.pencil,
                size: 18,
                color: palette.subtitleColor,
              ),
              onTap: _showServerDialog,
            ),
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.timer,
                color: Color(0xFFFF9500),
              ),
              title: 'Frekuensi Pengecekan',
              subtitle: periodHours > 0
                  ? 'Setiap $periodHours jam'
                  : 'Manual saja (Nonaktif)',
              onTap: _showFrequencyDialog,
            ),
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.arrow_2_circlepath,
                color: Color(0xFF34C759),
              ),
              title: 'Terakhir Disinkronkan',
              subtitle: _formatLastSync(lastSyncTime),
              trailing: const SizedBox.shrink(),
            ),
          ],
        ),

        // 4. Kelola Data Server Sinkronisasi
        if (isSyncEnabled) ...[
          const SizedBox(height: 24),
          IosSettingsSectionHeader(
            'Kelola Data Server Sinkronisasi',
            color: theme.colorScheme.error,
          ),
          IosSettingsGroup(
            children: [
              IosSettingsTile(
                leading: const IosSettingsIconBadge(
                  icon: CupertinoIcons.trash_fill,
                  color: Color(0xFFFF3B30),
                ),
                title: 'Hapus Riwayat di Server',
                titleColor: theme.colorScheme.error,
                subtitle:
                    'Hapus seluruh riwayat bacaan dari cloud server & perangkat ini',
                onTap: _confirmDeleteServerHistory,
              ),
              IosSettingsTile(
                leading: const IosSettingsIconBadge(
                  icon: Icons.heart_broken_rounded,
                  color: Color(0xFFFF3B30),
                ),
                title: 'Hapus Favorit di Server',
                titleColor: theme.colorScheme.error,
                subtitle:
                    'Hapus seluruh komik favorit dari cloud server & perangkat ini',
                onTap: _confirmDeleteServerFavorites,
              ),
            ],
          ),
        ],

        const SizedBox(height: 24),

        // 5. VPS Card Info
        IosSettingsGroup(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const IosSettingsIconBadge(
                        icon: Icons.terminal_rounded,
                        color: Color(0xFF8E8E93),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Dukungan VPS Mandiri (Self-Hosted)',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: palette.titleColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Anda dapat menjalankan server Kotatsu di VPS Anda sendiri menggunakan Docker resmi: "KotatsuApp/kotatsu-syncserver". Masukkan alamat IP/Domain VPS Anda di menu Alamat Server di atas.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.subtitleColor,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}
