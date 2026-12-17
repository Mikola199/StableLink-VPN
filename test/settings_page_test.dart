import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stablelink_vpn/core/preferences/app_preferences.dart';
import 'package:stablelink_vpn/core/diagnostics/local_event_log.dart';
import 'package:stablelink_vpn/features/settings/settings_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('shows honest implementation status and privacy guidance',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: SettingsPage(preferences: AppPreferences())),
    );
    await tester.pumpAndSettle();

    expect(find.text('Настройки'), findsOneWidget);
    expect(find.text('Сетевой движок'), findsOneWidget);
    expect(find.text('Не подключён'), findsOneWidget);
    expect(find.text('Импорт конфигураций'), findsOneWidget);
    expect(find.text('Конфиденциальность'), findsOneWidget);
    expect(find.textContaining('нельзя публиковать'), findsOneWidget);
    expect(find.text('Компактный интерфейс'), findsOneWidget);
    expect(find.text('Уменьшить анимацию'), findsOneWidget);
  });

  testWidgets('saves presentation preference after toggle', (tester) async {
    final preferences = AppPreferences();
    await tester.pumpWidget(
      MaterialApp(home: SettingsPage(preferences: preferences)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Компактный интерфейс'));
    await tester.pumpAndSettle();

    expect(await preferences.loadCompactLayout(), isTrue);
  });

  testWidgets('compact layout preference changes settings density',
      (tester) async {
    final preferences = AppPreferences();
    await tester.pumpWidget(
      MaterialApp(home: SettingsPage(preferences: preferences)),
    );
    await tester.pumpAndSettle();

    ListView settingsList() =>
        tester.widget<ListView>(find.byType(ListView));
    ListTileTheme densityTheme() => tester.widget<ListTileTheme>(
          find.ancestor(
            of: find.byType(ListView),
            matching: find.byType(ListTileTheme),
          ),
        );

    expect(settingsList().padding, const EdgeInsets.all(20));
    expect(densityTheme().data.dense, isFalse);

    await tester.tap(find.text('Компактный интерфейс'));
    await tester.pumpAndSettle();

    expect(settingsList().padding, const EdgeInsets.all(12));
    expect(densityTheme().data.dense, isTrue);
    expect(densityTheme().data.visualDensity, VisualDensity.standard);
    expect(await preferences.loadCompactLayout(), isTrue);
  });

  testWidgets('shows and clears the local diagnostic journal', (tester) async {
    final log = LocalEventLog();
    await log.record(DiagnosticEventCode.appStarted);
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(preferences: AppPreferences(), eventLog: log),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Приложение запущено'), findsOneWidget);
    await tester.tap(find.byTooltip('Очистить журнал'));
    await tester.pumpAndSettle();
    expect(find.text('Записей пока нет'), findsOneWidget);
    expect(await log.readEvents(), isEmpty);
  });

  testWidgets('notifies the application when reduced motion is changed',
      (tester) async {
    final preferences = AppPreferences();
    bool? notifiedValue;
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(
          preferences: preferences,
          onReduceMotionChanged: (value) => notifiedValue = value,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Уменьшить анимацию'));
    await tester.pumpAndSettle();

    expect(await preferences.loadReduceMotion(), isTrue);
    expect(notifiedValue, isTrue);
  });

  testWidgets('settings content exposes semantic section headers',
      (tester) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    await tester.pumpWidget(
      MaterialApp(home: SettingsPage(preferences: AppPreferences())),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.text('Внешний вид и доступность')).flags,
      contains(SemanticsFlag.isHeader),
    );
  });

}
