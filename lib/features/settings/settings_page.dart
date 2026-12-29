import 'package:material_ui/material_ui.dart';

import '../../core/preferences/app_preferences.dart';
import '../../core/diagnostics/app_error_reporter.dart';
import '../../core/diagnostics/local_event_log.dart';
import '../../core/engine/sing_box_diagnostics.dart';

/// Settings page for presentation preferences and implementation transparency.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    this.preferences,
    this.eventLog,
    this.engineProcessInspector,
    this.onReduceMotionChanged,
  });

  final AppPreferences? preferences;
  final LocalEventLog? eventLog;
  final EngineProcessInspector? engineProcessInspector;
  final ValueChanged<bool>? onReduceMotionChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final AppPreferences _preferences;
  late final LocalEventLog _eventLog;
  late final AppErrorReporter _errorReporter;
  late final SingBoxDiagnostics _engineDiagnostics;
  EngineDiagnosticsResult? _engineResult;
  bool _isCheckingEngine = false;
  List<DiagnosticEvent> _events = const [];
  bool _isLoading = true;
  bool _compactLayout = false;
  bool _reduceMotion = false;
  String? _storageError;

  @override
  void initState() {
    super.initState();
    _preferences = widget.preferences ?? AppPreferences();
    _eventLog = widget.eventLog ?? LocalEventLog();
    _errorReporter = AppErrorReporter(_eventLog);
    _engineDiagnostics = SingBoxDiagnostics(
      processInspector:
          widget.engineProcessInspector ??
          const WindowsTasklistProcessInspector(),
    );
    _loadPreferences();
    _loadEvents();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkEngine();
    });
  }

  Future<void> _loadPreferences() async {
    try {
      final values = await Future.wait<bool>([
        _preferences.loadCompactLayout(),
        _preferences.loadReduceMotion(),
      ]);
      if (!mounted) return;
      setState(() {
        _compactLayout = values[0];
        _reduceMotion = values[1];
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _storageError = 'Не удалось загрузить настройки устройства.';
      });
      await _errorReporter.preferencesLoadFailed();
    }
  }

  Future<void> _updatePreference({
    required bool value,
    required bool compact,
  }) async {
    final previous = compact ? _compactLayout : _reduceMotion;
    setState(() {
      if (compact) {
        _compactLayout = value;
      } else {
        _reduceMotion = value;
      }
      _storageError = null;
    });
    try {
      if (compact) {
        await _preferences.setCompactLayout(value);
      } else {
        await _preferences.setReduceMotion(value);
        widget.onReduceMotionChanged?.call(value);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (compact) {
          _compactLayout = previous;
        } else {
          _reduceMotion = previous;
        }
        _storageError = 'Не удалось сохранить настройку. Изменение отменено.';
      });
      await _errorReporter.preferencesSaveFailed();
    }
  }

  Future<void> _loadEvents() async {
    try {
      final events = await _eventLog.readEvents();
      if (mounted) setState(() => _events = events);
    } catch (_) {
      // The diagnostics panel is optional and must not break settings.
    }
  }

  Future<void> _checkEngine() async {
    if (!mounted || _isCheckingEngine) return;
    setState(() => _isCheckingEngine = true);

    EngineDiagnosticsResult result;
    try {
      // This performs a bounded version check and a read-only process query.
      // It does not start the engine or create a network tunnel.
      result = await _engineDiagnostics.inspect();
    } catch (_) {
      result = const EngineDiagnosticsResult(
        status: EngineDiagnosticsStatus.versionCheckFailed,
        message: 'Не удалось выполнить проверку sing-box.',
      );
    }

    if (!mounted) return;
    setState(() {
      _engineResult = result;
      _isCheckingEngine = false;
    });
  }

  String get _engineProcessStatusLabel {
    if (_isCheckingEngine) return 'Проверка…';
    switch (_engineResult?.processStatus) {
      case EngineProcessStatus.running:
        return 'Запущен';
      case EngineProcessStatus.notRunning:
        return 'Не запущен';
      case EngineProcessStatus.unavailable:
      case null:
        return 'Не удалось проверить';
    }
  }

  IconData get _engineProcessStatusIcon {
    switch (_engineResult?.processStatus) {
      case EngineProcessStatus.running:
        return Icons.play_circle_outline;
      case EngineProcessStatus.notRunning:
        return Icons.pause_circle_outline;
      case EngineProcessStatus.unavailable:
      case null:
        return Icons.help_outline;
    }
  }

  Future<void> _clearEvents() async {
    try {
      await _eventLog.clear();
      if (mounted) setState(() => _events = const []);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _storageError = 'Не удалось очистить локальный журнал.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListTileTheme(
            data: ListTileThemeData(
              dense: _compactLayout,
              // Keep the standard tap-target height in compact mode.
              visualDensity: VisualDensity.standard,
            ),
            child: ListView(
              padding: EdgeInsets.all(_compactLayout ? 12 : 20),
              children: [
                const _SectionTitle('Приложение'),
                const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('StableLink VPN'),
                  subtitle: Text('Версия 0.1.0 · предварительная сборка'),
                ),
                const Divider(),
                const _SectionTitle('Внешний вид и доступность'),
                if (_isLoading)
                  const LinearProgressIndicator()
                else ...[
                  SwitchListTile(
                    secondary: const Icon(Icons.view_agenda_outlined),
                    title: const Text('Компактный интерфейс'),
                    subtitle: const Text(
                      'Сокращает вертикальные отступы в настройках.',
                    ),
                    value: _compactLayout,
                    onChanged: (value) =>
                        _updatePreference(value: value, compact: true),
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.motion_photos_off_outlined),
                    title: const Text('Уменьшить анимацию'),
                    subtitle: const Text(
                      'Отключает анимацию переходов между экранами. '
                      'Также учитывается настройка устройства.',
                    ),
                    value: _reduceMotion,
                    onChanged: (value) =>
                        _updatePreference(value: value, compact: false),
                  ),
                ],
                if (_storageError != null)
                  ListTile(
                    leading: const Icon(Icons.warning_amber_outlined),
                    title: Text(_storageError!),
                  ),
                const Divider(),
                const _SectionTitle('Состояние функций'),
                const _StatusRow(
                  title: 'Сетевое соединение',
                  value: 'Не запущено',
                  icon: Icons.pause_circle_outline,
                ),
                _StatusRow(
                  title: 'Исполняемый файл sing-box',
                  value: _isCheckingEngine
                      ? 'Проверка…'
                      : _engineResult?.isReady == true
                      ? 'Обнаружен · ${_engineResult!.version}'
                      : _engineResult?.message ?? 'Проверка ещё не выполнена',
                  icon: _isCheckingEngine
                      ? Icons.hourglass_top
                      : _engineResult?.isReady == true
                      ? Icons.check_circle_outline
                      : Icons.warning_amber_outlined,
                ),
                _StatusRow(
                  title: 'Процесс sing-box',
                  value: _engineProcessStatusLabel,
                  icon: _engineProcessStatusIcon,
                ),
                ListTile(
                  leading: const Icon(Icons.memory_outlined),
                  title: const Text('Диагностика sing-box'),
                  subtitle: Text(
                    _isCheckingEngine
                        ? 'Проверяются файл, версия и наличие процесса.'
                        : _engineResult?.executablePath ??
                              _engineResult?.message ??
                              'Проверка расположения движка ещё не выполнена.',
                  ),
                  trailing: IconButton(
                    tooltip: 'Повторить проверку sing-box',
                    onPressed: _isCheckingEngine ? null : _checkEngine,
                    icon: const Icon(Icons.refresh),
                  ),
                ),
                const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('Важно о статусе процесса'),
                  subtitle: Text(
                    'Наличие sing-box.exe в списке процессов не подтверждает '
                    'сетевое соединение. Здесь отображается только факт '
                    'запуска процесса.',
                  ),
                  isThreeLine: true,
                ),
                const _StatusRow(
                  title: 'Импорт конфигураций',
                  value: 'Не реализован',
                  icon: Icons.pending_outlined,
                ),
                const _StatusRow(
                  title: 'Локальное хранилище секретов',
                  value: 'Не реализовано',
                  icon: Icons.pending_outlined,
                ),
                const _StatusRow(
                  title: 'Системная интеграция',
                  value: 'Не реализована',
                  icon: Icons.pending_outlined,
                ),
                const Divider(),
                const _SectionTitle('Диагностика устройства'),
                ListTile(
                  leading: const Icon(Icons.history),
                  title: const Text('Локальный журнал'),
                  subtitle: Text(
                    'Событий: ${_events.length}. Хранение до 14 дней, максимум 100 записей.',
                  ),
                  trailing: IconButton(
                    tooltip: 'Очистить журнал',
                    onPressed: _events.isEmpty ? null : _clearEvents,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
                if (_events.isEmpty)
                  const ListTile(title: Text('Записей пока нет'))
                else
                  ..._events
                      .take(10)
                      .map(
                        (event) => ListTile(
                          dense: true,
                          leading: const Icon(Icons.event_note_outlined),
                          title: Text(event.displayLabel),
                          subtitle: Text(event.timestamp.toLocal().toString()),
                        ),
                      ),
                const Divider(),
                const _SectionTitle('Конфиденциальность'),
                const ListTile(
                  leading: Icon(Icons.lock_outline),
                  title: Text('Не добавляйте секреты в отчёты и логи'),
                  subtitle: Text(
                    'Ссылки подписок, пароли, UUID и приватные ключи '
                    'нельзя публиковать или помещать в репозиторий.',
                  ),
                  isThreeLine: true,
                ),
                const ListTile(
                  leading: Icon(Icons.verified_user_outlined),
                  title: Text('Честный статус соединения'),
                  subtitle: Text(
                    'Приложение не должно показывать подключение без '
                    'подтверждения от платформенного адаптера.',
                  ),
                  isThreeLine: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 4),
    child: Semantics(
      headingLevel: 2,
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
    required this.title,
    required this.value,
    required this.icon,
  });

  final String title;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    trailing: Text(value, textAlign: TextAlign.end),
  );
}
