import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../domain/runner_models.dart';
import '../../domain/runner_repository.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/runner_widgets.dart';
import 'registration_detail_screen.dart';

class RaceHistoryScreen extends StatelessWidget {
  final UserEntity user;
  final RunnerRepository repository;

  const RaceHistoryScreen({
    super.key,
    required this.user,
    required this.repository,
  });

  Future<List<Registration>> _loadHistory() async {
    final rows = (await repository.registrations())
        .where((registration) => registration.participatedInRace)
        .toList();
    return rows..sort((a, b) {
      final first = a.raceParticipationAt;
      final second = b.raceParticipationAt;
      if (first == null) return second == null ? a.id.compareTo(b.id) : 1;
      if (second == null) return -1;
      final byDate = second.compareTo(first);
      return byDate == 0 ? a.id.compareTo(b.id) : byDate;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(title: const Text('Lịch sử giải chạy')),
    body: ActivityResource<List<Registration>>(
      load: _loadHistory,
      builder: (rows, reload) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: reload,
              icon: const Icon(Icons.refresh),
              label: const Text('Cập nhật lịch sử'),
            ),
          ),
          if (rows.isEmpty)
            const RunnerNotice('Chưa có giải chạy nào ghi nhận bạn tham gia.'),
          for (final registration in rows)
            RunnerListCard(
              title: registration.eventName,
              icon: Icons.directions_run_rounded,
              subtitle: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (registration.distanceLabel.isNotEmpty)
                    Text(registration.distanceLabel),
                  if (registration.bib case final bib? when bib.isNotEmpty)
                    Text('BIB $bib'),
                  if (registration.raceParticipationAt case final date?)
                    Text(calendarDate(date.toLocal().toIso8601String())),
                  const SizedBox(height: 6),
                  StatusPill(
                    registration.displayStatus == 'confirmed'
                        ? 'Đã xuất phát'
                        : registration.statusLabel,
                  ),
                ],
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => RegistrationDetailScreen(
                    registrationId: registration.id,
                    user: user,
                    repository: repository,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
