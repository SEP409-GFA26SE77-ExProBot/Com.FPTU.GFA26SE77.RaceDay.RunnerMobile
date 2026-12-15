import 'runner_models.dart';

typedef RaceProgressStep = ({String label, bool done, String? at});

List<RaceProgressStep> raceProgress(Registration registration) {
  final data = registration.data;
  String? time(List<String> steps) =>
      (data['timeline'] as List? ?? [])
              .cast<Map>()
              .where((row) => steps.contains(row['step']))
              .firstOrNull?['occurredAtUtc']
          as String?;
  final race = registration.raceStatus ?? 'not_started';
  final finished =
      registration.status == 'finished' ||
      race == 'finished' ||
      data['finishedAtUtc'] != null;
  final running =
      finished ||
      ['running', 'dnf', 'dq'].contains(race) ||
      data['startedAtUtc'] != null;
  return [
    (label: 'Xác nhận', done: true, at: time(['Confirmed'])),
    (
      label: 'Check-in',
      done: running || data['checkedInAtUtc'] != null,
      at: data['checkedInAtUtc'] as String? ?? time(['CheckedIn']),
    ),
    (
      label: 'Đang chạy',
      done: running,
      at: data['startedAtUtc'] as String? ?? time(['Running', 'StartChip']),
    ),
    (
      label: 'Hoàn thành',
      done: finished,
      at: data['finishedAtUtc'] as String? ?? time(['Finished']),
    ),
    (
      label: 'Công bố',
      done: finished && data['resultsPublished'] == true,
      at: null,
    ),
  ];
}

bool canReportKitNotReceived(Registration registration) {
  final data = registration.data;
  if (data['canReportKitNotReceived'] is bool) {
    return data['canReportKitNotReceived'] as bool;
  }
  return registration.status == 'confirmed' &&
      data['kitCollectedAtUtc'] != null &&
      data['kitNotReceivedReportedAtUtc'] == null &&
      (registration.raceStatus ?? 'not_started') == 'not_started';
}
