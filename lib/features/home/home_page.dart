import 'package:flutter/material.dart';
import '../../core/models/vpn_node.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _isConnected = false;
  String _selectedNodeId = 'ee-tallinn-01';

  final List<VpnNode> _demoNodes = const [
    VpnNode(
      id: 'ee-tallinn-01',
      name: 'Estonia · Tallinn',
      protocol: 'VLESS / sing-box',
      region: 'EE',
    ),
    VpnNode(
      id: 'de-frankfurt-01',
      name: 'Germany · Frankfurt',
      protocol: 'VLESS / sing-box',
      region: 'DE',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final selected = _demoNodes.firstWhere(
      (node) => node.id == _selectedNodeId,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('StableLink VPN'),
        centerTitle: false,
        actions: [
          IconButton(
            tooltip: 'Настройки — скоро',
            onPressed: () => _showMessage('Раздел настроек будет добавлен позже.'),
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
                _isConnected ? Icons.shield : Icons.shield_outlined,
                size: 76,
                color: _isConnected ? Colors.greenAccent : Colors.blueAccent,
              ),
              const SizedBox(height: 16),
              Text(
                _isConnected ? 'Подключено (демо)' : 'Не подключено',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Это интерфейсный прототип. VPN-туннель пока не создаётся.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.white70,
                    ),
              ),
              const SizedBox(height: 28),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Выбранный сервер'),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        value: _selectedNodeId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                        ),
                        items: _demoNodes
                            .map(
                              (node) => DropdownMenuItem(
                                value: node.id,
                                child: Text(node.name),
                              ),
                            )
                            .toList(),
                        onChanged: _isConnected
                            ? null
                            : (value) {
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
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () => _showMessage(
                  'Демо-кнопка: интеграция sing-box ещё не выполнена.',
                ),
                icon: const Icon(Icons.power_settings_new),
                label: const Text('Подключить'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _showMessage(
                  'Импорт подписок будет реализован после добавления безопасного parser.',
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
                subtitle: 'Задержка, DNS и HTTPS — появятся после интеграции движка',
              ),
              const _InfoTile(
                icon: Icons.autorenew,
                title: 'Автовосстановление',
                subtitle: 'Планируется для следующего этапа MVP',
              ),
            ],
          ),
        ),
      ),
    );
  }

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
