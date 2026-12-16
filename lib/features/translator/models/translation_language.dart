/// Represents a supported language for manga image translation via manga-api.
class TranslationLanguage {
  final String code; // e.g. 'auto', 'id', 'en', 'ja', 'ko', 'zh', 'zh-tw'
  final String displayName;
  final String nativeName;
  final bool isAuto;

  const TranslationLanguage({
    required this.code,
    required this.displayName,
    required this.nativeName,
    this.isAuto = false,
  });

  /// 'Auto Detect' pseudo-language for source language selection
  static const auto = TranslationLanguage(
    code: 'auto',
    displayName: 'Auto Detect',
    nativeName: 'Auto Detect',
    isAuto: true,
  );

  /// Supported languages matching manga-api `/api/manga/translate/languages`
  static const List<TranslationLanguage> supportedLanguages = [
    TranslationLanguage(
      code: 'id',
      displayName: 'Indonesia',
      nativeName: 'Bahasa Indonesia',
    ),
    TranslationLanguage(
      code: 'en',
      displayName: 'English',
      nativeName: 'English',
    ),
    TranslationLanguage(
      code: 'ja',
      displayName: 'Japanese',
      nativeName: '日本語',
    ),
    TranslationLanguage(
      code: 'ko',
      displayName: 'Korean',
      nativeName: '한국어',
    ),
    TranslationLanguage(
      code: 'zh',
      displayName: 'Chinese (Simplified)',
      nativeName: '简体中文',
    ),
    TranslationLanguage(
      code: 'zh-tw',
      displayName: 'Chinese (Traditional)',
      nativeName: '繁體中文',
    ),
  ];

  /// Find language by code, with fallback to Indonesian
  static TranslationLanguage fromCode(String code) {
    if (code == 'auto') return auto;
    for (final lang in supportedLanguages) {
      if (lang.code.toLowerCase() == code.toLowerCase()) {
        return lang;
      }
    }
    return supportedLanguages.first; // Default Indonesian
  }

  /// Supported source languages (includes Auto Detect)
  static List<TranslationLanguage> get sourceLanguages => [auto, ...supportedLanguages];

  /// Supported target languages (excludes Auto Detect)
  static List<TranslationLanguage> get targetLanguages => supportedLanguages;
}
