// Sistem posisi reader berbasis index halaman + offset ratio.
// Ini adalah sumber utama kebenaran posisi membaca — bukan absolute scroll offset.
//
// Filosofi:
// - pageIndex menentukan HALAMAN mana yang sedang dibaca
// - offsetRatio (0.0–1.0) menentukan POSISI dalam halaman tersebut
// - Kombinasi keduanya bisa dikonversi ke pixel offset SETELAH tinggi halaman diketahui
// - Karena ratio bersifat relatif terhadap tinggi halaman, posisi tetap akurat
//   meskipun layar diputar, ukuran font berubah, atau gambar baru selesai dimuat

import 'dart:math' as math;

/// Posisi membaca yang bisa disimpan dan dipulihkan secara akurat
/// lintas orientasi layar dan ukuran perangkat.
class ReaderPosition {
  /// Indeks halaman (0-based).
  final int pageIndex;

  /// Fraksi 0.0–1.0 yang menunjukkan seberapa jauh dari atas halaman ini
  /// posisi pembaca berada. 0.0 = puncak halaman, 1.0 = bawah halaman.
  final double offsetRatio;

  const ReaderPosition({
    required this.pageIndex,
    this.offsetRatio = 0.0,
  });

  /// Posisi di awal chapter (halaman 0, puncak).
  static const ReaderPosition zero = ReaderPosition(pageIndex: 0);

  /// Posisi di akhir chapter (halaman terakhir, bawah).
  static ReaderPosition end(int lastPageIndex) =>
      ReaderPosition(pageIndex: lastPageIndex, offsetRatio: 1.0);

  /// Konversi posisi ke pixel offset absolut menggunakan array cumulative heights.
  /// [cumHeights] adalah array [pageCount+1] di mana cumHeights[i] = total tinggi halaman 0..i-1.
  /// [pageHeights] digunakan untuk menghitung offset dalam halaman berdasarkan ratio.
  double toScrollOffset({
    required List<double> cumHeights,
    required Map<int, double> pageHeights,
    required double estimatedPageHeight,
    int? pageCount,
  }) {
    final count = pageCount ?? (cumHeights.isNotEmpty ? cumHeights.length - 1 : 0);
    final clampedIdx = pageIndex.clamp(0, math.max(0, count)) as int;
    final pageTop = clampedIdx < cumHeights.length ? cumHeights[clampedIdx] : 0.0;
    final pageH = pageHeights[pageIndex] ?? estimatedPageHeight;
    final inPageOffset = pageH * offsetRatio.clamp(0.0, 1.0);
    return pageTop + inPageOffset;
  }

  /// Hitung posisi dari scroll offset absolut menggunakan cumulative heights.
  /// Ini adalah operasi invers dari [toScrollOffset].
  static ReaderPosition fromScrollOffset({
    required double scrollOffset,
    required List<double> cumHeights,
    required Map<int, double> pageHeights,
    required double estimatedPageHeight,
    required int pageCount,
  }) {
    if (pageCount <= 0 || cumHeights.length < 2) {
      return ReaderPosition.zero;
    }
    // Binary search untuk menemukan halaman yang mengandung scrollOffset
    int lo = 0, hi = pageCount - 1;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (mid + 1 < cumHeights.length && cumHeights[mid + 1] <= scrollOffset) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final idx = lo.clamp(0, pageCount - 1);
    final pageTop = idx < cumHeights.length ? cumHeights[idx] : 0.0;
    final pageH = pageHeights[idx] ?? estimatedPageHeight;
    final inPageOffset = scrollOffset - pageTop;
    final ratio = pageH > 0 ? (inPageOffset / pageH).clamp(0.0, 1.0) : 0.0;
    return ReaderPosition(pageIndex: idx, offsetRatio: ratio);
  }

  /// Apakah posisi ini valid untuk disimpan (bukan posisi default awal).
  bool get hasProgress => pageIndex > 0 || offsetRatio > 0.01;

  /// Serialisasi ke Map untuk penyimpanan di LocalStorage.
  Map<String, dynamic> toJson() => {
    'pageIndex': pageIndex,
    'offsetRatio': offsetRatio,
  };

  /// Deserialisasi dari Map LocalStorage.
  static ReaderPosition? fromJson(Map<dynamic, dynamic>? json) {
    if (json == null) return null;
    final idx = (json['pageIndex'] as num?)?.toInt();
    final ratio = (json['offsetRatio'] as num?)?.toDouble();
    if (idx == null) return null;
    return ReaderPosition(
      pageIndex: idx,
      offsetRatio: (ratio ?? 0.0).clamp(0.0, 1.0),
    );
  }

  @override
  String toString() => 'ReaderPosition(page: $pageIndex, ratio: ${offsetRatio.toStringAsFixed(3)})';

  @override
  bool operator ==(Object other) =>
      other is ReaderPosition &&
      other.pageIndex == pageIndex &&
      (other.offsetRatio - offsetRatio).abs() < 0.001;

  @override
  int get hashCode => Object.hash(pageIndex, offsetRatio.round());
}

/// Metadata ukuran satu halaman webtoon.
/// Memisahkan ukuran aktual (dari layout) dan estimasi (dari image dimensions atau average).
class PageSizeEntry {
  /// Tinggi aktual yang diukur dari layout (reliable).
  final double? actualHeight;

  /// Lebar constraint saat aktualHeight diukur.
  /// Digunakan untuk mendeteksi apakah ukuran masih valid setelah rotasi.
  final double? measuredAtWidth;

  /// Estimasi tinggi dari dimensi intrinsik gambar (kurang reliable).
  final double? estimatedHeight;

  const PageSizeEntry({
    this.actualHeight,
    this.measuredAtWidth,
    this.estimatedHeight,
  });

  /// Tinggi yang terbaik untuk digunakan: aktual jika tersedia, estimasi jika tidak.
  double effectiveHeight(double fallback) {
    return actualHeight ?? estimatedHeight ?? fallback;
  }

  /// Apakah ukuran ini valid untuk lebar layout [currentWidth].
  bool isValidForWidth(double currentWidth) {
    if (actualHeight == null) return false;
    if (measuredAtWidth == null) return true;
    return (measuredAtWidth! - currentWidth).abs() < 1.0;
  }

  PageSizeEntry withActual(double height, double layoutWidth) => PageSizeEntry(
    actualHeight: height,
    measuredAtWidth: layoutWidth,
    estimatedHeight: estimatedHeight,
  );

  PageSizeEntry withEstimate(double height) => PageSizeEntry(
    actualHeight: actualHeight,
    measuredAtWidth: measuredAtWidth,
    estimatedHeight: height,
  );
}

/// Cache metadata ukuran halaman untuk seluruh chapter.
/// 
/// Mengelola dua jenis data secara terpisah:
/// - actual: ukuran yang diukur langsung dari layout widget
/// - estimated: ukuran yang dihitung dari dimensi intrinsik gambar
///
/// Cache ini bisa di-query untuk cumulative heights tanpa membangun
/// seluruh array setiap kali — hanya rebuild saat ada perubahan.
class PageMetricsCache {
  final Map<int, PageSizeEntry> _entries = {};
  double _fallbackHeight;
  double _currentLayoutWidth;
  
  // Cached cumulative array — null berarti perlu rebuild
  List<double>? _cumulative;
  int _pageCount = 0;

  PageMetricsCache({
    this._fallbackHeight = 1200.0,
    this._currentLayoutWidth = 400.0,
  });

  /// Total halaman yang dikonfigurasi.
  int get pageCount => _pageCount;

  /// Perbarui jumlah halaman (saat chapter baru dimuat).
  void setPageCount(int count) {
    if (_pageCount != count) {
      _pageCount = count;
      _cumulative = null;
    }
  }

  /// Perbarui layout width saat ini (dipanggil saat orientasi/ukuran berubah).
  /// Jika berubah, semua actual heights dianggap tidak valid.
  void updateLayoutWidth(double newWidth) {
    if ((newWidth - _currentLayoutWidth).abs() > 1.0) {
      _currentLayoutWidth = newWidth;
      _cumulative = null;
      // Hapus semua actual heights yang tidak valid untuk lebar baru
      for (final key in _entries.keys.toList()) {
        final entry = _entries[key]!;
        if (entry.actualHeight != null && !entry.isValidForWidth(newWidth)) {
          _entries[key] = PageSizeEntry(
            estimatedHeight: entry.estimatedHeight,
          );
        }
      }
      _fallbackHeight = newWidth * 3.5;
    }
  }

  /// Fallback height untuk halaman yang belum terukur.
  double get fallbackHeight => _fallbackHeight;

  /// Direct access ke cumulative cache (untuk compatibility dengan kode lama).
  // ignore: unnecessary_getters_setters
  List<double>? get cumulativeCache => _cumulative;
  set cumulativeCache(List<double>? v) => _cumulative = v;

  /// Perbarui fallback height (rata-rata halaman yang sudah terukur).
  void updateFallback(double height) {
    if (height > 0 && (_fallbackHeight - height).abs() > 1.0) {
      _fallbackHeight = height;
      // Jangan invalidate cumulative — hanya entri yang belum ada actual
      // yang terpengaruh fallback, dan mereka biasanya di luar viewport.
    }
  }

  /// Record tinggi aktual yang diukur dari layout.
  /// Returns true jika nilai berubah (cumulative perlu di-rebuild).
  bool recordActualHeight(int index, double height) {
    final existing = _entries[index];
    if (existing?.actualHeight == height && 
        existing?.isValidForWidth(_currentLayoutWidth) == true) {
      return false;
    }
    _entries[index] = (existing ?? const PageSizeEntry())
        .withActual(height, _currentLayoutWidth);
    _cumulative = null;
    return true;
  }

  /// Record estimasi tinggi dari dimensi intrinsik gambar.
  /// Hanya disimpan jika belum ada actual height.
  bool recordEstimatedHeight(int index, double height) {
    final existing = _entries[index];
    if (existing?.actualHeight != null) return false; // actual takes priority
    if (existing?.estimatedHeight == height) return false;
    _entries[index] = (existing ?? const PageSizeEntry()).withEstimate(height);
    _cumulative = null;
    return true;
  }

  /// Ambil tinggi efektif halaman (actual jika tersedia, estimasi jika tidak).
  double heightFor(int index) {
    return _entries[index]?.effectiveHeight(_fallbackHeight) ?? _fallbackHeight;
  }

  /// Apakah halaman ini memiliki actual height yang valid.
  bool hasActualHeight(int index) {
    return _entries[index]?.isValidForWidth(_currentLayoutWidth) == true;
  }

  /// Berapa banyak halaman yang memiliki actual height valid.
  int get measuredCount {
    return _entries.values
        .where((e) => e.isValidForWidth(_currentLayoutWidth))
        .length;
  }

  /// Apakah SEMUA halaman sebelum [index] sudah memiliki actual height valid.
  bool allMeasuredBefore(int index) {
    for (int i = 0; i < index; i++) {
      if (!hasActualHeight(i)) return false;
    }
    return true;
  }

  /// Ambil atau bangun array cumulative heights.
  /// cumulative[i] = total tinggi halaman 0 hingga i-1.
  List<double> getCumulative() {
    _cumulative ??= _buildCumulative();
    return _cumulative!;
  }

  List<double> _buildCumulative() {
    final cum = List<double>.filled(_pageCount + 1, 0.0);
    for (int i = 0; i < _pageCount; i++) {
      cum[i + 1] = cum[i] + heightFor(i);
    }
    return cum;
  }

  /// Hitung posisi reader dari scroll offset.
  ReaderPosition positionFromOffset(double scrollOffset) {
    return ReaderPosition.fromScrollOffset(
      scrollOffset: scrollOffset,
      cumHeights: getCumulative(),
      pageHeights: Map.fromEntries(
        _entries.entries.map((e) => MapEntry(e.key, e.value.effectiveHeight(_fallbackHeight)))
      ),
      estimatedPageHeight: _fallbackHeight,
      pageCount: _pageCount,
    );
  }

  /// Hitung scroll offset dari posisi reader.
  double offsetFromPosition(ReaderPosition position) {
    final cum = getCumulative();
    return position.toScrollOffset(
      cumHeights: cum,
      pageHeights: Map.fromEntries(
        _entries.entries.map((e) => MapEntry(e.key, e.value.effectiveHeight(_fallbackHeight)))
      ),
      estimatedPageHeight: _fallbackHeight,
      pageCount: _pageCount,
    );
  }

  /// Delta koreksi yang perlu diterapkan ke scroll position saat tinggi
  /// halaman di atas viewport berubah dari oldHeight ke newHeight.
  /// Returns 0 jika halaman bukan di atas currentOffset.
  double repinDelta({
    required int pageIndex,
    required double oldHeight,
    required double newHeight,
    required double currentOffset,
  }) {
    if (pageIndex <= 0) return 0.0;
    final cum = getCumulative();
    final pageTop = pageIndex < cum.length ? cum[pageIndex] : 0.0;
    // Halaman harus SEPENUHNYA di atas viewport
    if (pageTop + newHeight > currentOffset) return 0.0;
    return newHeight - oldHeight;
  }

  /// Reset semua data (saat chapter baru dimuat).
  void clear() {
    _entries.clear();
    _cumulative = null;
    _pageCount = 0;
  }

  /// Export ke `Map<int, double>` untuk penyimpanan di LocalStorage.
  Map<int, double> exportActualHeights() {
    final result = <int, double>{};
    for (final e in _entries.entries) {
      final h = e.value.actualHeight;
      if (h != null && e.value.isValidForWidth(_currentLayoutWidth)) {
        result[e.key] = h;
      }
    }
    return result;
  }

  /// Import dari `Map<int, double>` yang disimpan di LocalStorage.
  /// Heights dari session sebelumnya disimpan sebagai estimasi (bukan actual)
  /// karena layout width bisa berbeda.
  void importHistoricalHeights(Map<int, double> heights) {
    for (final e in heights.entries) {
      if (!hasActualHeight(e.key)) {
        recordEstimatedHeight(e.key, e.value);
      }
    }
  }
}
