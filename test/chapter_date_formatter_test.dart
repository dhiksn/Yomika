import 'package:flutter_test/flutter_test.dart';
import 'package:manga_app/shared/utils/chapter_date_formatter.dart';

void main() {
  group('ChapterDateFormatter Tests', () {
    test('Parses ISO 8601 UTC timestamp and converts to local time', () {
      final threeHoursAgoUtc = DateTime.now().toUtc().subtract(const Duration(hours: 3));
      final formatted = ChapterDateFormatter.format(
        threeHoursAgoUtc.toIso8601String(),
        mode: 'relative',
      );
      expect(formatted, '3 jam lalu');
    });

    test('Parses relative strings with mixed English/Indonesian units', () {
      expect(ChapterDateFormatter.format('6 hours lalu', mode: 'relative'), '6 jam lalu');
      expect(ChapterDateFormatter.format('9 hours ago', mode: 'relative'), '9 jam lalu');
      expect(ChapterDateFormatter.format('2 menit yang lalu', mode: 'relative'), '2 menit lalu');
      expect(ChapterDateFormatter.format('4 days ago', mode: 'relative'), '4 hari lalu');
      expect(ChapterDateFormatter.format('5m ago', mode: 'relative'), '5 menit lalu');
    });

    test('Parses compound relative strings accurately (e.g. 3 jam 30 menit lalu)', () {
      final parsed = ChapterDateFormatter.parse('3 jam 30 menit lalu');
      expect(parsed, isNotNull);
      final diff = DateTime.now().difference(parsed!);
      expect(diff.inMinutes, inInclusiveRange(209, 211));
    });

    test('Weekday names like Minggu or Monday do not trigger relative week/day parsing', () {
      final d1 = ChapterDateFormatter.parse('Minggu, 15 Okt 2023');
      expect(d1, isNotNull);
      expect(d1!.year, 2023);
      expect(d1.month, 10);
      expect(d1.day, 15);

      final d2 = ChapterDateFormatter.parse('Monday, 12 Nov 2024');
      expect(d2, isNotNull);
      expect(d2!.year, 2024);
      expect(d2.month, 11);
      expect(d2.day, 12);
    });

    test('Named month with HH:mm time preserves time and does not confuse minutes with year', () {
      final d = ChapterDateFormatter.parse('26 Nov 2026 11:50');
      expect(d, isNotNull);
      expect(d!.year, 2026);
      expect(d.month, 11);
      expect(d.day, 26);
      expect(d.hour, 11);
      expect(d.minute, 50);

      final dNoYear = ChapterDateFormatter.parse('26 Nov 11:50');
      expect(dNoYear, isNotNull);
      expect(dNoYear!.year, DateTime.now().year);
      expect(dNoYear.hour, 11);
      expect(dNoYear.minute, 50);
    });

    test('Date-only strings for today return Hari ini instead of fake hours from midnight', () {
      final now = DateTime.now();
      final dd = now.day.toString().padLeft(2, '0');
      final mm = now.month.toString().padLeft(2, '0');
      final yyyy = now.year.toString();

      expect(ChapterDateFormatter.format('$dd/$mm/$yyyy', mode: 'relative_smart'), 'Hari ini');
      expect(ChapterDateFormatter.format('$yyyy-$mm-$dd', mode: 'relative_smart'), 'Hari ini');
    });

    test('Absolute mode formats Indonesian full month names', () {
      expect(
        ChapterDateFormatter.format('15/05/2024', mode: 'absolute'),
        '15 Mei 2024',
      );
      expect(
        ChapterDateFormatter.format('November 26, 2024', mode: 'absolute'),
        '26 November 2024',
      );
    });
  });
}
