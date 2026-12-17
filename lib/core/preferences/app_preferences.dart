import 'package:shared_preferences/shared_preferences.dart';

/// Persists harmless presentation preferences only; never stores VPN secrets.
class AppPreferences {
  AppPreferences({SharedPreferences? store}) : _store = store;

  static const String _compactLayoutKey = 'ui.compact_layout';
  static const String _reduceMotionKey = 'ui.reduce_motion';

  SharedPreferences? _store;

  Future<SharedPreferences> get _preferences async =>
      _store ??= await SharedPreferences.getInstance();

  Future<bool> loadCompactLayout() async =>
      (await _preferences).getBool(_compactLayoutKey) ?? false;

  Future<bool> loadReduceMotion() async =>
      (await _preferences).getBool(_reduceMotionKey) ?? false;

  Future<void> setCompactLayout(bool value) async {
    await (await _preferences).setBool(_compactLayoutKey, value);
  }

  Future<void> setReduceMotion(bool value) async {
    await (await _preferences).setBool(_reduceMotionKey, value);
  }
}
