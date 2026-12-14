import 'package:flutter/material.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/race_progress.dart';
import '../../domain/runner_models.dart';
import 'activity_widgets.dart';
import 'runner_widgets.dart';

class RegistrationProgressPanel extends StatelessWidget {
  final Registration registration;
  final RunnerActivityApi api;
  final ValueChanged<Json> onChanged;
  const RegistrationProgressPanel({
    super.key,
    required this.registration,
    required this.api,
    required this.onChanged,
  });

  Future<void> report(BuildContext context) async {
    final sent = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ActivityReasonDialog(
        title: 'Báo chưa nhận kit — chỉ gửi một lần, trước khi xuất phát',
        minLength: 0,
        maxLength: 500,
        submit: (note) async {
          final result = await api.reportKitNotReceived(registration.id, note);
          if (context.mounted) {
            onChanged({
              'kitNotReceivedReportedAtUtc': result['reportedAtUtc'],
              'canReportKitNotReceived': false,
            });
          }
        },
      ),
    );
    if (sent == true && context.mounted) {
      activityMessage(
        context,
        'Đã báo BTC. Nhân sự sẽ kiểm tra và liên hệ bạn.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = registration.data;
    final stopped = ['dns', 'dnf', 'dq'].contains(registration.raceStatus);
    final steps = raceProgress(registration);
    final current = steps.indexWhere((step) => !step.done);
    return RunnerPanel(
      title: 'Tiến trình ngày đua',
      children: [
        if (stopped) StatusPill(registration.statusLabel),
        if (registration.raceStatus != 'dns')
          for (final (index, step) in steps.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                step.done ? Icons.check_circle : Icons.radio_button_unchecked,
                color: step.done ? Colors.green.shade700 : null,
              ),
              title: Text(
                step.label,
                style: TextStyle(
                  fontWeight: index == current && !stopped
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
              subtitle: step.at == null
                  ? null
                  : Text(localTime(DateTime.tryParse(step.at!))),
            ),
        if (!stopped && registration.status == 'confirmed') ...[
          if (data['kitCollectedAtUtc'] != null)
            infoLine(
              'Đã nhận kit',
              localTime(DateTime.tryParse('${data['kitCollectedAtUtc']}')),
            )
          else if (registration.checkedInAt != null)
            const Text('Đã check-in · chờ nhận kit'),
          if (data['kitNotReceivedReportedAtUtc'] != null &&
              (registration.raceStatus ?? 'not_started') == 'not_started')
            const Text('Đã báo chưa nhận kit · BTC đang xử lý'),
          if (canReportKitNotReceived(registration))
            OutlinedButton.icon(
              onPressed: () => report(context),
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Chưa nhận kit'),
            ),
        ],
      ],
    );
  }
}
