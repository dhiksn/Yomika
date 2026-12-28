import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// Preference terpisah untuk efek kaca agar file LocalStorage yang dipakai
/// reader tidak perlu diubah. Key disimpan di box Hive `settings` yang sudah
/// ada sehingga tetap ikut format backup yang sama.
class GlassEffectsPreferences {
  GlassEffectsPreferences._();

  static const String boxName = 'settings';
  static const String key = 'reduce_glass_effects';
  static const String navbarBlurKey = 'navbar_glass_blur';

  static bool isReduced() {
    if (!Hive.isBoxOpen(boxName)) return false;
    return Hive.box(boxName).get(key, defaultValue: false) == true;
  }

  static Future<void> setReduced(bool value) async {
    if (!Hive.isBoxOpen(boxName)) return;
    await Hive.box(boxName).put(key, value);
  }

  static ValueListenable<Box>? listenable() {
    if (!Hive.isBoxOpen(boxName)) return null;
    return Hive.box(boxName).listenable(keys: const [key]);
  }

  static bool isNavbarBlurEnabled() {
    if (!Hive.isBoxOpen(boxName)) return false;
    return Hive.box(boxName).get(navbarBlurKey, defaultValue: false) == true;
  }

  static Future<void> setNavbarBlurEnabled(bool value) async {
    if (!Hive.isBoxOpen(boxName)) return;
    await Hive.box(boxName).put(navbarBlurKey, value);
  }

  static ValueListenable<Box>? navbarBlurListenable() {
    if (!Hive.isBoxOpen(boxName)) return null;
    return Hive.box(boxName).listenable(keys: const [navbarBlurKey]);
  }
}
