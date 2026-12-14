import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../domain/leaderboard_page.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/runner_models.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/runner_widgets.dart';

Widget resultCard(Json row, {bool own = false}) => RunnerPanel(
  title: '${row['eventName']} · ${row['distanceName']}',
  children: [
    if (own) const StatusPill('BẠN'),
    Text(
      '${row['fullName']} · BIB ${row['bib'] ?? '—'}',
      style: const TextStyle(color: AppColors.textSecondary),
    ),
    if (row['startAtUtc'] is String)
      infoLine('Xuất phát', _raceTime(row['startAtUtc'] as String)),
    if (row['finishAtUtc'] is String)
      infoLine('Về đích', _raceTime(row['finishAtUtc'] as String)),
    const Divider(height: 20),
    Wrap(
      spacing: 16,
      runSpacing: 4,
      children: [
        if (row['rank'] case final rank?) infoLine('Xếp hạng', rank.toString()),
        if (row['totalTime'] case final String time)
          infoLine('Thời gian hoàn thành', time),
        if (row['pace'] case final String pace)
          infoLine('Pace (phút/km)', pace),
      ],
    ),
  ],
);

class MyResultsScreen extends StatelessWidget {
  final RunnerActivityApi api;
  const MyResultsScreen({super.key, required this.api});
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(title: const Text('Thành tích của tôi')),
    body: ActivityResource<List<Json>>(
      load: api.myResults,
      builder: (rows, reload) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextButton.icon(
            onPressed: reload,
            icon: const Icon(Icons.refresh),
            label: const Text('Cập nhật kết quả'),
          ),
          if (rows.isEmpty)
            const RunnerNotice('Chưa có thành tích hoàn thành.'),
          ...rows.map(resultCard),
        ],
      ),
    ),
  );
}

class LeaderboardScreen extends StatefulWidget {
  final RunnerActivityApi api;
  final String eventId, eventName;
  final String? initialDistance;
  const LeaderboardScreen({
    super.key,
    required this.api,
    required this.eventId,
    required this.eventName,
    this.initialDistance,
  });
  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

String _raceTime(String raw) {
  final time = DateTime.tryParse(raw);
  return time == null
      ? 'Chưa cập nhật'
      : DateFormat('HH:mm:ss · dd/MM/yyyy').format(time.toLocal());
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  String? distanceId;
  String gender = 'All';
  Future<List<Json>> distances() async {
    final rows = await widget.api.distances(widget.eventId);
    distanceId =
        rows.where((r) => r['id'] == distanceId).firstOrNull?['id']
            as String? ??
        rows.where((r) => r['id'] == widget.initialDistance).firstOrNull?['id']
            as String? ??
        rows.firstOrNull?['id'] as String?;
    return rows;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(title: const Text('Bảng xếp hạng')),
    body: ActivityResource<List<Json>>(
      load: distances,
      builder: (rows, reload) {
        if (rows.isEmpty) {
          return const Center(child: RunnerNotice('Giải chưa có cự ly.'));
        }
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: RunnerPanel(
                title: widget.eventName,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: distanceId,
                    isExpanded: true,
                    decoration: AppTheme.formField('Cự ly'),
                    items: rows
                        .map(
                          (r) => DropdownMenuItem(
                            value: r['id'] as String,
                            child: Text('${r['type']} · ${r['distanceKm']} km'),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(() => distanceId = value),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final entry in {
                        'All': 'Tất cả',
                        'Male': 'Nam',
                        'Female': 'Nữ',
                      }.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: gender == entry.key,
                          onSelected: (_) => setState(() => gender = entry.key),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: _LeaderboardCategory(
                key: ValueKey('$distanceId:$gender'),
                api: widget.api,
                eventId: widget.eventId,
                distanceId: distanceId!,
                gender: gender,
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _LeaderboardCategory extends StatefulWidget {
  final RunnerActivityApi api;
  final String eventId, distanceId, gender;
  const _LeaderboardCategory({
    super.key,
    required this.api,
    required this.eventId,
    required this.distanceId,
    required this.gender,
  });
  @override
  State<_LeaderboardCategory> createState() => _LeaderboardCategoryState();
}

class _LeaderboardCategoryState extends State<_LeaderboardCategory> {
  int page = 1;
  late Future<LeaderboardPage> results = load();
  late Future<Json?> mine = personal();
  Future<LeaderboardPage> load() => widget.api.leaderboard(
    widget.eventId,
    widget.distanceId,
    widget.gender,
    page: page,
  );
  Future<Json?> personal() => widget.api.myLeaderboard(
    widget.eventId,
    widget.distanceId,
    widget.gender,
  );
  void refresh() => setState(() {
    page = 1;
    results = load();
    mine = personal();
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<Json?>(
    future: mine,
    builder: (context, own) => Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              refresh();
              try {
                await results;
              } catch (_) {
                /* The results panel displays the error and retry action. */
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                TextButton.icon(
                  onPressed: refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Cập nhật kết quả'),
                ),
                FutureBuilder<LeaderboardPage>(
                  future: results,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return RunnerNotice(
                        snapshot.error.toString(),
                        onRetry: () => setState(() => results = load()),
                      );
                    }
                    final data = snapshot.data!;
                    if (!data.published) {
                      return const RunnerNotice(
                        'BTC chưa công bố kết quả cự ly này.',
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Cập nhật ${_raceTime(data.fetchedAt.toIso8601String())}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        if (data.items.isEmpty)
                          const RunnerNotice('Chưa có kết quả phù hợp.'),
                        for (final row in data.items)
                          resultCard(
                            row,
                            own:
                                own.connectionState == ConnectionState.done &&
                                !own.hasError &&
                                own.data?['bib'] != null &&
                                own.data?['bib'] != '' &&
                                own.data?['bib'] == row['bib'],
                          ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              tooltip: 'Trang trước',
                              onPressed: page > 1
                                  ? () => setState(() {
                                      page--;
                                      results = load();
                                    })
                                  : null,
                              icon: const Icon(Icons.chevron_left),
                            ),
                            Flexible(
                              child: Text(
                                'Trang $page${data.total == null ? '' : ' · ${data.total} VĐV'}',
                              ),
                            ),
                            IconButton(
                              tooltip: 'Trang sau',
                              onPressed: data.hasMore
                                  ? () => setState(() {
                                      page++;
                                      results = load();
                                    })
                                  : null,
                              icon: const Icon(Icons.chevron_right),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'THỨ HẠNG CỦA BẠN',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryDark,
                      ),
                    ),
                    if (own.connectionState != ConnectionState.done)
                      const LinearProgressIndicator()
                    else if (own.hasError)
                      RunnerNotice(
                        'Không tải được thứ hạng cá nhân.',
                        onRetry: () => setState(() => mine = personal()),
                      )
                    else if (own.data == null)
                      const Text('Bạn chưa có kết quả ở hạng mục này.')
                    else ...[
                      Text(
                        '${own.data!['fullName']} · BIB ${own.data!['bib'] ?? '—'}',
                      ),
                      Text(
                        'Hạng ${own.data!['rank'] ?? '—'} · ${own.data!['totalTime'] ?? '—'} · Pace ${own.data!['pace'] ?? '—'}/km',
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
