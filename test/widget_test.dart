import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stablelink_vpn/app.dart';
import 'package:stablelink_vpn/core/accessibility/no_motion_page_transitions_builder.dart';
import 'package:stablelink_vpn/core/preferences/app_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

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

  testWidgets('announces connection state through a live semantic region',
      (tester) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);

    await tester.pumpWidget(const StableLinkApp());
    await tester.pumpAndSettle();

    final SemanticsData status =
        tester.getSemantics(find.bySemanticsLabel('Состояние подключения'));
    expect(status.flags, contains(SemanticsFlag.isLiveRegion));
    expect(status.value, 'Не подключено');
  });

  testWidgets('reacts to OS reduced-motion accessibility changes',
      (tester) async {
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const StableLinkApp());
    await tester.pumpAndSettle();

    BuildContext context = tester.element(find.text('Не подключено'));
    expect(_usesNoMotionTransitions(context), isFalse);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();

    context = tester.element(find.text('Не подключено'));
    expect(_usesNoMotionTransitions(context), isTrue);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(reduceMotion: true);
    await tester.pump();

    context = tester.element(find.text('Не подключено'));
    expect(_usesNoMotionTransitions(context), isTrue);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await tester.pump();

    context = tester.element(find.text('Не подключено'));
    expect(_usesNoMotionTransitions(context), isFalse);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
  });

  testWidgets('applies the saved reduced-motion preference app-wide',
      (tester) async {
    final preferences = AppPreferences();
    await preferences.setReduceMotion(true);

    await tester.pumpWidget(StableLinkApp(preferences: preferences));
    await tester.pumpAndSettle();

    final BuildContext context = tester.element(find.text('Не подключено'));
    expect(_usesNoMotionTransitions(context), isTrue);
  });

  testWidgets('updates app-wide reduced motion immediately from Settings',
      (tester) async {
    final preferences = AppPreferences();
    await tester.pumpWidget(StableLinkApp(preferences: preferences));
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

  testWidgets('in-app preference cannot override system reduced motion',
      (tester) async {
    final preferences = AppPreferences();
    await preferences.setReduceMotion(true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(reduceMotion: true);

    await tester.pumpWidget(StableLinkApp(preferences: preferences));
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
  return Theme.of(context)
      .pageTransitionsTheme.builders.values
      .every((builder) => builder is NoMotionPageTransitionsBuilder);
}
