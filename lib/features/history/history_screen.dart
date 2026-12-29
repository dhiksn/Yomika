import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../shared/widgets/cached_cover.dart';
import '../../shared/widgets/manga_card_badges.dart';
import '../../shared/models/chapter.dart';
import '../../shared/models/manga_item.dart';
import '../../core/storage/local_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/empty_view.dart';
import '../../shared/widgets/glass_modal_style.dart';
import '../../shared/widgets/glass_more_menu.dart';
import '../../shared/widgets/shimmer_loading.dart';
import '../../shared/widgets/kotatsu_search_bar.dart';
import '../../shared/widgets/visible_listenable_builder.dart';
import '../details/manga_details_screen.dart';
import '../reader/manga_reader_screen.dart';
import '../settings/settings_screen.dart';
import '../../core/services/sync_service.dart';
import '../content_mode/content_mode_dialog.dart';
import '../content_mode/transfer_manga_dialog.dart';
import '../feed/feed_provider.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => HistoryScreenState();
}

class HistoryScreenState extends State<HistoryScreen> {
  final Set<String> _selectedSlugs = {};
  late String _sortOrder;
  late bool _isGroupingEnabled;
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<bool> _isFabExtended = ValueNotifier<bool>(true);
  double _lastScrollOffset = 0.0;
  static const double _fabDirectionDelta = 4.0;
  bool _filterUnread = false;
  bool _filterNotFavorited = false;

  /// Reset scroll ke atas tanpa animasi — sama seperti resetToFirstTab di FavoritesScreen.
  /// Dipanggil dari MainScreen saat user berpindah kembali ke tab Riwayat.
  Future<void> _refreshHistoryFavorites(BuildContext context) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final notifier = container.read(feedUpdateProvider.notifier);
    final currentState = container.read(feedUpdateProvider);
    final messenger = ScaffoldMessenger.of(context);

    if (currentState.isChecking) {
      messenger.showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.only(left: 16, right: 16, bottom: 16),
          content: Text('Pemeriksaan bab baru sedang berjalan...'),
        ),
      );
      return;
    }

    final modeId = LocalStorage.getActiveContentModeId();
    final historySlugs = LocalStorage.getHistory(modeId: modeId)
        .map((h) => (h['slug'] as String?)?.trim() ?? '')
        .where((s) => s.isNotEmpty)
        .toSet();
    final favCount = LocalStorage.getSortedFavorites(modeId: modeId)
        .where((f) => historySlugs.contains((f['slug'] as String?)?.trim() ?? ''))
        .length;

    if (favCount == 0) {
      messenger.showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.only(left: 16, right: 16, bottom: 16),
          content: Text('Tidak ada komik favorit di riwayat untuk diperiksa.'),
        ),
      );
      return;
    }

    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
        content: Text('Memeriksa bab baru untuk $favCount komik favorit di riwayat...'),
      ),
    );

    final found = await notifier.checkHistoryFavoritesForUpdates(modeId: modeId);
    if (!mounted) return;
    _metaCache.clear();
    setState(() {});
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
        content: Text(
          found > 0
              ? 'Ditemukan $found komik dengan bab belum dibaca di menu Umpan.'
              : 'Tidak ada bab yang belum dibaca pada komik favorit di riwayat.',
        ),
      ),
    );
  }

  void scrollToTop() {
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.jumpTo(0);
    }
    _lastScrollOffset = 0.0;
    if (!_isFabExtended.value) {
      _isFabExtended.value = true;
    }
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final offset = _scrollController.offset;
    if (offset <= 16.0) {
      _lastScrollOffset = offset;
      if (!_isFabExtended.value) {
        _isFabExtended.value = true;
      }
      return;
    }
    final delta = offset - _lastScrollOffset;
    if (delta.abs() < _fabDirectionDelta) return;
    _lastScrollOffset = offset;
    final shouldExtend = delta < 0; // scroll ke atas -> extend, ke bawah -> collapse
    if (_isFabExtended.value != shouldExtend) {
      _isFabExtended.value = shouldExtend;
    }
  }

  String _itemKey(Map<String, dynamic> item) {
    final src = item['source'] as String? ?? '';
    final slug = item['slug'] as String? ?? '';
    return src.isNotEmpty ? '$src::$slug' : slug;
  }

  /// Pre-computed per-item badge data (isFavorite, unread, progress).
  /// Computed once per data change and reused across scroll frames so the
  /// itemBuilder never queries LocalStorage synchronously while scrolling.
  final Map<String, _HistoryMeta> _metaCache = {};

  _HistoryMeta _metaFor(Map<String, dynamic> item) {
    final key = _itemKey(item);
    final cached = _metaCache[key];
    if (cached != null) return cached;
    final slug = item['slug'] as String? ?? '';
    final src = item['source'] as String?;
    final meta = _HistoryMeta(
      isFavorite: slug.isNotEmpty && LocalStorage.isFavorite(slug, source: src),
      unread: LocalStorage.getMangaUnreadNewChaptersCount(slug, source: src),
      progress: LocalStorage.getHistoryProgress(slug, source: src),
    );
    _metaCache[key] = meta;
    return meta;
  }

  /// Most-recently-read history item (highest `updatedAt`), equivalent to
  /// `getHistory(sortOrder: 'last_read').firstOrNull` but derived from an
  /// already-fetched list to avoid a second full box scan on every rebuild.
  Map<String, dynamic>? _mostRecentRead(Iterable<Map<String, dynamic>> items) {
    Map<String, dynamic>? lastRead;
    int maxTs = -1;
    for (final it in items) {
      final ts = (it['updatedAt'] as int?) ?? 0;
      if (ts > maxTs) {
        maxTs = ts;
        lastRead = it;
      }
    }
    return lastRead;
  }

  static const _idMonths = [
    '',
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember'
  ];

  @override
  void initState() {
    super.initState();
    _sortOrder = LocalStorage.getHistorySort();
    _isGroupingEnabled = LocalStorage.isHistoryGroupingEnabled();
    _scrollController.addListener(_onScrollChanged);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScrollChanged);
    _scrollController.dispose();
    _isFabExtended.dispose();
    super.dispose();
  }

  bool _isAllSelected(List<Map<String, dynamic>> all) {
    if (all.isEmpty) return false;
    return all.every((item) => _selectedSlugs.contains(_itemKey(item)));
  }

  void _toggleSelectAll(List<Map<String, dynamic>> all) {
    setState(() {
      if (_isAllSelected(all)) {
        _selectedSlugs.clear();
      } else {
        for (final item in all) {
          final key = _itemKey(item);
          if (key.isNotEmpty) _selectedSlugs.add(key);
        }
      }
    });
  }

  void _toggleSelection(String slug) {
    if (slug.isEmpty) return;
    setState(() {
      if (_selectedSlugs.contains(slug)) {
        _selectedSlugs.remove(slug);
      } else {
        _selectedSlugs.add(slug);
      }
    });
  }

  void _exitSelectionMode() {
    if (_selectedSlugs.isNotEmpty) {
      setState(() => _selectedSlugs.clear());
    }
  }

  String _getSortLabel(String sort) {
    switch (sort) {
      case 'long_ago_read':
        return 'Sudah lama dibaca';
      case 'newest':
        return 'Baru ditambahkan';
      case 'oldest':
        return 'Paling lama';
      case 'progress':
        return 'Progres';
      case 'unread':
        return 'Belum selesai';
      case 'title_asc':
        return 'Nama (A - Z)';
      case 'title_desc':
        return 'Nama (Z - A)';
      case 'last_read':
      default:
        return 'Terakhir dibaca';
    }
  }

  PopupMenuItem<String> _buildSortMenuItem(String value, String label) {
    final isSelected = _sortOrder == value;
    final theme = Theme.of(context);
    return PopupMenuItem<String>(
      value: value,
      height: 40,
      child: Row(
        children: [
          Icon(
            isSelected ? Icons.check_rounded : Icons.radio_button_unchecked,
            size: 18,
            color: isSelected ? theme.colorScheme.primary : Colors.transparent,
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
              color: isSelected ? theme.colorScheme.primary : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubheader(BuildContext context, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 16, top: 4, bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildChip(
                    label: 'Belum dibaca',
                    icon: _filterUnread ? Icons.close : Icons.auto_stories_outlined,
                    selected: _filterUnread,
                    theme: theme,
                    onTap: () => setState(() => _filterUnread = !_filterUnread),
                  ),
                  const SizedBox(width: 8),
                  _buildChip(
                    label: 'Belum di favorit',
                    icon: _filterNotFavorited ? Icons.close : Icons.favorite_border_rounded,
                    selected: _filterNotFavorited,
                    theme: theme,
                    onTap: () => setState(() => _filterNotFavorited = !_filterNotFavorited),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 34,
            width: 34,
            child: Material(
              color: theme.colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(8),
              clipBehavior: Clip.antiAlias,
              child: PopupMenuButton<String>(
                tooltip: 'Urutkan: ${_getSortLabel(_sortOrder)}',
                offset: const Offset(0, 36),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                initialValue: _sortOrder,
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.swap_vert_rounded,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                onSelected: (val) {
                  setState(() {
                    _sortOrder = val;
                  });
                  LocalStorage.setHistorySort(_sortOrder);
                },
                itemBuilder: (ctx) => [
                  _buildSortMenuItem('last_read', 'Terakhir dibaca'),
                  _buildSortMenuItem('long_ago_read', 'Sudah lama dibaca'),
                  _buildSortMenuItem('newest', 'Baru ditambahkan'),
                  _buildSortMenuItem('oldest', 'Paling lama ditambahkan'),
                  _buildSortMenuItem('progress', 'Progres tertinggi'),
                  _buildSortMenuItem('unread', 'Belum selesai dibaca'),
                  _buildSortMenuItem('title_asc', 'Berdasarkan nama (A - Z)'),
                  _buildSortMenuItem('title_desc', 'Berdasarkan nama (Z - A)'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChip({
    required String label,
    required IconData icon,
    required bool selected,
    required ThemeData theme,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected
          ? theme.colorScheme.secondaryContainer
          : theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected
                    ? theme.colorScheme.onSecondaryContainer
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected
                      ? theme.colorScheme.onSecondaryContainer
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _applyFilters(List<Map<String, dynamic>> items) {
    if (!_filterUnread && !_filterNotFavorited) return items;

    return items.where((item) {
      if (_filterUnread) {
        final percentVal = (item['percent'] as num?)?.toDouble() ?? 0.0;
        final totalChs = (item['totalChapters'] as num?)?.toInt() ?? 0;
        final chNum = (item['chapterNumber'] as num?)?.toInt() ?? 0;
        // Belum selesai: percent < 0.999 ATAU masih ada chapter tersisa
        final isCompleted = percentVal >= 0.999 && (totalChs == 0 || chNum >= totalChs);
        if (isCompleted) return false;
      }
      if (_filterNotFavorited) {
        final slug = item['slug'] as String? ?? '';
        final src = item['source'] as String?;
        if (slug.isEmpty || LocalStorage.isFavorite(slug, source: src)) return false;
      }
      return true;
    }).toList();
  }

  Map<String, List<Map<String, dynamic>>> _groupItems(List<Map<String, dynamic>> items) {
    if (_sortOrder == 'progress' || _sortOrder == 'unread') {
      return _groupByProgress(items);
    } else if (_sortOrder == 'newest' || _sortOrder == 'oldest') {
      return _groupByDate(items, isCreatedAt: true);
    } else {
      return _groupByDate(items, isCreatedAt: false);
    }
  }

  Map<String, List<Map<String, dynamic>>> _groupByProgress(List<Map<String, dynamic>> items) {
    final Map<String, List<Map<String, dynamic>>> groups = {};

    for (final item in items) {
      final slug = item['slug'] as String? ?? '';
      final double pct = LocalStorage.getHistoryProgress(
        slug,
        source: item['source'] as String?,
      );

      final String label;
      if (pct >= 0.999) {
        label = 'Selesai';
      } else if (pct > 0.01) {
        label = 'Dibaca';
      } else {
        label = 'Direncanakan';
      }

      groups.putIfAbsent(label, () => []).add(item);
    }
    return groups;
  }

  Map<String, List<Map<String, dynamic>>> _groupByDate(
      List<Map<String, dynamic>> items, {required bool isCreatedAt}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final Map<String, List<Map<String, dynamic>>> groups = {};

    for (final item in items) {
      final field = isCreatedAt ? (item['createdAt'] ?? item['updatedAt']) : item['updatedAt'];
      final ts = (field as num?)?.toInt() ?? 0;
      if (ts <= 0) {
        groups.putIfAbsent('Tidak diketahui', () => []).add(item);
        continue;
      }
      final dt = DateTime.fromMillisecondsSinceEpoch(ts);
      final day = DateTime(dt.year, dt.month, dt.day);
      final diff = today.difference(day).inDays;

      final String label;
      if (diff <= 0) {
        label = 'Hari ini';
      } else if (diff == 1) {
        label = 'Kemarin';
      } else if (diff < 6) {
        label = '$diff hari yang lalu';
      } else {
        final monthName = (dt.month >= 1 && dt.month <= 12) ? _idMonths[dt.month] : '${dt.month}';
        if (dt.year == now.year) {
          label = '${dt.day} $monthName';
        } else {
          label = '${dt.day} $monthName ${dt.year}';
        }
      }

      groups.putIfAbsent(label, () => []).add(item);
    }
    return groups;
  }

  void _openDetail(Map<String, dynamic> item) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MangaDetailsScreen(
          slug: item['slug'] as String? ?? '',
          source: item['source'] as String? ?? LocalStorage.getActiveSource(),
          title: item['title'] as String?,
          cover: item['cover'] as String?,
          origin: 'history',
        ),
      ),
    );
  }

  void _openReader(Map<String, dynamic> item) {
    final rawSlug = item['slug'] as String? ?? '';
    final cleanSlug = rawSlug.trim().replaceAll(RegExp(r'^/+|/+$'), '').replaceFirst(RegExp(r'^manga/', caseSensitive: false), '').replaceAll(RegExp(r'^/+|/+$'), '');
    final chapterSlug = item['chapterSlug'] as String? ?? '';
    final chapterTitle = item['chapterTitle'] as String? ?? '';
    if (chapterSlug.isEmpty) return;

    final isHashId = int.tryParse(chapterSlug) != null && chapterSlug.length >= 8;
    final chapter = Chapter(
      chapter: chapterSlug,
      title: chapterTitle.isNotEmpty
          ? chapterTitle
          : (isHashId ? 'Memuat bab...' : 'Chapter $chapterSlug'),
      slug: chapterSlug,
    );

    final rawHeights = item['pageHeights'];
    Map<int, double>? savedHeights;
    if (rawHeights is Map) {
      savedHeights = {};
      rawHeights.forEach((k, v) {
        final idx = int.tryParse(k.toString());
        final h = (v as num?)?.toDouble();
        if (idx != null && h != null) savedHeights![idx] = h;
      });
    }
    final savedRatio = (item['pageOffsetRatio'] as num?)?.toDouble();
    final savedPage = (item['page'] as num?)?.toInt() ?? 1;
    final savedTotalPages = (item['totalPages'] as num?)?.toInt() ?? 1;
    final savedPercent = (item['percent'] as num?)?.toDouble() ?? 0.0;
    // startAtEnd hanya kalau chapter ini benar-benar selesai (page >= totalPages),
    // bukan berdasarkan percent manga keseluruhan yang bisa menyesatkan. Percent
    // 1.0 tetap dipakai: record lama bisa menyimpan percent 1.0 dengan page yang
    // tertinggal beberapa halaman, dan "Lanjut" harus tetap mendarat di ujung.
    final isCompleted = savedTotalPages > 1 &&
        (savedPage >= savedTotalPages || savedPercent >= 0.999);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MangaReaderScreen(
          mangaSlug: cleanSlug.isNotEmpty ? cleanSlug : rawSlug,
          mangaTitle: item['title'] as String? ?? '',
          source: item['source'] as String? ?? LocalStorage.getActiveSource(),
          cover: item['cover'] as String?,
          chapters: [chapter],
          initialChapter: chapter,
          initialPage: (item['page'] as num?)?.toInt() ?? 1,
          initialPageOffset: (item['pageOffset'] as num?)?.toDouble() ?? 0,
          initialScrollOffset: (item['scrollOffset'] as num?)?.toDouble() ?? 0,
          initialPageHeights: savedHeights,
          initialPageOffsetRatio: savedRatio,
          startAtEnd: isCompleted,
          origin: 'history',
        ),
      ),
    );
  }

  void _confirmDeleteSelected(BuildContext context) {
    if (_selectedSlugs.isEmpty) return;
    final count = _selectedSlugs.length;
    final isSyncActive = LocalStorage.isSyncLoggedIn() && LocalStorage.isSyncEnabled();
    bool deleteFromServer = isSyncActive;

    showGlassCompactDialogFrame<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => GlassCompactDialogFrame(
          title: 'Hapus Riwayat',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(count == 1
                  ? 'Hapus 1 manga dari riwayat membaca?'
                  : 'Hapus $count manga dari riwayat membaca?',
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(ctx).colorScheme.onSurface,
                  )),
              if (isSyncActive) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: deleteFromServer,
                  onChanged: (val) {
                    setDialogState(() => deleteFromServer = val ?? false);
                  },
                  title: const Text(
                    'Hapus juga dari server akun sinkronisasi',
                    style: TextStyle(fontSize: 13),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ],
          ),
          actions: [
            GlassCompactDialogAction(
              label: 'Batal',
              onPressed: () => Navigator.pop(ctx),
            ),
            GlassCompactDialogAction(
              label: 'Hapus',
              isDestructive: true,
              onPressed: () async {
                Navigator.pop(ctx);
                final toDelete = Set<String>.from(_selectedSlugs);
                _exitSelectionMode();
                final currentModeId = LocalStorage.getActiveContentModeId();
                for (final rawKey in toDelete) {
                  String slug = rawKey;
                  String? source;
                  if (rawKey.contains('::')) {
                    final parts = rawKey.split('::');
                    source = parts[0];
                    slug = parts.sublist(1).join('::');
                  }
                  await LocalStorage.deleteHistoryItem(
                    slug,
                    source: source,
                    recordTombstone: deleteFromServer,
                    modeId: currentModeId,
                  );
                }
                if (deleteFromServer) {
                  await SyncService.syncNow(modeId: currentModeId);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void _confirmClearHistory(BuildContext context) {
    final isSyncActive = LocalStorage.isSyncLoggedIn() && LocalStorage.isSyncEnabled();
    bool deleteFromServer = isSyncActive;
    showGlassCompactDialogFrame<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => GlassCompactDialogFrame(
          title: 'Hapus Riwayat',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Hapus semua riwayat membaca?',
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(ctx).colorScheme.onSurface,
                  )),
              if (isSyncActive) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: deleteFromServer,
                  onChanged: (val) {
                    setDialogState(() => deleteFromServer = val ?? false);
                  },
                  title: const Text(
                    'Hapus juga dari server akun sinkronisasi',
                    style: TextStyle(fontSize: 13),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ],
          ),
          actions: [
            GlassCompactDialogAction(
              label: 'Batal',
              onPressed: () => Navigator.pop(ctx),
            ),
            GlassCompactDialogAction(
              label: 'Hapus',
              isDestructive: true,
              onPressed: () async {
                Navigator.pop(ctx);
                final currentModeId = LocalStorage.getActiveContentModeId();
                if (deleteFromServer) {
                  await SyncService.clearServerHistory(modeId: currentModeId);
                } else {
                  await LocalStorage.clearHistory(modeId: currentModeId);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _transferSelected(BuildContext context) async {
    if (_selectedSlugs.isEmpty) return;
    // _selectedSlugs berisi composite key 'source::slug' — ekstrak pure slug untuk dialog
    final toTransfer = _selectedSlugs.map((rawKey) {
      if (rawKey.contains('::')) {
        return rawKey.split('::').sublist(1).join('::');
      }
      return rawKey;
    }).toSet().toList();
    if (toTransfer.isEmpty) return;
    final res = await showTransferMultipleMangaDialog(context, slugs: toTransfer);
    if (res == true && mounted) {
      _exitSelectionMode();
    }
  }

  Future<String?> _promptNewCategory(BuildContext context) async {
    final controller = TextEditingController();
    return showGlassCompactDialog<String>(
      context: context,
      barrierDismissible: true,
      title: 'Kategori Baru',
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Nama Kategori',
          hintText: 'Misal: Manhwa, Favorit...',
        ),
      ),
      actions: [
        GlassCompactDialogAction(
          label: 'Batal',
          onPressed: () => Navigator.of(context).pop(),
        ),
        GlassCompactDialogAction(
          label: 'Buat',
          isPrimary: true,
          onPressed: () {
            final text = controller.text.trim();
            Navigator.of(context).pop(text.isNotEmpty ? text : null);
          },
        ),
      ],
    );
  }

  void _showAddToCategoryDialog(BuildContext context) {
    if (_selectedSlugs.isEmpty) return;
    final theme = Theme.of(context);
    final categories = LocalStorage.getFavoriteCategories();
    String selectedCategory = categories.isNotEmpty ? categories.first : '';

    showGlassCompactDialogFrame<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final allCats = LocalStorage.getFavoriteCategories();

            return GlassCompactDialogFrame(
              title: 'Tambahkan ke Kategori',
              content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_selectedSlugs.length} komik dipilih',
                      style: TextStyle(
                        fontSize: 13,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (allCats.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Belum ada kategori tujuan. Silakan buat kategori baru terlebih dahulu.',
                          style: TextStyle(
                            fontSize: 13,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(ctx).height * 0.4,
                        ),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: allCats.map((cat) {
                              final isSelected = selectedCategory == cat;
                              final count = LocalStorage.getFavorites(
                                category: cat,
                              ).length;
                              // ignore: deprecated_member_use
                              return RadioListTile<String>(
                                value: cat,
                                // ignore: deprecated_member_use
                                groupValue: selectedCategory,
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                title: Text(
                                  cat,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                ),
                                secondary: count > 0
                                    ? Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: theme
                                              .colorScheme
                                              .surfaceContainerHighest,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Text(
                                          '$count',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                        ),
                                      )
                                    : null,
                                // ignore: deprecated_member_use
                                onChanged: (val) {
                                  if (val != null) {
                                    setDialogState(
                                      () => selectedCategory = val,
                                    );
                                  }
                                },
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    const Divider(height: 16),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text(
                        'Buat Kategori Baru',
                        style: TextStyle(fontSize: 13),
                      ),
                      onPressed: () async {
                        final newCat = await _promptNewCategory(ctx);
                        if (newCat != null && newCat.isNotEmpty) {
                          await LocalStorage.addFavoriteCategory(newCat);
                          setDialogState(() {
                            selectedCategory = newCat;
                          });
                        }
                      },
                    ),
                  ],
              ),
              actions: [
                GlassCompactDialogAction(
                  label: 'Batal',
                  onPressed: () => Navigator.pop(ctx),
                ),
                GlassCompactDialogAction(
                  label: 'Tambahkan',
                  isPrimary: true,
                  onPressed: (selectedCategory.isEmpty ||
                          !allCats.contains(selectedCategory))
                      ? null
                      : () async {
                          Navigator.pop(ctx);
                          final toAdd = Set<String>.from(_selectedSlugs);
                          final historyByKey = <String, Map<String, dynamic>>{
                            for (final item in LocalStorage.getHistory())
                              _itemKey(item): item,
                          };
                          _exitSelectionMode();

                          for (final rawKey in toAdd) {
                            final item = historyByKey[rawKey];
                            String slug = item?['slug'] as String? ?? rawKey;
                            String source = item?['source'] as String? ?? '';
                            if (item == null && rawKey.contains('::')) {
                              final parts = rawKey.split('::');
                              source = parts[0];
                              slug = parts.sublist(1).join('::');
                            }
                            if (slug.isEmpty) continue;

                            final existingFav = LocalStorage.getFavorite(
                              slug,
                              source: source.isNotEmpty ? source : null,
                            );
                            if (existingFav != null) {
                              final existingCats = <String>[];
                              if (existingFav['categories'] is List) {
                                existingCats.addAll(
                                  (existingFav['categories'] as List)
                                      .map((e) => e.toString())
                                      .where((s) => s.isNotEmpty),
                                );
                              } else if (existingFav['category'] is String &&
                                  (existingFav['category'] as String)
                                      .isNotEmpty &&
                                  existingFav['category'] != 'Semua' &&
                                  existingFav['category'] != 'Semua kesukaan') {
                                existingCats.add(
                                  existingFav['category'] as String,
                                );
                              }
                              if (!existingCats.contains(selectedCategory)) {
                                existingCats.add(selectedCategory);
                              }
                              await LocalStorage.updateFavoriteCategories(
                                slug,
                                existingCats,
                                source: source.isNotEmpty ? source : null,
                              );
                            } else {
                              await LocalStorage.saveFavorite(
                                slug: slug,
                                title: (item?['title'] as String?) ?? slug,
                                cover: item?['cover'] as String?,
                                source: source,
                                category: selectedCategory,
                                categories: [selectedCategory],
                                type: item?['type'] as String?,
                                latestChapter:
                                    item?['lastChapterTitle'] as String?,
                              );
                            }
                          }

                          final currentModeId =
                              LocalStorage.getActiveContentModeId();
                          if (LocalStorage.isSyncEnabled(
                            modeId: currentModeId,
                          )) {
                            await SyncService.syncNow(modeId: currentModeId);
                          }

                          if (mounted && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  '${toAdd.length} komik ditambahkan ke kategori "$selectedCategory"',
                                ),
                                behavior: SnackBarBehavior.floating,
                                duration: const Duration(seconds: 3),
                              ),
                            );
                          }
                        },
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildSelectionHeader(
      BuildContext context, List<Map<String, dynamic>> all, ThemeData theme) {
    final allSelected = _isAllSelected(all);

    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 16, top: 8, bottom: 4),
      child: Container(
        height: 48,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Row(
          children: [
            const SizedBox(width: 4),
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 22),
              tooltip: 'Batal',
              onPressed: _exitSelectionMode,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                '${_selectedSlugs.length} dipilih',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
            IconButton(
              icon: Icon(
                allSelected
                    ? Icons.deselect_rounded
                    : Icons.select_all_rounded,
                size: 22,
              ),
              visualDensity: VisualDensity.compact,
              tooltip: allSelected ? 'Batal pilih semua' : 'Pilih semua',
              onPressed: () => _toggleSelectAll(all),
            ),
            IconButton(
              icon: const Icon(
                Icons.folder_outlined,
                size: 22,
              ),
              visualDensity: VisualDensity.compact,
              tooltip: 'Tambahkan ke kategori',
              onPressed: () => _showAddToCategoryDialog(context),
            ),
            IconButton(
              icon: const Icon(
                Icons.drive_file_move_outlined,
                size: 22,
              ),
              visualDensity: VisualDensity.compact,
              tooltip: 'Pindahkan ke mode lain',
              onPressed: () => _transferSelected(context),
            ),
            IconButton(
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 22,
                color: theme.colorScheme.error,
              ),
              visualDensity: VisualDensity.compact,
              tooltip: 'Hapus dari riwayat',
              onPressed: () => _confirmDeleteSelected(context),
            ),
          const SizedBox(width: 6),
        ],
      ),
    ),
  );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return PopScope(
      canPop: _selectedSlugs.isEmpty,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          _exitSelectionMode();
        }
      },
      child: VisibleListenableBuilder(
        listenable: Listenable.merge([
          LocalStorage.listenHistory(),
          LocalStorage.listenFavorites(),
          LocalStorage.listenContentMode(),
          LocalStorage.listenSettings(keys: const ['floating_nav_enabled']),
        ]),
        builder: (context, child) {
          // Underlying data changed — invalidate pre-computed badge metadata
          // so it is lazily recomputed (once per item, not per scroll frame).
          _metaCache.clear();
          final all = LocalStorage.getHistory(sortOrder: _sortOrder);
          final filtered = _applyFilters(all);
          final lastRead = _mostRecentRead(all);

          return Scaffold(
            resizeToAvoidBottomInset: false,
            // FAB sits above the floating navbar automatically
            floatingActionButton: _selectedSlugs.isNotEmpty
                ? null
                : (lastRead != null
                    ? Padding(
                        // Floating navbar overlays the body (height 64 + bottom 12 + gap 8).
                        // Docked navbar sits in Scaffold.bottomNavigationBar so no extra offset is needed.
                        padding: EdgeInsets.only(
                          bottom: LocalStorage.isFloatingNavEnabled() ? 84 : 0,
                        ),
                        child: ValueListenableBuilder<bool>(
                          valueListenable: _isFabExtended,
                          builder: (context, isExtended, _) {
                            return _ContinueFab(
                              isExtended: isExtended,
                              onPressed: () => _openReader(lastRead),
                            );
                          },
                        ),
                      )
                    : null),
            floatingActionButtonLocation:
                FloatingActionButtonLocation.endFloat,
            body: SafeArea(
              child: Column(
                children: [
                  if (_selectedSlugs.isNotEmpty)
                    _buildSelectionHeader(context, filtered, theme)
                  else ...[
                    KotatsuSearchBar(
                      trailingMenu: GlassMoreMenu<String>(
                        iconSize: 20,
                        menuWidth: 220,
                        items: const [
                          GlassMoreMenuItem(
                            value: 'refresh',
                            label: 'Refresh bab baru',
                            icon: Icons.refresh_rounded,
                          ),
                          GlassMoreMenuItem(
                            value: 'content_mode',
                            label: 'Mode Konten',
                            icon: Icons.dashboard_customize_outlined,
                          ),
                          GlassMoreMenuItem(
                            value: 'clear',
                            label: 'Hapus riwayat',
                            icon: Icons.delete_outline_rounded,
                          ),
                          GlassMoreMenuItem(
                            value: 'settings',
                            label: 'Pengaturan',
                            icon: Icons.settings_outlined,
                          ),
                        ],
                        onSelected: (val) {
                          if (val == 'refresh') {
                            _refreshHistoryFavorites(context);
                          } else if (val == 'content_mode') {
                            showContentModeDialog(context);
                          } else if (val == 'settings') {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const SettingsScreen()),
                            );
                          } else if (val == 'clear') {
                            _confirmClearHistory(context);
                          }
                        },
                      ),
                    ),
                    if (all.isNotEmpty)
                      _buildSubheader(context, theme),
                  ],
                  Expanded(
                    child: _buildList(context, filtered, theme),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildList(BuildContext context, List<Map<String, dynamic>> filtered,
      ThemeData theme) {
    if (filtered.isEmpty) {
      final hasActiveFilter = _filterUnread || _filterNotFavorited;
      return EmptyView(
        icon: hasActiveFilter ? Icons.filter_list_off_rounded : Icons.history_rounded,
        title: hasActiveFilter ? 'Tidak Ada Hasil' : 'Riwayat Kosong',
        subtitle: hasActiveFilter
            ? 'Tidak ada manga yang sesuai dengan filter ini.'
            : 'Manga yang pernah kamu baca akan muncul di sini.',
      );
    }

    final canGroup = _isGroupingEnabled &&
        _sortOrder != 'title_asc' &&
        _sortOrder != 'title_desc';

    if (!canGroup) {
      return GridView.builder(
        controller: _scrollController,
        scrollCacheExtent: const ScrollCacheExtent.pixels(400),
        addAutomaticKeepAlives: false,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          childAspectRatio: 0.58,
          crossAxisSpacing: 11,
          mainAxisSpacing: 12,
        ),
        itemCount: filtered.length,
        itemBuilder: (context, index) {
          final item = filtered[index];
          final key = _itemKey(item);
          final isSelected = _selectedSlugs.contains(key);
          final meta = _metaFor(item);
          return _HistoryCard(
            item: item,
            isSelected: isSelected,
            isFavorite: meta.isFavorite,
            unreadCount: meta.unread,
            precomputedProgress: meta.progress,
            onTap: () {
              if (_selectedSlugs.isNotEmpty) {
                _toggleSelection(key);
              } else {
                _openDetail(item);
              }
            },
            onLongPress: () {
              _toggleSelection(key);
            },
          );
        },
      );
    }

    final groups = _groupItems(filtered);
    final groupKeys = groups.keys.toList();

    return CustomScrollView(
      controller: _scrollController,
      scrollCacheExtent: const ScrollCacheExtent.pixels(400),
      slivers: [
        for (final label in groupKeys) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                childAspectRatio: 0.58,
                crossAxisSpacing: 11,
                mainAxisSpacing: 12,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, ii) {
                  final item = groups[label]![ii];
                  final key = _itemKey(item);
                  final isSelected = _selectedSlugs.contains(key);
                  final meta = _metaFor(item);
                  return _HistoryCard(
                    item: item,
                    isSelected: isSelected,
                    isFavorite: meta.isFavorite,
                    unreadCount: meta.unread,
                    precomputedProgress: meta.progress,
                    onTap: () {
                      if (_selectedSlugs.isNotEmpty) {
                        _toggleSelection(key);
                      } else {
                        _openDetail(item);
                      }
                    },
                    onLongPress: () {
                      _toggleSelection(key);
                    },
                  );
                },
                childCount: groups[label]!.length,
                addAutomaticKeepAlives: false,
              ),
            ),
          ),
        ],
        const SliverPadding(padding: EdgeInsets.only(bottom: 96)),
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool? isFavorite;
  final int? unreadCount;
  // Pre-computed by parent to avoid re-querying LocalStorage in every build
  final double? precomputedProgress;

  const _HistoryCard({
    required this.item,
    required this.isSelected,
    required this.onTap,
    required this.onLongPress,
    this.isFavorite,
    this.unreadCount,
    this.precomputedProgress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rawTitle = item['title'] as String? ?? 'Tanpa Judul';
    final title = MangaItem.formatTitleFromSlug(rawTitle);
    final cover = item['cover'] as String?;
    final slug = item['slug'] as String? ?? '';
    final src = item['source'] as String?;
    // Use pre-computed values when available to avoid redundant LocalStorage queries
    final isFav = isFavorite ?? (slug.isNotEmpty && LocalStorage.isFavorite(slug, source: src));
    final unreadUpdates = unreadCount ?? LocalStorage.getMangaUnreadNewChaptersCount(slug, source: src);
    final double progress = precomputedProgress ?? LocalStorage.getHistoryProgress(slug, source: src);

    return InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 13 / 18,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Cover
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                    child: cover != null && cover.isNotEmpty
                        ? CachedCover(
                            imageUrl: cover,
                            source: item['source'] as String?,
                            slug: slug,
                            fit: BoxFit.cover,
                            fadeInDuration: Duration.zero,
                            fadeOutDuration: Duration.zero,
                            filterQuality: FilterQuality.low,
                            placeholder: (ctx, url) =>
                                const MangaCardCoverShimmer())
                        : Container(
                            color: theme.colorScheme.surfaceContainerHigh,
                            child: const Center(
                                child: Icon(Icons.menu_book, size: 28))),
                  ),

                  // Top Left: Selection overlay (when in selection mode) or Favorite Heart badge
                  if (isSelected)
                    ClipRRect(
                      borderRadius:
                          BorderRadius.circular(AppTheme.cardRadius),
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: theme.colorScheme.primary,
                            width: 2.5,
                          ),
                          borderRadius:
                              BorderRadius.circular(AppTheme.cardRadius),
                          color: theme.colorScheme.primary.withValues(alpha: 0.25),
                        ),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: theme.colorScheme.primary,
                              ),
                              child: const Icon(
                                Icons.check_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  else if (unreadUpdates > 0 || isFav)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (unreadUpdates > 0) ...[
                            NewChaptersBadge(count: unreadUpdates),
                            if (isFav) const SizedBox(width: 4),
                          ],
                          if (isFav) const FavoriteBadge(),
                        ],
                      ),
                    ),

                  // Top Right: Progress badge — matching Kotatsu Redo (Material 3 Expressive ProgressDrawable)
                  if (progress > 0)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: ReadingProgressBadge(progress: progress),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
                fontSize: 12.0,
                height: 1.2,
              ),
            ),
          ],
        ),
    );
  }
}

/// Simple container for pre-computed per-item badge data.
class _HistoryMeta {
  final bool isFavorite;
  final int unread;
  final double progress;

  const _HistoryMeta({
    required this.isFavorite,
    required this.unread,
    required this.progress,
  });
}

/// FAB-style "Lanjut" button — floats above navbar bottom-right.
/// Menyusut mulus dari kiri ke kanan saat daftar di-scroll dari posisi paling atas,
/// dan melebar kembali hanya ketika daftar kembali ke paling atas.
class _ContinueFab extends StatefulWidget {
  final VoidCallback onPressed;
  final bool isExtended;

  const _ContinueFab({
    required this.onPressed,
    this.isExtended = true,
  });

  @override
  State<_ContinueFab> createState() => _ContinueFabState();
}

class _ContinueFabState extends State<_ContinueFab>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curved;
  late final Animation<Offset> _textSlide;
  late final Animation<double> _textOpacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      reverseDuration: const Duration(milliseconds: 260),
      value: widget.isExtended ? 1.0 : 0.0,
    );
    _curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
    _textSlide = Tween<Offset>(
      begin: const Offset(0.28, 0.0),
      end: Offset.zero,
    ).animate(_curved);
    _textOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.18, 1.0, curve: Curves.easeOut),
        reverseCurve: const Interval(0.0, 0.72, curve: Curves.easeIn),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant _ContinueFab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isExtended != widget.isExtended) {
      if (widget.isExtended) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fgColor = theme.colorScheme.onPrimaryContainer;

    final iconWidget = Icon(
      Icons.auto_stories_rounded,
      size: 26,
      color: fgColor,
    );

    final labelWidget = Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Text(
        'Lanjut',
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.clip,
        style: theme.textTheme.titleSmall?.copyWith(
          color: fgColor,
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
      ),
    );

    return RepaintBoundary(
      child: Material(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(28),
        elevation: 4,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onPressed,
          borderRadius: BorderRadius.circular(28),
          child: AnimatedBuilder(
            animation: _curved,
            builder: (context, child) {
              final t = _curved.value;
              final padLeft = 15.0 + 5.0 * t; // 15 (circle 56px) -> 20 (extended)
              final padRight = 15.0 + 7.0 * t; // 15 -> 22
              return SizedBox(
                height: 56,
                child: Padding(
                  padding: EdgeInsets.only(left: padLeft, right: padRight),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      iconWidget,
                      ClipRect(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          widthFactor: t,
                          child: FadeTransition(
                            opacity: _textOpacity,
                            child: SlideTransition(
                              position: _textSlide,
                              child: child,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
            child: labelWidget,
          ),
        ),
      ),
    );
  }
}
