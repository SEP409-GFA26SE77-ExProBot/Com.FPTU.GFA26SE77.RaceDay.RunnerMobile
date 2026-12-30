import 'package:flutter/material.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/runner_models.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/runner_widgets.dart';
import 'results_screen.dart';

class ResultsHubScreen extends StatelessWidget {
  final RunnerActivityApi api;
  const ResultsHubScreen({super.key, required this.api});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kết quả giải chạy')),
    body: Column(
      children: [
        if (api.token.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => MyResultsScreen(api: api)),
              ),
              icon: const Icon(Icons.person_outline),
              label: const Text('Thành tích của tôi'),
            ),
          ),
        Expanded(
          child: ActivityResource<List<Json>>(
            load: api.events,
            builder: (events, reload) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextButton.icon(
                  onPressed: reload,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Cập nhật danh sách giải'),
                ),
                if (events.isEmpty)
                  const RunnerNotice('Chưa có giải để xem kết quả.'),
                for (final event in events)
                  RunnerListCard(
                    title: event['name'] as String,
                    subtitle: Text(
                      '${event['location'] ?? ''} · ${calendarDate(event['date'] as String?)}',
                    ),
                    icon: Icons.emoji_events_outlined,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LeaderboardScreen(
                          api: api,
                          eventId: event['id'] as String,
                          eventName: event['name'] as String,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
