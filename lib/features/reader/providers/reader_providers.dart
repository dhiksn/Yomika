import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/storage/local_storage.dart';

class ReaderSettingsState {
  final bool immersiveMode;
  final bool keepScreenOn;
  final bool tapNavigationEnabled;
  final bool chapterToastEnabled;
  final bool pullGestureEnabled;
  final String orientation;

  const ReaderSettingsState({
    this.immersiveMode = true,
    this.keepScreenOn = true,
    this.tapNavigationEnabled = true,
    this.chapterToastEnabled = true,
    this.pullGestureEnabled = true,
    this.orientation = 'system',
  });

  ReaderSettingsState copyWith({
    bool? immersiveMode,
    bool? keepScreenOn,
    bool? tapNavigationEnabled,
    bool? chapterToastEnabled,
    bool? pullGestureEnabled,
    String? orientation,
  }) {
    return ReaderSettingsState(
      immersiveMode: immersiveMode ?? this.immersiveMode,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      tapNavigationEnabled: tapNavigationEnabled ?? this.tapNavigationEnabled,
      chapterToastEnabled: chapterToastEnabled ?? this.chapterToastEnabled,
      pullGestureEnabled: pullGestureEnabled ?? this.pullGestureEnabled,
      orientation: orientation ?? this.orientation,
    );
  }
}

class ReaderSettingsNotifier extends Notifier<ReaderSettingsState> {
  static const _keyImmersive = 'reader_immersive_mode';

  @override
  ReaderSettingsState build() {
    bool immersive = true;
    try {
      immersive = LocalStorage.prefs.getBool(_keyImmersive) ?? true;
    } catch (_) {}

    return ReaderSettingsState(
      immersiveMode: immersive,
      keepScreenOn: _safeRead(() => LocalStorage.isKeepScreenOn(), true),
      tapNavigationEnabled: _safeRead(() => LocalStorage.isTapNavigationEnabled(), true),
      chapterToastEnabled: _safeRead(() => LocalStorage.isReaderChapterToastEnabled(), true),
      pullGestureEnabled: _safeRead(() => LocalStorage.isPullGestureEnabled(), true),
      orientation: _safeRead(() => LocalStorage.getReaderOrientation(), 'system'),
    );
  }

  T _safeRead<T>(T Function() getter, T fallback) {
    try {
      return getter();
    } catch (_) {
      return fallback;
    }
  }

  Future<void> setImmersiveMode(bool enabled) async {
    state = state.copyWith(immersiveMode: enabled);
    try {
      await LocalStorage.prefs.setBool(_keyImmersive, enabled);
    } catch (_) {}
  }

  Future<void> setKeepScreenOn(bool enabled) async {
    state = state.copyWith(keepScreenOn: enabled);
    try {
      await LocalStorage.setKeepScreenOn(enabled);
    } catch (_) {}
  }

  Future<void> setTapNavigationEnabled(bool enabled) async {
    state = state.copyWith(tapNavigationEnabled: enabled);
    try {
      await LocalStorage.setTapNavigationEnabled(enabled);
    } catch (_) {}
  }

  Future<void> setChapterToastEnabled(bool enabled) async {
    state = state.copyWith(chapterToastEnabled: enabled);
    try {
      await LocalStorage.setReaderChapterToastEnabled(enabled);
    } catch (_) {}
  }

  Future<void> setPullGestureEnabled(bool enabled) async {
    state = state.copyWith(pullGestureEnabled: enabled);
    try {
      await LocalStorage.setPullGestureEnabled(enabled);
    } catch (_) {}
  }

  Future<void> setOrientation(String orientation) async {
    state = state.copyWith(orientation: orientation);
    try {
      await LocalStorage.setReaderOrientation(orientation);
    } catch (_) {}
  }
}

final readerSettingsProvider =
    NotifierProvider<ReaderSettingsNotifier, ReaderSettingsState>(
  ReaderSettingsNotifier.new,
);
