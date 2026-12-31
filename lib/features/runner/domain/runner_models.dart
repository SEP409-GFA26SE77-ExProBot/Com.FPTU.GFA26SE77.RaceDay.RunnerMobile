import 'dart:convert';
import '../../../core/domain/event_lifecycle.dart';

typedef Json = Map<String, dynamic>;

class RaceDistance {
  final String id, name, currency, startLocation, finishLocation;
  final double km, price, estimatedPrice, elevation;
  final int capacity, registered;
  final String? startDate, startAt, endAt, phaseName;
  const RaceDistance({
    required this.id,
    required this.name,
    required this.km,
    required this.price,
    required this.estimatedPrice,
    required this.currency,
    required this.capacity,
    required this.registered,
    required this.startLocation,
    required this.finishLocation,
    required this.elevation,
    this.startDate,
    this.startAt,
    this.endAt,
    this.phaseName,
  });
  bool get hasSlot => capacity <= 0 || registered < capacity;
}

class RaceDetail {
  final String id,
      name,
      location,
      date,
      status,
      organizerName,
      organizerEmail,
      organizerPhone;
  final String? banner, description, endDate, startTime;
  final DateTime? opensAt, closesAt, packageExpiresAt;
  final List<RaceDistance> distances;
  final Json rules;
  final List<Json> prizes;
  const RaceDetail({
    required this.id,
    required this.name,
    required this.location,
    required this.date,
    required this.status,
    required this.organizerName,
    required this.organizerEmail,
    required this.organizerPhone,
    required this.distances,
    this.rules = const {},
    this.prizes = const [],
    this.banner,
    this.description,
    this.endDate,
    this.startTime,
    this.opensAt,
    this.closesAt,
    this.packageExpiresAt,
  });
  bool get acceptsNow => acceptsAt(DateTime.now().toUtc());

  EventLifecycle get lifecycle => EventLifecycle(
    status: status,
    date: date,
    endDate: endDate,
    opensAt: opensAt,
    closesAt: closesAt,
    packageExpiresAt: packageExpiresAt,
  );

  /// Giải nhiều ngày: có cự ly không chạy đúng ngày đầu của giải.
  bool get hasDistanceDates =>
      distances.any((d) => d.startDate != null && d.startDate != date);

  bool acceptsAt(DateTime now) =>
      lifecycle.stateAt(now) == EventRegistrationState.open;

  String get registrationMessage => lifecycle.stateAt(DateTime.now()).label;
}

class Registration {
  final Json data;
  Registration(Json data) : data = Map.unmodifiable(data);
  String get id => data['id'] as String;
  String get eventId => data['eventId'] as String;
  String get distanceId => data['distanceId'] as String;
  String get status => data['status'] as String;
  bool get eventCancelled => data['eventCancelled'] == true;
  String? get eventCancellationReason =>
      data['eventCancellationReason'] as String?;
  String get eventName => data['eventName'] as String? ?? 'Giải chạy';
  String get distanceLabel {
    final label = data['distanceLabel'] as String?;
    if (label != null && label.trim().isNotEmpty) return label;
    final name = data['distanceName'] as String? ?? '';
    final km = data['distanceKm'] as num?;
    return [
      if (name.trim().isNotEmpty) name,
      if (km != null) '${km == km.roundToDouble() ? km.toInt() : km} km',
    ].join(' · ');
  }

  String? get raceDate => data['raceDate'] as String?;
  String get fullName => data['fullName'] as String? ?? '';
  bool get isProxy => data['isProxy'] == true;
  bool get requiresTicketClaim => data['requiresTicketClaim'] == true;
  bool get ticketSuspended => data['ticketSuspended'] == true;
  DateTime? get claimedAt =>
      DateTime.tryParse(data['claimedAtUtc']?.toString() ?? '');
  DateTime? get kitCollectedAt =>
      DateTime.tryParse(data['kitCollectedAtUtc']?.toString() ?? '');
  String get email => data['email'] as String? ?? '';
  String? get groupId => data['groupId'] as String?;
  String? get bib => data['bibNumber'] as String?;
  String? get ticketCode => data['ticketCode'] as String?;
  String? get rejectionReason => data['rejectionReason'] as String?;
  double? get price =>
      ((data['price'] ?? data['distancePrice']) as num?)?.toDouble();
  String get currency => data['currency'] as String? ?? 'VND';
  DateTime? get checkedInAt =>
      DateTime.tryParse(data['checkedInAtUtc']?.toString() ?? '');
  String? get qrJson {
    final payload = data['qrPayload'];
    if (payload is Map) return jsonEncode(payload);
    if (payload is String && payload.trim().isNotEmpty) return payload;
    return null;
  }

  String? get raceStatus => data['raceStatus'] as String?;
  String get displayStatus =>
      ['confirmed', 'finished'].contains(status) &&
          raceStatus != null &&
          raceStatus != 'not_started'
      ? raceStatus!
      : status;
  bool get finished =>
      status == 'finished' && (raceStatus == null || raceStatus == 'finished');
  DateTime? get _chipStartAt =>
      DateTime.tryParse(data['startChipAtUtc']?.toString() ?? '');
  DateTime? get _startAt =>
      DateTime.tryParse(data['startedAtUtc']?.toString() ?? '');
  DateTime? get _finishAt =>
      DateTime.tryParse(data['finishedAtUtc']?.toString() ?? '');
  DateTime? get raceParticipationAt => _chipStartAt ?? _finishAt ?? _startAt;

  bool get participatedInRace {
    if (!['confirmed', 'finished'].contains(status) || raceStatus == 'dns') {
      return false;
    }
    // Older responses used startedAtUtc for the start read. Current responses
    // may set it at gun time, even when a runner never crossed the start mat.
    final recordedStart =
        _chipStartAt != null ||
        (!data.containsKey('startChipAtUtc') && _startAt != null);
    return displayStatus == 'finished' ||
        displayStatus == 'dnf' ||
        recordedStart ||
        _finishAt != null;
  }

  /// Vé đã duyệt nhưng chưa có QR: VĐV phải bấm «Tôi muốn check-in».
  bool get canActivateTicket =>
      data['canActivateTicket'] == true && !eventCancelled && !ticketSuspended;

  bool get hasTicket =>
      ['confirmed', 'finished'].contains(status) &&
      !eventCancelled &&
      !ticketSuspended &&
      (!requiresTicketClaim || claimedAt != null) &&
      (bib?.isNotEmpty ?? false) &&
      qrJson != null;
  String get statusLabel => registrationStatusLabel(displayStatus);
}

String registrationStatusLabel(String status) => switch (status) {
  'pending_payment' => 'Chờ thanh toán',
  'pending_approval' => 'Chờ BTC duyệt',
  'confirmed' => 'Đã xác nhận',
  'rejected' => 'Hồ sơ bị từ chối',
  'cancelled' => 'Đã hủy',
  'finished' => 'Đã hoàn thành',
  'running' => 'Đang thi đấu',
  'dnf' => 'Không hoàn thành (DNF)',
  'dns' => 'Không xuất phát (DNS)',
  'dq' => 'Bị loại (DQ)',
  _ => 'Đang cập nhật',
};

class RunnerPayment {
  final String id, status, currency;
  final String? registrationId, checkoutUrl;
  final String? referenceId, purpose;
  final String? qrCode, accountNumber, accountName, bin, transferDescription;
  final double amount;
  final DateTime createdAt;
  const RunnerPayment({
    required this.id,
    required this.status,
    required this.currency,
    required this.amount,
    required this.createdAt,
    this.registrationId,
    this.referenceId,
    this.purpose,
    this.checkoutUrl,
    this.qrCode,
    this.accountNumber,
    this.accountName,
    this.bin,
    this.transferDescription,
  });
  bool get paid => status == 'paid' || status == 'refunded';

  RunnerPayment withCheckoutData(RunnerPayment? previous) {
    if (previous == null || previous.id != id) return this;
    return RunnerPayment(
      id: id,
      status: status,
      currency: currency,
      amount: amount,
      createdAt: createdAt,
      registrationId: registrationId,
      referenceId: referenceId,
      purpose: purpose,
      checkoutUrl: checkoutUrl ?? previous.checkoutUrl,
      qrCode: qrCode ?? previous.qrCode,
      accountNumber: accountNumber ?? previous.accountNumber,
      accountName: accountName ?? previous.accountName,
      bin: bin ?? previous.bin,
      transferDescription: transferDescription ?? previous.transferDescription,
    );
  }
}

class RunnerProfile {
  final Json fields;
  const RunnerProfile(this.fields);
}
