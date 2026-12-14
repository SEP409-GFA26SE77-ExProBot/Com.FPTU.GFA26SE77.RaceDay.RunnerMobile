import 'package:flutter/material.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/runner_models.dart';
import '../screens/race_kit_screen.dart';
import 'runner_widgets.dart';

List<String> _textList(dynamic raw) {
  if (raw is Map) {
    for (final key in ['items', 'list', 'rules', 'guidelines', 'penalties']) {
      if (raw[key] is List) return _textList(raw[key]);
    }
  }
  if (raw is! List) return [];
  return raw
      .map((item) => item is String ? item : (item as Map?)?['text'])
      .whereType<String>()
      .where((text) => text.trim().isNotEmpty)
      .toList();
}

class EventRunnerInfo extends StatelessWidget {
  final RaceDetail race;
  const EventRunnerInfo({super.key, required this.race});

  @override
  Widget build(BuildContext context) {
    final rules = race.rules;
    final schedule = (rules['schedule'] as List? ?? []).whereType<Map>();
    final rows = schedule
        .map(
          (row) => (
            '${row['time'] ?? row['when'] ?? ''}'.trim(),
            '${row['activity'] ?? row['title'] ?? row['description'] ?? ''}'
                .trim(),
          ),
        )
        .where((row) => row.$1.isNotEmpty && row.$2.isNotEmpty)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if ([
          rules['kitPickup'],
          rules['cutOff'],
          rules['startTimeNote'],
        ].whereType<String>().any((value) => value.trim().isNotEmpty))
          RunnerPanel(
            title: 'Thông tin ngày đua',
            children: [
              infoLine('Giờ xuất phát', rules['startTimeNote'] as String?),
              infoLine('Nhận BIB / kit', rules['kitPickup'] as String?),
              infoLine('Cut-off', rules['cutOff'] as String?),
            ],
          ),
        if (rows.isNotEmpty)
          RunnerPanel(
            title: 'Lịch trình ngày đua',
            children: [
              for (final (time, activity) in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        time,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(activity),
                    ],
                  ),
                ),
            ],
          ),
        for (final (title, lines) in [
          (
            'Thể lệ & quy định',
            _textList(rules['items'] ?? rules['list'] ?? rules),
          ),
          ('Hướng dẫn VĐV', _textList(rules['guidelines'])),
          ('Hình phạt / DSQ', _textList(rules['penalties'])),
        ])
          if (lines.isNotEmpty)
            RunnerPanel(
              title: title,
              children: [
                for (final line in lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('• $line'),
                  ),
              ],
            ),
        if (race.prizes.isNotEmpty) EventPrizeBoard(race: race),
      ],
    );
  }
}

class EventPrizeBoard extends StatelessWidget {
  final RaceDetail race;
  const EventPrizeBoard({super.key, required this.race});

  @override
  Widget build(BuildContext context) => RunnerPanel(
    title: 'Giải thưởng',
    children: [
      for (final distance in race.distances)
        for (final gender in ['male', 'female'])
          if (race.prizes.any(
            (p) => p['distanceId'] == distance.id && p['gender'] == gender,
          ))
            _group(distance, gender),
    ],
  );

  Widget _group(RaceDistance distance, String gender) {
    final prizes =
        race.prizes
            .where(
              (p) => p['distanceId'] == distance.id && p['gender'] == gender,
            )
            .toList()
          ..sort((a, b) => (a['rank'] as num).compareTo(b['rank'] as num));
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${distance.name} · ${gender == 'male' ? 'Nam' : 'Nữ'}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          for (final prize in prizes)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.emoji_events_outlined),
              title: Text(prize['title'] as String? ?? 'Top ${prize['rank']}'),
              subtitle: Text(
                [
                  if ((prize['amount'] as num? ?? 0) > 0)
                    money(prize['amount'] as num),
                  if (prize['reward'] is String &&
                      (prize['reward'] as String).trim().isNotEmpty)
                    prize['reward'] as String,
                ].join(' + '),
              ),
            ),
        ],
      ),
    );
  }
}

class RaceKitLink extends StatelessWidget {
  final String eventId;
  final RunnerActivityApi api;
  const RaceKitLink({super.key, required this.eventId, required this.api});

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: () => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RaceKitScreen(eventId: eventId, api: api),
      ),
    ),
    icon: const Icon(Icons.checkroom_outlined),
    label: const Text('Xem mẫu áo, BIB và bảng size'),
  );
}
