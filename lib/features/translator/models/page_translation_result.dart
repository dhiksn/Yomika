import 'package:material_ui/material_ui.dart';
import 'translated_block.dart';

/// Translation result for an entire manga page.
class PageTranslationResult {
  final String pageKey;
  final List<TranslatedBlock> blocks;
  final Size originalImageSize;
  final String sourceLangCode;
  final String targetLangCode;
  final DateTime timestamp;
  final String? translatedImagePath;

  const PageTranslationResult({
    required this.pageKey,
    this.blocks = const [],
    this.originalImageSize = const Size(1000, 1400),
    required this.sourceLangCode,
    required this.targetLangCode,
    required this.timestamp,
    this.translatedImagePath,
  });

  bool get hasTranslatedImage =>
      translatedImagePath != null && translatedImagePath!.isNotEmpty;

  bool get isEmpty => blocks.isEmpty && !hasTranslatedImage;
  bool get isNotEmpty => blocks.isNotEmpty || hasTranslatedImage;

  Map<String, dynamic> toJson() {
    return {
      'pageKey': pageKey,
      'width': originalImageSize.width,
      'height': originalImageSize.height,
      'sourceLang': sourceLangCode,
      'targetLang': targetLangCode,
      'timestamp': timestamp.millisecondsSinceEpoch,
      if (translatedImagePath != null) 'translatedImagePath': translatedImagePath,
      'blocks': blocks.map((b) => b.toJson()).toList(),
    };
  }

  factory PageTranslationResult.fromJson(Map<String, dynamic> json) {
    return PageTranslationResult(
      pageKey: json['pageKey'] as String? ?? '',
      originalImageSize: Size(
        (json['width'] as num?)?.toDouble() ?? 1000,
        (json['height'] as num?)?.toDouble() ?? 1400,
      ),
      sourceLangCode: json['sourceLang'] as String? ?? 'auto',
      targetLangCode: json['targetLang'] as String? ?? 'id',
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        json['timestamp'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      translatedImagePath: json['translatedImagePath'] as String?,
      blocks: (json['blocks'] as List<dynamic>?)
              ?.map((e) => TranslatedBlock.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
    );
  }
}
