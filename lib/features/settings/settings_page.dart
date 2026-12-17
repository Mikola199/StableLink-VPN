import 'package:flutter/material.dart';

import '../../core/preferences/app_preferences.dart';
import '../../core/diagnostics/app_error_reporter.dart';
import '../../core/diagnostics/local_event_log.dart';

/// Settings page for presentation preferences and implementation transparency.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    this.preferences,
    this.eventLog,
    this.onReduceMotionChanged,
  });

  final AppPreferences? preferences;
  final LocalEventLog? eventLog;
  final ValueChanged<bool>? onReduceMotionChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final AppPreferences _preferences;
  late final LocalEventLog _eventLog;
  late final AppErrorReporter _errorReporter;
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
    _loadPreferences();
    _loadEvents();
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
                  title: 'Сетевой движок',
                  value: 'Не подключён',
                  icon: Icons.pause_circle_outline,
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
                  ..._events.take(10).map(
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
          header: true,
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
