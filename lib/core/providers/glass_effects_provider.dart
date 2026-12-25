import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../storage/glass_effects_preferences.dart';

/// Status pengaturan "Kurangi efek kaca".
final glassEffectsProvider =
    NotifierProvider<GlassEffectsNotifier, bool>(GlassEffectsNotifier.new);

class GlassEffectsNotifier extends Notifier<bool> {
  @override
  bool build() {
    final listenable = GlassEffectsPreferences.listenable();
    if (listenable != null) {
      void onChange() {
        state = GlassEffectsPreferences.isReduced();
      }

      listenable.addListener(onChange);
      ref.onDispose(() => listenable.removeListener(onChange));
    }
    return GlassEffectsPreferences.isReduced();
  }

  Future<void> setReduced(bool value) async {
    state = value;
    await GlassEffectsPreferences.setReduced(value);
  }
}
