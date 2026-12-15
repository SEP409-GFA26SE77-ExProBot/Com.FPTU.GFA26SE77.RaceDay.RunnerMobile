import 'runner_models.dart';

List<Registration> preferredEventRegistrations(
  List<Registration> registrations,
) {
  int priority(String status) => switch (status) {
    'confirmed' || 'finished' => 4,
    'pending_approval' => 3,
    'pending_payment' => 2,
    'rejected' => 1,
    _ => 0,
  };
  final chosen = <String, Registration>{};
  for (final registration in registrations) {
    final previous = chosen[registration.eventId];
    if (previous == null ||
        (previous.isProxy && !registration.isProxy) ||
        (previous.isProxy == registration.isProxy &&
            priority(registration.status) > priority(previous.status))) {
      chosen[registration.eventId] = registration;
    }
  }
  return chosen.values.toList();
}

bool matchesRegisteredEvent(Registration registration, String filter) =>
    filter == 'all' ||
    (filter == 'finished'
        ? registration.finished
        : registration.status == filter);
