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
    ...data,
    'type': category,
    'url': data['clickUrl'] ?? data['url'],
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

enum NotificationRoute {
  registrations,
  registration,
  event,
  results,
  eventResults,
  photos,
  photo,
  certificates,
  certificate,
  payments,
  continuePayment,
  complaints,
  complaint,
  createComplaint,
  registeredEvents,
  inbox,
}

class NotificationTarget {
  final NotificationRoute route;
  final String? id, eventId, distanceId, bib;
  final bool openPayment;
  const NotificationTarget(
    this.route, {
    this.id,
    this.eventId,
    this.distanceId,
    this.bib,
    this.openPayment = false,
  });

  factory NotificationTarget.fromData(Map<String, dynamic> data) {
    try {
      return _parse(data);
    } on FormatException {
      return const NotificationTarget(NotificationRoute.inbox);
    }
  }

  static String? _id(dynamic raw) {
    final value = raw is String ? raw.trim() : '';
    return RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(value) ? value : null;
  }

  static NotificationTarget _parse(Map<String, dynamic> data) {
    const inbox = NotificationTarget(NotificationRoute.inbox);
    final raw = (data['url'] ?? data['clickUrl'])?.toString().trim() ?? '';
    final uri = Uri.tryParse(raw);
    if (raw.isEmpty || uri == null) return inbox;
    if (uri.hasScheme || uri.hasAuthority) {
      final web =
          uri.scheme == 'https' &&
          ['raceday.site', 'www.raceday.site'].contains(uri.host) &&
          (!uri.hasPort || uri.port == 443);
      final app =
          uri.scheme == 'raceday' && uri.host == 'runner' && !uri.hasPort;
      if ((!web && !app) || uri.userInfo.isNotEmpty) return inbox;
    } else if (!raw.startsWith('/')) {
      return inbox;
    }
    final parts = uri.pathSegments.toList();
    if (parts.isNotEmpty && parts.last.isEmpty) parts.removeLast();
    if (parts.isEmpty || parts.any((part) => part.isEmpty)) return inbox;
    final query = uri.queryParameters;
    final eventId = _id(query['eventId'] ?? data['eventId']);
    final distanceId = _id(query['distanceId'] ?? data['distanceId']);
    final registrationId = _id(
      query['regId'] ?? query['registrationId'] ?? data['registrationId'],
    );
    switch (parts.first) {
      case 'my-registrations':
        if (parts.length == 2) {
          final id = _id(parts[1]);
          return id == null
              ? inbox
              : NotificationTarget(NotificationRoute.registration, id: id);
        }
        if (parts.length == 1) {
          return registrationId == null
              ? const NotificationTarget(NotificationRoute.registrations)
              : NotificationTarget(
                  NotificationRoute.registration,
                  id: registrationId,
                );
        }
      case 'events':
        final id = parts.length >= 2 ? _id(parts[1]) : null;
        if (id != null && parts.length == 2) {
          return NotificationTarget(NotificationRoute.event, id: id);
        }
        if (id != null &&
            parts.length == 3 &&
            parts[2] == 'payment' &&
            registrationId != null) {
          return NotificationTarget(
            NotificationRoute.registration,
            id: registrationId,
            openPayment: true,
          );
        }
      case 'results':
        if (parts.length > 2) return inbox;
        final id = parts.length == 2 ? _id(parts[1]) : eventId;
        if (parts.length == 2 && id == null) return inbox;
        return id == null
            ? const NotificationTarget(NotificationRoute.results)
            : NotificationTarget(
                NotificationRoute.eventResults,
                id: id,
                distanceId: distanceId,
              );
      case 'photos':
        if (parts.length != 1) return inbox;
        final photoId = _id(query['photoId'] ?? data['photoId']);
        if (photoId != null) {
          return NotificationTarget(NotificationRoute.photo, id: photoId);
        }
        final rawBib = (query['bib'] ?? data['bib'])?.toString().trim();
        final bib =
            rawBib != null &&
                rawBib.length <= 100 &&
                !RegExp(r'[\x00-\x1f\x7f]').hasMatch(rawBib)
            ? rawBib
            : null;
        return NotificationTarget(
          NotificationRoute.photos,
          eventId: eventId,
          bib: bib,
        );
      case 'certificates':
        if (parts.length > 2) return inbox;
        final id = parts.length == 2 ? _id(parts[1]) : registrationId;
        if (parts.length == 2 && id == null) return inbox;
        return id == null
            ? const NotificationTarget(NotificationRoute.certificates)
            : NotificationTarget(NotificationRoute.certificate, id: id);
      case 'payments':
        if (parts.length == 1) {
          return NotificationTarget(
            NotificationRoute.payments,
            id: _id(query['paymentId'] ?? data['paymentId']),
          );
        }
        if (parts.length == 3 &&
            parts[2] == 'continue' &&
            _id(parts[1]) != null) {
          return NotificationTarget(
            NotificationRoute.continuePayment,
            id: _id(parts[1]),
          );
        }
      case 'disputes':
        if (parts.length > 2 || (parts.length == 2 && parts[1] != 'detail')) {
          return inbox;
        }
        final id = _id(query['complaintId'] ?? data['complaintId']);
        return id == null
            ? const NotificationTarget(NotificationRoute.complaints)
            : NotificationTarget(NotificationRoute.complaint, id: id);
      case 'dispute':
        if (parts.length == 2 && _id(parts[1]) != null) {
          return NotificationTarget(
            NotificationRoute.createComplaint,
            id: _id(parts[1]),
            distanceId: distanceId,
          );
        }
      case 'registered-events':
        if (parts.length == 1) {
          return const NotificationTarget(NotificationRoute.registeredEvents);
        }
    }
    return inbox;
  }
}
