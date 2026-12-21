import 'package:material_ui/material_ui.dart';

/// Per-page error placeholder with individual retry button.
class ReaderPageError extends StatelessWidget {
  final int pageNumber;
  final double? height;
  final VoidCallback onRetry;

  const ReaderPageError({
    super.key,
    required this.pageNumber,
    this.height,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final content = Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.broken_image_outlined,
              color: Colors.white38,
              size: 40,
            ),
            const SizedBox(height: 12),
            Text(
              'Gagal memuat hal. $pageNumber',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white60, fontSize: 13),
            ),
            const SizedBox(height: 14),
            FilledButton.tonalIcon(
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF262626),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Coba Lagi'),
            ),
          ],
        ),
      ),
    );

    if (height != null && height! > 0) {
      return Container(
        height: height,
        width: double.infinity,
        color: const Color(0xFF0E0E0E),
        child: content,
      );
    }

    return SizedBox(
      width: double.infinity,
      height: 300,
      child: content,
    );
  }
}
