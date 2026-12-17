import 'package:flutter/material.dart';

/// Read-only settings and transparency page for the current MVP.
/// Controls that are not implemented are deliberately not presented as toggles.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: const [
          _SectionTitle('Приложение'),
          ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('StableLink VPN'),
            subtitle: Text('Версия 0.1.0 · предварительная сборка'),
          ),
          Divider(),
          _SectionTitle('Состояние функций'),
          _StatusRow(
            title: 'Сетевой движок',
            value: 'Не подключён',
            icon: Icons.pause_circle_outline,
          ),
          _StatusRow(
            title: 'Импорт конфигураций',
            value: 'Не реализован',
            icon: Icons.pending_outlined,
          ),
          _StatusRow(
            title: 'Локальное хранилище',
            value: 'Не реализовано',
            icon: Icons.pending_outlined,
          ),
          _StatusRow(
            title: 'Системная интеграция',
            value: 'Не реализована',
            icon: Icons.pending_outlined,
          ),
          Divider(),
          _SectionTitle('Конфиденциальность'),
          ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Не добавляйте секреты в отчёты и логи'),
            subtitle: Text(
              'Ссылки подписок, пароли, UUID и приватные ключи '
              'нельзя публиковать или помещать в репозиторий.',
            ),
            isThreeLine: true,
          ),
          ListTile(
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
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleMedium,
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
