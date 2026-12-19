import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';

enum ReaderTopMenuAction { share, saveToGallery, changeImageUrl }

/// Translucent M3 Expressive top bar with back navigation, tappable chapter header,
/// and overflow actions (share, save, replace URL).
class ReaderTopBar extends StatelessWidget {
  final bool visible;
  final String mangaTitle;
  final String chapterTitle;
  final VoidCallback onBack;
  final VoidCallback onOpenChapterList;
  final ValueChanged<ReaderTopMenuAction> onMenuSelected;

  const ReaderTopBar({
    super.key,
    required this.visible,
    required this.mangaTitle,
    required this.chapterTitle,
    required this.onBack,
    required this.onOpenChapterList,
    required this.onMenuSelected,
  });

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: AnimatedSlide(
            offset: visible ? Offset.zero : const Offset(0, -0.35),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  padding: EdgeInsets.fromLTRB(8, topPad + 6, 8, 10),
                  decoration: BoxDecoration(
                    color: const Color(0xCC111318),
                    border: Border(
                      bottom: BorderSide(
                        color: Colors.white.withValues(alpha: 0.08),
                        width: 0.8,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                        tooltip: 'Kembali',
                        onPressed: onBack,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: InkWell(
                          onTap: onOpenChapterList,
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  mangaTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        chapterTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white.withValues(alpha: 0.72),
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: Colors.white.withValues(alpha: 0.72),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      PopupMenuButton<ReaderTopMenuAction>(
                        icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                        color: const Color(0xFF1D2026),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        onSelected: onMenuSelected,
                        itemBuilder: (context) => const [
                          PopupMenuItem(
                            value: ReaderTopMenuAction.share,
                            child: Row(
                              children: [
                                Icon(Icons.share_outlined, size: 19, color: Colors.white),
                                SizedBox(width: 12),
                                Text('Bagikan halaman', style: TextStyle(color: Colors.white)),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: ReaderTopMenuAction.saveToGallery,
                            child: Row(
                              children: [
                                Icon(Icons.download_outlined, size: 19, color: Colors.white),
                                SizedBox(width: 12),
                                Text('Simpan ke galeri', style: TextStyle(color: Colors.white)),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: ReaderTopMenuAction.changeImageUrl,
                            child: Row(
                              children: [
                                Icon(Icons.link_rounded, size: 19, color: Colors.white),
                                SizedBox(width: 12),
                                Text('Ganti URL gambar', style: TextStyle(color: Colors.white)),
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
          ),
        ),
      ),
    );
  }
}
