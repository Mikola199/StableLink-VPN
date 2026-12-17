import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/controller/vpn_controller.dart';
import '../../core/models/connection_state.dart';
import '../../core/models/vpn_node.dart';
import '../../core/platform/platform_vpn.dart';
import '../../core/platform/vpn_platform.dart';
import '../../core/preferences/app_preferences.dart';
import '../settings/settings_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.vpnPlatform,
    this.preferences,
    this.onReduceMotionChanged,
  });

  /// Optional injection point for platform adapters and deterministic tests.
  final VpnPlatform? vpnPlatform;
  final AppPreferences? preferences;
  final ValueChanged<bool>? onReduceMotionChanged;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final VpnController _controller;
  String _selectedNodeId = 'ee-tallinn-01';

  final List<VpnNode> _demoNodes = const [
    VpnNode(
      id: 'ee-tallinn-01',
      name: 'Эстония · Таллин',
      protocol: 'VLESS / sing-box',
      region: 'EE',
    ),
    VpnNode(
      id: 'de-frankfurt-01',
      name: 'Германия · Франкфурт',
      protocol: 'VLESS / sing-box',
      region: 'DE',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _controller = VpnController(
      platform: widget.vpnPlatform ?? PlatformVpn(),
    )..addListener(_onControllerChanged);
    unawaited(_controller.initialize());
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final VpnNode selected = _demoNodes.firstWhere(
      (VpnNode node) => node.id == _selectedNodeId,
    );
    final bool isConnected =
        _controller.state == VpnConnectionState.connected;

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
                container: true,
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
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.white70,
                    ),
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
                      const Text('Демонстрационные узлы'),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        key: const ValueKey<String>('demo-node-selector'),
                        value: _selectedNodeId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Демонстрационный узел',
                          border: OutlineInputBorder(),
                        ),
                        items: _demoNodes
                            .map(
                              (VpnNode node) => DropdownMenuItem<String>(
                                value: node.id,
                                child: Text(node.name),
                              ),
                            )
                            .toList(),
                        onChanged: _controller.isBusy || isConnected
                            ? null
                            : (String? value) {
                                if (value != null) {
                                  setState(() => _selectedNodeId = value);
                                }
                              },
                      ),
                      const SizedBox(height: 10),
                      Text(
                        selected.protocol,
                        style: const TextStyle(color: Colors.white60),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Это тестовые записи, а не адреса действующих VPN-серверов.',
                        style: TextStyle(color: Colors.white60),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _controller.isBusy || isConnected
                    ? null
                    : () => unawaited(_controller.connect(selected)),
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
                onPressed: () => _showMessage(
                  'Импорт подписок появится после реализации безопасного парсера.',
                ),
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
                subtitle: 'Задержка, DNS и HTTPS — после интеграции VPN-движка',
              ),
              const _InfoTile(
                icon: Icons.autorenew,
                title: 'Автовосстановление',
                subtitle: 'Планируется после реализации и тестирования туннеля',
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
        VpnConnectionState.disconnected =>
          'Туннель не активен. В текущей сборке сетевой движок ещё не подключён.',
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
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
