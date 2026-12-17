import 'package:flutter_test/flutter_test.dart';
import 'package:stablelink_vpn/features/settings/settings_page.dart';

void main() {
  testWidgets('shows honest implementation status and privacy guidance',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: SettingsPage()),
    );

    expect(find.text('Настройки'), findsOneWidget);
    expect(find.text('Сетевой движок'), findsOneWidget);
    expect(find.text('Не подключён'), findsOneWidget);
    expect(find.text('Импорт конфигураций'), findsOneWidget);
    expect(find.text('Не реализован'), findsOneWidget);
    expect(find.text('Конфиденциальность'), findsOneWidget);
    expect(find.textContaining('нельзя публиковать'), findsOneWidget);
  });
}
