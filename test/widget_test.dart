import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stablelink_vpn/app.dart';
import 'package:stablelink_vpn/core/accessibility/no_motion_page_transitions_builder.dart';
import 'package:stablelink_vpn/core/engine/sing_box_diagnostics.dart';
import 'package:stablelink_vpn/core/preferences/app_preferences.dart';
import 'package:stablelink_vpn/core/models/connection_state.dart';
import 'package:stablelink_vpn/core/models/vpn_connection_request.dart';
import 'package:stablelink_vpn/core/platform/vpn_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('shows the disconnected state and does not fake a connection', (
    tester,
  ) async {
    await tester.pumpWidget(_testApp());
    await tester.pumpAndSettle();

    expect(find.text('StableLink VPN'), findsOneWidget);
    expect(find.text('Не подключено'), findsOneWidget);
    expect(find.text('Подключено'), findsNothing);
    expect(
      find.textContaining('Туннель не активен.'),
      findsOneWidget,
    );
  });

  testWidgets('shows an explicit error when the VPN engine is unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(_testApp());
    await tester.pumpAndSettle();

    // HomePage uses ListView; scroll until its lazily-built action exists.
    final importButton = find.text('Добавить подписку');
    await tester.scrollUntilVisible(importButton, 300);
    await tester.tap(importButton);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'vless://123e4567-e89b-12d3-a456-426614174000@example.com:443?security=tls&type=tcp&sni=example.com#Test',
    );
    await tester.tap(find.text('Импортировать'));
    await tester.pumpAndSettle();

    expect(find.text('Test'), findsOneWidget);

    final connectButton = find.text('Подключить');
    await tester.scrollUntilVisible(connectButton, 300);
    await tester.tap(connectButton);
    await tester.pumpAndSettle();

    final status = find.byKey(

      const ValueKey<String>('connection-status-semantics'),

    );

    await tester.drag(find.byType(ListView), const Offset(0, 1200));
    await tester.pumpAndSettle();
    expect(status, findsOneWidget);

    await tester.pumpAndSettle();

    expect(find.text('Ошибка подключения'), findsOneWidget);
    expect(
      find.text('VPN-движок ещё не подключён к приложению.'),
      findsOneWidget,
    );
    expect(find.text('Подключено'), findsNothing);
  });
  testWidgets('opens the settings page from the home screen', (tester) async {
    await tester.pumpWidget(_testApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();

    expect(find.text('Настройки'), findsOneWidget);
    final privacyHeading = find.text('Конфиденциальность');
    await tester.scrollUntilVisible(privacyHeading, 300);
    expect(privacyHeading, findsOneWidget);
  });

  testWidgets('announces connection state through a live semantic region', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(_testApp());
      await tester.pumpAndSettle();

      final statusNode = tester.getSemantics(
        find.byKey(const ValueKey<String>('connection-status-semantics')),
      );
      final status = statusNode.getSemanticsData();
      expect(status.flagsCollection.isLiveRegion, isTrue);
      expect(status.label, 'Состояние подключения');
      expect(status.value, 'Не подключено');
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('reacts to OS reduced-motion accessibility changes', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(_testApp());
    await tester.pumpAndSettle();

    BuildContext context = tester.element(find.text('Не подключено'));
    expect(_usesNoMotionTransitions(context), isFalse);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pumpAndSettle();

    context = tester.element(find.text('Не подключено'));
    expect(_usesNoMotionTransitions(context), isTrue);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(reduceMotion: true);
    await tester.pumpAndSettle();

    context = tester.element(find.text('Не подключено'));
    expect(_usesNoMotionTransitions(context), isTrue);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await tester.pumpAndSettle();

    context = tester.element(find.text('Не подключено'));
    expect(_usesNoMotionTransitions(context), isFalse);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
  });

  testWidgets('applies the saved reduced-motion preference app-wide', (
    tester,
  ) async {
    final preferences = AppPreferences();
    await preferences.setReduceMotion(true);

    await tester.pumpWidget(_testApp(preferences: preferences));
    await tester.pumpAndSettle();

    final BuildContext context = tester.element(find.text('Не подключено'));
    expect(_usesNoMotionTransitions(context), isTrue);
  });

  testWidgets('updates app-wide reduced motion immediately from Settings', (
    tester,
  ) async {
    final preferences = AppPreferences();
    await tester.pumpWidget(_testApp(preferences: preferences));
    await tester.pumpAndSettle();

    BuildContext context = tester.element(find.text('Не подключено'));
    expect(_usesNoMotionTransitions(context), isFalse);

    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Уменьшить анимацию'));
    await tester.pumpAndSettle();

    context = tester.element(find.text('Настройки'));
    expect(_usesNoMotionTransitions(context), isTrue);
    expect(await preferences.loadReduceMotion(), isTrue);

    await tester.tap(find.text('Уменьшить анимацию'));
    await tester.pumpAndSettle();
    context = tester.element(find.text('Настройки'));
    expect(_usesNoMotionTransitions(context), isFalse);
    expect(await preferences.loadReduceMotion(), isFalse);
  });

  testWidgets('in-app preference cannot override system reduced motion', (
    tester,
  ) async {
    final preferences = AppPreferences();
    await preferences.setReduceMotion(true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(reduceMotion: true);

    await tester.pumpWidget(_testApp(preferences: preferences));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Настройки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Уменьшить анимацию'));
    await tester.pumpAndSettle();

    expect(await preferences.loadReduceMotion(), isFalse);
    final BuildContext context = tester.element(find.text('Настройки'));
    expect(_usesNoMotionTransitions(context), isTrue);
  });
}

bool _usesNoMotionTransitions(BuildContext context) {
  return Theme.of(context).pageTransitionsTheme.builders.values
      .every((builder) => builder is NoMotionPageTransitionsBuilder);
}

class _WidgetTestVpnPlatform implements VpnPlatform {
  @override
  Stream<VpnConnectionState> get connectionStates =>
      Stream<VpnConnectionState>.multi((controller) {});

  @override
  Future<void> initialize() async {}

  @override
  Future<void> connect(VpnConnectionRequest request) async {
    throw UnsupportedError('VPN engine is unavailable in widget tests.');
  }

  @override
  Future<void> disconnect() async {}
}

StableLinkApp _testApp({AppPreferences? preferences}) {
  return StableLinkApp(
    preferences: preferences,
    vpnPlatform: _WidgetTestVpnPlatform(),
    engineProcessInspector: _FakeEngineProcessInspector(),
  );
}

class _FakeEngineProcessInspector implements EngineProcessInspector {
  @override
  Future<EngineProcessStatus> inspect() async {
    return EngineProcessStatus.unavailable;
  }
}
