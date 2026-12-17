import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stablelink_vpn/core/preferences/app_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppPreferences', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('uses accessible defaults when no values have been saved', () async {
      final preferences = AppPreferences();

      expect(await preferences.loadCompactLayout(), isFalse);
      expect(await preferences.loadReduceMotion(), isFalse);
    });

    test('persists only presentation preference booleans', () async {
      final preferences = AppPreferences();
      await preferences.setCompactLayout(true);
      await preferences.setReduceMotion(true);

      expect(await preferences.loadCompactLayout(), isTrue);
      expect(await preferences.loadReduceMotion(), isTrue);

      final store = await SharedPreferences.getInstance();
      expect(store.getKeys(), {
        'ui.compact_layout',
        'ui.reduce_motion',
      });
    });
  });
}
