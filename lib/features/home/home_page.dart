import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/controller/vpn_controller.dart';
import '../../core/diagnostics/app_error_reporter.dart';
import '../../core/diagnostics/local_event_log.dart';
import '../../core/engine/sing_box_diagnostics.dart';
import '../../core/models/connection_state.dart';
import '../../core/models/vpn_node.dart';
import '../../core/models/vpn_connection_request.dart';
import '../../core/models/vless_profile.dart';
import '../../core/import/vless_subscription_importer.dart';
import '../../core/repositories/shared_preferences_vpn_profile_repository.dart';
import '../../core/platform/platform_vpn.dart';
import '../../core/platform/vpn_platform.dart';
import '../../core/preferences/app_preferences.dart';
import '../settings/settings_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.vpnPlatform,
    this.preferences,
    this.eventLog,
    this.engineProcessInspector,
    this.onReduceMotionChanged,
  });

  /// Optional injection point for platform adapters and deterministic tests.
  final VpnPlatform? vpnPlatform;
  final AppPreferences? preferences;
  final LocalEventLog? eventLog;
  final EngineProcessInspector? engineProcessInspector;
  final ValueChanged<bool>? onReduceMotionChanged;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final VpnController _controller;
  late final LocalEventLog _eventLog;
  String? _selectedNodeId;
  List<StoredVlessProfile> _profiles = const [];
  SharedPreferencesVpnProfileRepository? _profileRepository;
  bool _profilesReady = false;

  @override
  void initState() {
    super.initState();
    _eventLog = widget.eventLog ?? LocalEventLog();
    _controller = VpnController(
      platform: widget.vpnPlatform ?? PlatformVpn(),
      errorReporter: AppErrorReporter(_eventLog),
    )..addListener(_onControllerChanged);
    unawaited(_controller.initialize());
    unawaited(_loadProfiles());
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    final repository = SharedPreferencesVpnProfileRepository(prefs);
    if (!mounted) return;
    setState(() {
      _profileRepository = repository;
      _profiles = repository.loadAll();
      _selectedNodeId = _profiles.isEmpty ? null : _profiles.first.id;
      _profilesReady = true;
    });
  }

  Future<void> _showImportDialog() async {
    final result = await showDialog<List<VlessProfile>>(
      context: context,
      builder: (dialogContext) => const _ImportSubscriptionDialog(),
    );

    if (result == null || result.isEmpty || !mounted) return;

    final repository = _profileRepository;
    if (repository == null) return;

    final additions = result.map((profile) {
      final id = '${profile.uuid}@${profile.server}:${profile.serverPort}';
      return StoredVlessProfile(
        id: id,
        name: profile.effectiveDisplayName,
        profile: profile,
      );
    }).toList();

    final merged = [..._profiles];
    for (final item in additions) {
      merged.removeWhere((old) => old.id == item.id);
      merged.add(item);
    }

    await repository.saveAll(merged);
    if (!mounted) return;

    setState(() {
      _profiles = merged;
      _selectedNodeId ??= additions.first.id;
    });

    _showMessage('Импортировано профилей: ${result.length}.');
  }

  Future<void> _removeSelectedProfile() async {
    final id = _selectedNodeId;
    final repository = _profileRepository;
    if (id == null || repository == null) return;
    final updated = _profiles.where((p) => p.id != id).toList();
    await repository.saveAll(updated);
    if (!mounted) return;
    setState(() {
      _profiles = updated;
      _selectedNodeId = updated.isEmpty ? null : updated.first.id;
    });
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedMatches = _profiles
        .where((p) => p.id == _selectedNodeId)
        .toList();
    final selectedProfile = selectedMatches.isEmpty
        ? null
        : selectedMatches.first;
    final VpnNode? selected = selectedProfile == null
        ? null
        : VpnNode(
            id: selectedProfile.id,
            name: selectedProfile.name,
            protocol: 'VLESS / sing-box',
            region: selectedProfile.profile.server,
          );
    final bool isConnected = _controller.state == VpnConnectionState.connected;

    return Scaffold(
      appBar: AppBar(
        title: const Text('StableLink VPN'),
        centerTitle: false,
        actions: [
          IconButton(
            tooltip: 'Настройки',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => SettingsPage(
                  preferences: widget.preferences,
                  eventLog: _eventLog,
                  engineProcessInspector: widget.engineProcessInspector,
                  onReduceMotionChanged: widget.onReduceMotionChanged,
                ),
              ),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const SizedBox(height: 18),
              Icon(
                isConnected ? Icons.shield : Icons.shield_outlined,
                size: 76,
                color: isConnected ? Colors.greenAccent : Colors.blueAccent,
              ),
              const SizedBox(height: 16),
              Semantics(
                key: const ValueKey<String>('connection-status-semantics'),
                container: true,
                excludeSemantics: true,
                liveRegion: true,
                label: 'Состояние подключения',
                value: _statusTitle(_controller.state),
                child: Text(
                  _statusTitle(_controller.state),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _statusDescription(_controller.state),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: Colors.white70),
              ),
              if (_controller.errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _controller.errorMessage!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.orangeAccent),
                ),
              ],
              const SizedBox(height: 28),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Импортированные серверы'),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        key: const ValueKey<String>('profile-selector'),
                        initialValue: _selectedNodeId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'VPN-сервер',
                          border: OutlineInputBorder(),
                        ),
                        items: _profiles
                            .map(
                              (item) => DropdownMenuItem<String>(
                                value: item.id,
                                child: Text(item.name),
                              ),
                            )
                            .toList(),
                        onChanged:
                            _controller.isBusy ||
                                isConnected ||
                                _profiles.isEmpty
                            ? null
                            : (String? value) {
                                if (value != null) {
                                  setState(() => _selectedNodeId = value);
                                }
                              },
                      ),
                      const SizedBox(height: 10),
                      if (selectedProfile != null)
                        Text(
                          selectedProfile.profile.safeSummary,
                          style: const TextStyle(color: Colors.white60),
                        ),
                      const SizedBox(height: 8),
                      if (_profiles.isEmpty)
                        const Text(
                          'Серверов пока нет. Добавьте ссылку или подписку.',
                          style: TextStyle(color: Colors.white60),
                        ),
                      if (_profiles.isNotEmpty)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: _controller.isBusy || isConnected
                                ? null
                                : _removeSelectedProfile,
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Удалить сервер'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _controller.isBusy || isConnected || selected == null
                    ? null
                    : () => unawaited(
                        _controller.connect(
                          VpnConnectionRequest(
                            node: selected,
                            profile: selectedProfile!.profile,
                          ),
                        ),
                      ),
                icon: const Icon(Icons.power_settings_new),
                label: const Text('Подключить'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _controller.canDisconnect && !_controller.isBusy
                    ? () => unawaited(_controller.disconnect())
                    : null,
                icon: const Icon(Icons.power_off_outlined),
                label: const Text('Отключить'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _profilesReady ? _showImportDialog : null,
                icon: const Icon(Icons.add_link),
                label: const Text('Добавить подписку'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
              ),
              const SizedBox(height: 24),
              const _InfoTile(
                icon: Icons.speed,
                title: 'Диагностика',
                subtitle:
                    'Проверка станет доступна после интеграции VPN-движка',
              ),
              const _InfoTile(
                icon: Icons.autorenew,
                title: 'Автовосстановление',
                subtitle: 'Недоступно до реализации и тестирования туннеля',
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _statusTitle(VpnConnectionState state) => switch (state) {
    VpnConnectionState.disconnected => 'Не подключено',
    VpnConnectionState.preparing => 'Подготовка',
    VpnConnectionState.connecting => 'Подключение',
    VpnConnectionState.connected => 'Подключено',
    VpnConnectionState.reconnecting => 'Восстановление соединения',
    VpnConnectionState.disconnecting => 'Отключение',
    VpnConnectionState.error => 'Ошибка подключения',
  };

  String _statusDescription(VpnConnectionState state) => switch (state) {
    VpnConnectionState.disconnected => 'Туннель не активен. Наличие профиля не означает, что VPN-движок запущен.',
    VpnConnectionState.preparing => 'Подготовка платформенной VPN-службы.',
    VpnConnectionState.connecting => 'Ожидание подтверждения от VPN-службы.',
    VpnConnectionState.connected =>
      'VPN-служба подтвердила активное соединение.',
    VpnConnectionState.reconnecting => 'Попытка восстановить соединение.',
    VpnConnectionState.disconnecting => 'Остановка VPN-соединения.',
    VpnConnectionState.error =>
      'Соединение не установлено. Проверьте сообщение об ошибке ниже.',
  };

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _ImportSubscriptionDialog extends StatefulWidget {
  const _ImportSubscriptionDialog();

  @override
  State<_ImportSubscriptionDialog> createState() =>
      _ImportSubscriptionDialogState();
}

class _ImportSubscriptionDialogState extends State<_ImportSubscriptionDialog> {
  late final TextEditingController _input;
  String? _error;
  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    _input = TextEditingController();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    if (_isImporting) return;

    setState(() {
      _isImporting = true;
      _error = null;
    });

    try {
      final profiles = await const VlessSubscriptionImporter().importInput(
        _input.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(profiles);
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error =
              'Не удалось выполнить импорт. Проверьте адрес и подключение.';
        });
      }
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Добавить подписку'),
      content: SizedBox(
        width: 520,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.62,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Вставьте VLESS-ссылку, Base64-текст или HTTPS-адрес подписки.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _input,
                  minLines: 3,
                  maxLines: 7,
                  keyboardType: TextInputType.multiline,
                  decoration: const InputDecoration(
                    hintText: 'vless://… или https://…',
                    border: OutlineInputBorder(),
                    alignLabelWithHint: true,
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.orangeAccent),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _isImporting ? null : _import,
          child: _isImporting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Импортировать'),
        ),
      ],
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: Colors.blueAccent),
      title: Text(title),
      subtitle: Text(subtitle),
    );
  }
}
