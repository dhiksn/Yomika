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

/// Preferensi efek blur kaca (BackdropFilter) pada navbar bawah.
/// `false` = transparan ringan tanpa blur (default, lebih smooth),
/// `true` = GlassTabBar dengan BackdropFilter blur seperti sebelumnya.
final navbarGlassBlurProvider =
    NotifierProvider<NavbarGlassBlurNotifier, bool>(NavbarGlassBlurNotifier.new);

class NavbarGlassBlurNotifier extends Notifier<bool> {
  @override
  bool build() {
    final listenable = GlassEffectsPreferences.navbarBlurListenable();
    if (listenable != null) {
      void onChange() {
        state = GlassEffectsPreferences.isNavbarBlurEnabled();
      }

      listenable.addListener(onChange);
      ref.onDispose(() => listenable.removeListener(onChange));
    }
    return GlassEffectsPreferences.isNavbarBlurEnabled();
  }

  Future<void> setEnabled(bool value) async {
    state = value;
    await GlassEffectsPreferences.setNavbarBlurEnabled(value);
  }
}
