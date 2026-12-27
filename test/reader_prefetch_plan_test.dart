import 'package:flutter_test/flutter_test.dart';
import 'package:manga_app/features/reader/utils/reader_image_prefetcher.dart';

void main() {
  group('ReaderImagePrefetcher plan', () {
    test('lookahead constants are effective and bounded', () {
      expect(ReaderImagePrefetcher.diskLookahead, 8);
      expect(ReaderImagePrefetcher.ramLookahead, 4);
      expect(ReaderImagePrefetcher.maxConcurrentDownloads, 2);
    });

    test('disk lookahead covers 8 pages strictly ahead of current', () {
      expect(
        ReaderImagePrefetcher.computeDiskAheadIndices(0, 20),
        [1, 2, 3, 4, 5, 6, 7, 8],
      );
      expect(
        ReaderImagePrefetcher.computeDiskAheadIndices(5, 20),
        [6, 7, 8, 9, 10, 11, 12, 13],
      );
    });

    test('ram lookahead covers 4 pages strictly ahead of current', () {
      expect(
        ReaderImagePrefetcher.computeRamAheadIndices(5, 20),
        [6, 7, 8, 9],
      );
      expect(
        ReaderImagePrefetcher.computeRamAheadIndices(0, 20),
        [1, 2, 3, 4],
      );
    });

    test('lookahead clamps at chapter boundaries without preloading all', () {
      expect(
        ReaderImagePrefetcher.computeDiskAheadIndices(18, 20),
        [19],
      );
      expect(
        ReaderImagePrefetcher.computeRamAheadIndices(18, 20),
        [19],
      );
      expect(ReaderImagePrefetcher.computeDiskAheadIndices(0, 1), isEmpty);
      expect(ReaderImagePrefetcher.computeRamAheadIndices(0, 1), isEmpty);
      expect(ReaderImagePrefetcher.computeDiskAheadIndices(0, 0), isEmpty);
    });
  });
}
