import '../../core/storage/local_storage.dart';

/// Kotatsu-Redo inspired global chapter date formatter.
/// Emulates Kotatsu's [DateUtils.getRelativeTimeSpanString(uploadDate, now, DAY_IN_MILLIS)]
/// and formats chapter dates seamlessly based on user preference:
/// - 'relative_smart' (Default): Relative ("2 jam lalu", "Kemarin", "3 hari lalu") for recent chapters (< 7 days),
///   and clean compact calendar date ("15 Okt" for current year, "15 Okt 2023" for older years).
/// - 'relative': Always relative time ("2 jam lalu", "3 hari lalu", "2 bulan lalu").
/// - 'absolute': Always calendar date ("15 Oktober 2024").
/// - 'hidden': Date is hidden.
class ChapterDateFormatter {
  static const Map<String, int> _indonesianMonths = {
    'januari': 1, 'jan': 1,
    'februari': 2, 'feb': 2,
    'maret': 3, 'mar': 3,
    'april': 4, 'apr': 4,
    'mei': 5, 'may': 5,
    'juni': 6, 'jun': 6,
    'juli': 7, 'jul': 7,
    'agustus': 8, 'agt': 8, 'agu': 8, 'aug': 8, 'august': 8,
    'september': 9, 'sep': 9, 'sept': 9,
    'oktober': 10, 'okt': 10, 'oct': 10, 'october': 10,
    'november': 11, 'nov': 11,
    'desember': 12, 'des': 12, 'dec': 12, 'december': 12,
  };

  static const List<String> _monthNamesShort = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agt', 'Sep', 'Okt', 'Nov', 'Des'
  ];

  static const List<String> _monthNamesFull = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'
  ];

  /// Format raw chapter date according to preference.
  static String? format(String? raw, {String? mode}) {
    if (raw == null) return null;
    final text = raw.trim();
    if (text.isEmpty) return null;

    final formatMode = mode ?? LocalStorage.getChapterDateFormat();
    if (formatMode == 'hidden') return null;

    final parsed = _parseWithPrecision(text);
    if (parsed == null) {
      return _cleanUpRawString(text);
    }

    final dateTime = parsed.date.toLocal();
    final now = DateTime.now();
    final diff = now.difference(dateTime);

    switch (formatMode) {
      case 'relative':
        return _formatAlwaysRelative(diff, dateTime, now, hasTime: parsed.hasTime);
      case 'absolute':
        return _formatAlwaysAbsolute(dateTime);
      case 'relative_smart':
      default:
        return _formatKotatsuSmart(diff, dateTime, now, hasTime: parsed.hasTime);
    }
  }

  /// Kotatsu-Redo default behavior:
  /// Relative for recent dates (< 7 days), compact calendar date ("15 Okt 2026") for older dates.
  static String _formatKotatsuSmart(
    Duration diff,
    DateTime date,
    DateTime now, {
    bool hasTime = true,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final targetDay = DateTime(date.year, date.month, date.day);
    final daysDiff = today.difference(targetDay).inDays;

    if (!hasTime) {
      if (daysDiff <= 0) return 'Hari ini';
      if (daysDiff == 1) return 'Kemarin';
      if (daysDiff < 7) return '$daysDiff hari lalu';
      final m = _monthNamesShort[date.month - 1];
      return '${date.day} $m ${date.year}';
    }

    if (diff.isNegative) return 'Baru saja';

    if (diff.inSeconds < 60) {
      return 'Baru saja';
    } else if (diff.inMinutes < 60) {
      return '${diff.inMinutes} menit lalu';
    } else if (diff.inHours < 24) {
      if (date.day == now.day && date.month == now.month && date.year == now.year) {
        return '${diff.inHours} jam lalu';
      }
      return 'Kemarin';
    }

    if (daysDiff == 1) {
      return 'Kemarin';
    } else if (daysDiff > 1 && daysDiff < 7) {
      return '$daysDiff hari lalu';
    }

    // Older than 7 days: calendar date including year (e.g. "23 Okt 2026")
    final m = _monthNamesShort[date.month - 1];
    return '${date.day} $m ${date.year}';
  }

  /// Always relative (e.g. "2 jam lalu", "3 hari lalu", "2 bulan lalu", "1 tahun lalu")
  static String _formatAlwaysRelative(
    Duration diff,
    DateTime date,
    DateTime now, {
    bool hasTime = true,
  }) {
    if (!hasTime) {
      final today = DateTime(now.year, now.month, now.day);
      final targetDay = DateTime(date.year, date.month, date.day);
      final daysDiff = today.difference(targetDay).inDays;
      if (daysDiff <= 0) return 'Hari ini';
      if (daysDiff == 1) return '1 hari lalu';
      if (daysDiff < 30) return '$daysDiff hari lalu';
      if (daysDiff < 365) return '${(daysDiff / 30).floor()} bulan lalu';
      return '${(daysDiff / 365).floor()} tahun lalu';
    }
    if (diff.isNegative || diff.inSeconds < 60) return 'Baru saja';
    if (diff.inMinutes < 60) return '${diff.inMinutes} menit lalu';
    if (diff.inHours < 24) return '${diff.inHours} jam lalu';
    if (diff.inDays < 30) return '${diff.inDays} hari lalu';
    if (diff.inDays < 365) return '${(diff.inDays / 30).floor()} bulan lalu';
    return '${(diff.inDays / 365).floor()} tahun lalu';
  }

  /// Always absolute date (e.g. "15 Oktober 2024")
  static String _formatAlwaysAbsolute(DateTime date) {
    final m = _monthNamesFull[date.month - 1];
    return '${date.day} $m ${date.year}';
  }

  /// Parse any incoming date string into a local DateTime
  static DateTime? parse(String raw) {
    return _parseWithPrecision(raw)?.date.toLocal();
  }

  static ({DateTime date, bool hasTime})? _parseWithPrecision(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // 1. Epoch timestamp (millis or seconds)
    final numeric = int.tryParse(trimmed);
    if (numeric != null) {
      if (numeric < 10000000000) {
        return (date: DateTime.fromMillisecondsSinceEpoch(numeric * 1000), hasTime: true);
      }
      return (date: DateTime.fromMillisecondsSinceEpoch(numeric), hasTime: true);
    }

    // 2. ISO 8601 parsing (e.g. "2024-05-12T04:22:11.000Z" or "2024-05-12")
    final iso = DateTime.tryParse(trimmed);
    if (iso != null) {
      final hasTime = trimmed.contains(':') || trimmed.contains('T') || trimmed.contains('t');
      return (date: iso.toLocal(), hasTime: hasTime);
    }

    final lower = trimmed.toLowerCase();

    // 3. Special relative keywords
    if (lower == 'baru saja' || lower == 'just now' || lower == 'right now') {
      return (date: DateTime.now(), hasTime: true);
    }
    if (lower == 'hari ini' || lower == 'today') {
      return (date: DateTime.now(), hasTime: false);
    }
    if (lower == 'kemarin' || lower == 'yesterday') {
      return (date: DateTime.now().subtract(const Duration(days: 1)), hasTime: false);
    }

    // 4. Formatted date strings: "15/05/2024", "15-05-2024" (with optional HH:mm(:ss))
    final slashMatch = RegExp(
      r'^(\d{1,2})[/\-](\d{1,2})[/\-](\d{2,4})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?$',
    ).firstMatch(trimmed);
    if (slashMatch != null) {
      final p1 = int.parse(slashMatch.group(1)!);
      final p2 = int.parse(slashMatch.group(2)!);
      var year = int.parse(slashMatch.group(3)!);
      if (year < 100) year += 2000;
      final day = (p2 > 12) ? p2 : p1;
      final month = (p2 > 12) ? p1 : p2;
      final hasTime = slashMatch.group(4) != null;
      final hour = hasTime ? int.parse(slashMatch.group(4)!) : 0;
      final minute = hasTime ? int.parse(slashMatch.group(5)!) : 0;
      final second = slashMatch.group(6) != null ? int.parse(slashMatch.group(6)!) : 0;
      return (date: DateTime(year, month, day, hour, minute, second), hasTime: hasTime);
    }

    // 5. Named month: "15 Mei 2024", "26 Nov 2026 11:50", "November 26, 2026", "10 Mar"
    for (final entry in _indonesianMonths.entries) {
      if (RegExp(r'\b' + RegExp.escape(entry.key) + r'\b').hasMatch(lower)) {
        // Extract optional HH:mm(:ss) before scanning day/year numbers so minutes aren't mistaken for years
        int hour = 0;
        int minute = 0;
        int second = 0;
        bool hasTime = false;
        var dateOnlyStr = trimmed;
        final timeMatch = RegExp(r'\b(\d{1,2}):(\d{2})(?::(\d{2}))?(?:\s*(am|pm))?\b', caseSensitive: false)
            .firstMatch(trimmed);
        if (timeMatch != null) {
          hasTime = true;
          hour = int.parse(timeMatch.group(1)!);
          minute = int.parse(timeMatch.group(2)!);
          second = timeMatch.group(3) != null ? int.parse(timeMatch.group(3)!) : 0;
          final ampm = timeMatch.group(4)?.toLowerCase();
          if (ampm == 'pm' && hour < 12) hour += 12;
          if (ampm == 'am' && hour == 12) hour = 0;
          dateOnlyStr = trimmed.replaceRange(timeMatch.start, timeMatch.end, ' ');
        }

        final nums = RegExp(r'\d+').allMatches(dateOnlyStr).map((m) => int.parse(m.group(0)!)).toList();
        if (nums.isNotEmpty) {
          int? year = nums.firstWhere((n) => n >= 1000, orElse: () => -1);
          bool usedTwoDigitYear = false;
          if (year == -1) {
            if (nums.length >= 2 && nums.last < 100) {
              year = nums.last + 2000;
              usedTwoDigitYear = true;
            } else {
              year = DateTime.now().year;
            }
          }
          final remaining = nums
              .where((n) => n != year && (!usedTwoDigitYear || n != (year! - 2000)))
              .toList();
          final day = remaining.isNotEmpty ? remaining.first : 1;
          if (day >= 1 && day <= 31 && year >= 1990 && year <= 2100) {
            return (date: DateTime(year, entry.value, day, hour, minute, second), hasTime: hasTime);
          }
        }
      }
    }

    // 6. Indonesian / English relative dates (e.g. "2 jam yang lalu", "3 days ago", "6 hours lalu", "5m ago")
    // Match explicit (number + unit) pairs so weekday names ("Minggu", "Monday") never collide.
    final relMatches = RegExp(
      r'(\d+)\s*(detik|seconds?|secs?|menit|minutes?|mins?|mnt|jam|hours?|hrs?|hari|days?|minggu|weeks?|wks?|bulan|months?|mos?|tahun|years?|yrs?|[smhdwy])\b',
      caseSensitive: false,
    ).allMatches(lower).toList();

    if (relMatches.isNotEmpty) {
      var total = Duration.zero;
      var matchedAny = false;
      for (final m in relMatches) {
        final n = int.parse(m.group(1)!);
        final unit = m.group(2)!.toLowerCase();
        if (unit.startsWith('detik') || unit.startsWith('sec') || unit == 's') {
          total += Duration(seconds: n);
          matchedAny = true;
        } else if (unit.startsWith('menit') || unit.startsWith('min') || unit == 'mnt' || unit == 'm') {
          total += Duration(minutes: n);
          matchedAny = true;
        } else if (unit.startsWith('jam') || unit.startsWith('hour') || unit.startsWith('hr') || unit == 'h') {
          total += Duration(hours: n);
          matchedAny = true;
        } else if (unit.startsWith('hari') || unit.startsWith('day') || unit == 'd') {
          total += Duration(days: n);
          matchedAny = true;
        } else if (unit.startsWith('minggu') || unit.startsWith('week') || unit.startsWith('wk') || unit == 'w') {
          total += Duration(days: n * 7);
          matchedAny = true;
        } else if (unit.startsWith('bulan') || unit.startsWith('month') || unit == 'mo' || unit == 'mos') {
          total += Duration(days: n * 30);
          matchedAny = true;
        } else if (unit.startsWith('tahun') || unit.startsWith('year') || unit.startsWith('yr') || unit == 'y') {
          total += Duration(days: n * 365);
          matchedAny = true;
        }
      }
      if (matchedAny) {
        return (date: DateTime.now().subtract(total), hasTime: true);
      }
    }

    return null;
  }

  static String _cleanUpRawString(String text) {
    return text.replaceAll(' yang lalu', ' lalu').trim();
  }
}
