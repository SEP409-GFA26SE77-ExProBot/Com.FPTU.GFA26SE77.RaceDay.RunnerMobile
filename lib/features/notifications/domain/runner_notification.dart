class RunnerNotification {
  final Map<String, dynamic> data;
  RunnerNotification(this.data);
  String get id => data['id'] as String;
  String get title => data['title'] as String? ?? 'RaceDay';
  String get body => data['body'] as String? ?? '';
  String get category => data['category'] as String? ?? 'general';
  bool get isRead => data['isRead'] == true;
  DateTime? get createdAt =>
      DateTime.tryParse(data['createdAtUtc']?.toString() ?? '');
  Map<String, dynamic> get destination => {
    'type': category,
    'eventId': data['eventId'],
    'url': data['clickUrl'],
  };
}

class NotificationPage {
  final Map<String, dynamic> data;
  NotificationPage(this.data);
  int get unreadCount => data['unreadCount'] as int? ?? 0;
  int get totalCount => data['totalCount'] as int? ?? 0;
  int get page => data['page'] as int? ?? 1;
  int get pageSize => data['pageSize'] as int? ?? 20;
  bool get hasMore => page * pageSize < totalCount;
  List<RunnerNotification> get items => (data['items'] as List? ?? [])
      .map((row) => RunnerNotification(Map<String, dynamic>.from(row as Map)))
      .toList();
}

enum NotificationRoute { registrations, registration, event, results, inbox }

class NotificationTarget {
  final NotificationRoute route;
  final String? id;
  const NotificationTarget(this.route, [this.id]);

  factory NotificationTarget.fromData(Map<String, dynamic> data) {
    final uri = Uri.tryParse(data['url']?.toString() ?? '');
    if (uri == null || uri.hasScheme || uri.hasAuthority) {
      return const NotificationTarget(NotificationRoute.inbox);
    }
    final parts = uri.pathSegments;
    if (parts.isEmpty) return const NotificationTarget(NotificationRoute.inbox);
    if (parts.first == 'my-registrations') {
      final registration = data['registrationId']?.toString();
      if (parts.length == 2) {
        return NotificationTarget(NotificationRoute.registration, parts[1]);
      }
      return registration != null && registration.isNotEmpty
          ? NotificationTarget(NotificationRoute.registration, registration)
          : const NotificationTarget(NotificationRoute.registrations);
    }
    if (parts.length == 2 && parts.first == 'events') {
      return NotificationTarget(NotificationRoute.event, parts[1]);
    }
    if (uri.path == '/results') {
      return const NotificationTarget(NotificationRoute.results);
    }
    return const NotificationTarget(NotificationRoute.inbox);
  }
}
