import 'package:flutter_test/flutter_test.dart';
import 'package:stablelink_vpn/app.dart';

void main() {
  testWidgets('shows the disconnected state and does not fake a connection',
      (tester) async {
    await tester.pumpWidget(const StableLinkApp());
    await tester.pumpAndSettle();

    expect(find.text('StableLink VPN'), findsOneWidget);
    expect(find.text('Не подключено'), findsOneWidget);
    expect(find.text('Подключено'), findsNothing);
    expect(
      find.textContaining('сетевой движок ещё не подключён'),
      findsOneWidget,
    );
  });

  testWidgets('shows an explicit error when the VPN engine is unavailable',
      (tester) async {
    await tester.pumpWidget(const StableLinkApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Подключить'));
    await tester.pumpAndSettle();

    expect(find.text('Ошибка подключения'), findsOneWidget);
    expect(
      find.text('VPN-движок ещё не подключён к приложению.'),
      findsOneWidget,
    );
    expect(find.text('Подключено'), findsNothing);
  });
  testWidgets('opens the settings page from the home screen', (tester) async {
    await tester.pumpWidget(const StableLinkApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();

    expect(find.text('Настройки'), findsOneWidget);
    expect(find.text('Конфиденциальность'), findsOneWidget);
  });

}
