import 'package:flutter_test/flutter_test.dart';
import 'package:stablelink_vpn/app.dart';

void main() {
  testWidgets('shows StableLink VPN scaffold and demo warning', (tester) async {
    await tester.pumpWidget(const StableLinkApp());

    expect(find.text('StableLink VPN'), findsOneWidget);
    expect(find.text('Не подключено'), findsOneWidget);
    expect(
      find.text('Это интерфейсный прототип. VPN-туннель пока не создаётся.'),
      findsOneWidget,
    );
  });
}
