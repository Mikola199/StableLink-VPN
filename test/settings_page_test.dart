import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stablelink_vpn/core/preferences/app_preferences.dart';
import 'package:stablelink_vpn/core/diagnostics/local_event_log.dart';
import 'package:stablelink_vpn/core/engine/sing_box_diagnostics.dart';
import 'package:stablelink_vpn/features/settings/settings_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('shows honest implementation status and privacy guidance', (
    tester,
  ) async {
    // Check all settings content in a tall test viewport; this test is
    // about content, while scrolling is covered by dedicated tests.
    tester.view.physicalSize = const Size(1280, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(home: _testSettingsPage(preferences: AppPreferences())),
    );
    await tester.pumpAndSettle();

    expect(find.text('Настройки'), findsOneWidget);

    final expectedSettingsContent = <Finder>[
      find.text('Компактный интерфейс'),
      find.text('Уменьшить анимацию'),
      find.text('Сетевое соединение'),
      find.text('Не запущено'),
      find.text('Исполняемый файл sing-box'),
      find.text('Диагностика sing-box'),
      find.text('Импорт конфигураций'),
      find.text('Конфиденциальность'),
      find.textContaining('нельзя публиковать'),
    ];
    for (final Finder item in expectedSettingsContent) {
      expect(item, findsOneWidget);
    }
  });

  testWidgets('saves presentation preference after toggle', (tester) async {
    final preferences = AppPreferences();
    await tester.pumpWidget(
      MaterialApp(home: _testSettingsPage(preferences: preferences)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Компактный интерфейс'));
    await tester.pumpAndSettle();

    expect(await preferences.loadCompactLayout(), isTrue);
  });

  testWidgets('compact layout preference changes settings density', (
    tester,
  ) async {
    final preferences = AppPreferences();
    await tester.pumpWidget(
      MaterialApp(home: _testSettingsPage(preferences: preferences)),
    );
    await tester.pumpAndSettle();

    ListView settingsList() => tester.widget<ListView>(find.byType(ListView));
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
        home: _testSettingsPage(preferences: AppPreferences(), eventLog: log),
      ),
    );
    await tester.pumpAndSettle();

    final eventLabel = find.text('Приложение запущено');
    await tester.scrollUntilVisible(eventLabel, 300);
    expect(eventLabel, findsOneWidget);
    await tester.tap(find.byTooltip('Очистить журнал'));
    await tester.pumpAndSettle();
    final emptyJournalLabel = find.text('Записей пока нет');
    await tester.scrollUntilVisible(emptyJournalLabel, 300);
    expect(emptyJournalLabel, findsOneWidget);
    expect(await log.readEvents(), isEmpty);
  });

  testWidgets('notifies the application when reduced motion is changed', (
    tester,
  ) async {
    final preferences = AppPreferences();
    bool? notifiedValue;
    await tester.pumpWidget(
      MaterialApp(
        home: _testSettingsPage(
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

  testWidgets('settings content exposes semantic section headers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(home: _testSettingsPage(preferences: AppPreferences())),
      );
      await tester.pumpAndSettle();

      final headingText = find.text('Внешний вид и доступность');
      await tester.scrollUntilVisible(headingText, 300);
      final headingNode = tester.getSemantics(headingText);
      expect(headingNode.getSemanticsData().headingLevel, 2);
    } finally {
      semantics.dispose();
    }
  });
}

SettingsPage _testSettingsPage({
  AppPreferences? preferences,
  LocalEventLog? eventLog,
  ValueChanged<bool>? onReduceMotionChanged,
}) {
  return SettingsPage(
    preferences: preferences,
    eventLog: eventLog,
    onReduceMotionChanged: onReduceMotionChanged,
    engineProcessInspector: _FakeEngineProcessInspector(),
  );
}

class _FakeEngineProcessInspector implements EngineProcessInspector {
  @override
  Future<EngineProcessStatus> inspect() async {
    return EngineProcessStatus.unavailable;
  }
}
