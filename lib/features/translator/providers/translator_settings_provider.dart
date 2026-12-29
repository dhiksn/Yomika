import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/storage/local_storage.dart';
import '../models/translation_language.dart';

// ── Auto Translate Toggle ──────────────────────────────────────────────────

final autoTranslateEnabledProvider =
    NotifierProvider<AutoTranslateEnabledNotifier, bool>(AutoTranslateEnabledNotifier.new);

class AutoTranslateEnabledNotifier extends Notifier<bool> {
  @override
  bool build() => LocalStorage.isAutoTranslateEnabled();

  void toggle() {
    final next = !state;
    LocalStorage.setAutoTranslateEnabled(next);
    state = next;
  }

  void setEnabled(bool enabled) {
    LocalStorage.setAutoTranslateEnabled(enabled);
    state = enabled;
  }
}

// ── Source Language ────────────────────────────────────────────────────────

final sourceLanguageProvider =
    NotifierProvider<SourceLanguageNotifier, TranslationLanguage>(SourceLanguageNotifier.new);

class SourceLanguageNotifier extends Notifier<TranslationLanguage> {
  @override
  TranslationLanguage build() {
    final code = LocalStorage.getTranslatorSourceLang();
    return TranslationLanguage.fromCode(code);
  }

  void setLanguage(TranslationLanguage lang) {
    LocalStorage.setTranslatorSourceLang(lang.code);
    state = lang;
  }
}

// ── Target Language ────────────────────────────────────────────────────────

final targetLanguageProvider =
    NotifierProvider<TargetLanguageNotifier, TranslationLanguage>(TargetLanguageNotifier.new);

class TargetLanguageNotifier extends Notifier<TranslationLanguage> {
  @override
  TranslationLanguage build() {
    final code = LocalStorage.getTranslatorTargetLang();
    return TranslationLanguage.fromCode(code);
  }

  void setLanguage(TranslationLanguage lang) {
    LocalStorage.setTranslatorTargetLang(lang.code);
    state = lang;
  }
}

// ── Translation Mode ('translated' vs 'original') ──────────────────────────

final translationModeProvider =
    NotifierProvider<TranslationModeNotifier, String>(TranslationModeNotifier.new);

class TranslationModeNotifier extends Notifier<String> {
  @override
  String build() => LocalStorage.getTranslatorMode();

  void setMode(String mode) {
    LocalStorage.setTranslatorMode(mode);
    state = mode;
  }

  void toggle() {
    final next = state == 'translated' ? 'original' : 'translated';
    LocalStorage.setTranslatorMode(next);
    state = next;
  }
}

// ── Speech Bubble Inpainting (retained for settings compatibility) ─────────

final bubbleInpaintEnabledProvider =
    NotifierProvider<BubbleInpaintNotifier, bool>(BubbleInpaintNotifier.new);

class BubbleInpaintNotifier extends Notifier<bool> {
  @override
  bool build() => LocalStorage.isTranslatorBubbleInpaintEnabled();

  void toggle() {
    final next = !state;
    LocalStorage.setTranslatorBubbleInpaintEnabled(next);
    state = next;
  }
}

// ── Peek Original (Temporary Hold-To-View) ─────────────────────────────────

final peekOriginalActiveProvider =
    NotifierProvider<PeekOriginalNotifier, bool>(PeekOriginalNotifier.new);

class PeekOriginalNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setPeeking(bool peeking) {
    state = peeking;
  }
}

// ── Translation Endpoint Provider ('manga', 'torii', 'runemanga') ──────────

final translatorEngineProvider =
    NotifierProvider<TranslatorEngineNotifier, String>(TranslatorEngineNotifier.new);

class TranslatorEngineNotifier extends Notifier<String> {
  static String _normalize(String raw) {
    final val = raw.trim().toLowerCase();
    if (val == 'torii' || val == 'runemanga') return val;
    return 'manga';
  }

  @override
  String build() => _normalize(LocalStorage.getTranslatorEngine());

  void setEngine(String engine) {
    final normalized = _normalize(engine);
    LocalStorage.setTranslatorEngine(normalized);
    state = normalized;
  }
}

// ── Selected Pages for Manual/Selective Translation ────────────────────────

final selectedTranslatePagesProvider =
    NotifierProvider<SelectedTranslatePagesNotifier, Set<String>>(
  SelectedTranslatePagesNotifier.new,
);

class SelectedTranslatePagesNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => <String>{};

  void addPages(Iterable<String> keys) {
    final next = <String>{...state, ...keys};
    if (next.length != state.length) state = next;
  }

  void setPages(Set<String> keys) {
    state = Set<String>.from(keys);
  }

  void removePage(String key) {
    if (!state.contains(key)) return;
    final next = Set<String>.from(state)..remove(key);
    state = next;
  }

  void clear() {
    if (state.isNotEmpty) state = <String>{};
  }
}
