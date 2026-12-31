import 'dart:typed_data';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../../../core/errors/app_exceptions.dart';
import '../domain/leaderboard_page.dart';
import '../domain/photo_search.dart';
import '../domain/prize_evidence.dart';
import '../domain/runner_models.dart';

class ActivityPage {
  final List<Json> items;
  final int page, total;
  final bool hasMore, published;
  const ActivityPage(
    this.items,
    this.page,
    this.total,
    this.hasMore, {
    this.published = true,
  });
  factory ActivityPage.fromJson(Json data, int page, int size) {
    final total = (data['totalCount'] ?? data['total'] ?? 0) as int;
    return ActivityPage(
      jsonRows(data['items']),
      page,
      total,
      page * size < total,
      published: data['resultsPublished'] != false,
    );
  }
}

List<Json> jsonRows(dynamic raw) =>
    (raw as List).map((e) => Json.from(e as Map)).toList();

String mediaUrl(String? raw) {
  if (raw == null || raw.trim().isEmpty) return '';
  final uri = Uri.tryParse(raw.trim());
  if (uri == null) return '';
  final base = Uri.parse('${ApiEndpoints.baseUrl}/');
  if (uri.hasScheme) {
    if (!['http', 'https'].contains(uri.scheme)) return '';
    if (['localhost', '127.0.0.1', '10.0.2.2'].contains(uri.host) &&
        uri.host != base.host) {
      return uri
          .replace(scheme: base.scheme, host: base.host, port: base.port)
          .toString();
    }
    return uri.toString();
  }
  return base.resolveUri(uri).toString();
}

class RunnerActivityApi {
  final String token;
  final ApiClient client;
  RunnerActivityApi({required this.token, ApiClient? client})
    : client = client ?? ApiClient();
  String url(String path, [Map<String, String>? query]) => Uri.parse(
    '${ApiEndpoints.baseUrl}/api/v1/$path',
  ).replace(queryParameters: query).toString();
  Future<dynamic> get(String path, [Map<String, String>? query]) =>
      client.get(url(path, query), token: token);
  Future<dynamic> post(String path, Json body) =>
      client.post(url(path), token: token, body: body);

  Future<Uint8List> kitPhoto(
    String registrationId, {
    bool resolution = false,
  }) => client.imageBytes(
    url(
      'event/registrations/${Uri.encodeComponent(registrationId)}/${resolution ? 'kit-support' : 'kit'}/photo',
    ),
    token: token,
  );

  Future<RunnerProfile> uploadAvatar(String name, Uint8List bytes) async =>
      RunnerProfile(
        Json.from(
          await client.upload(
            url('iam/me/avatar'),
            token: token,
            filename: name,
            bytes: bytes,
          ),
        ),
      );

  /// Ảnh được lưu ngay. `fields` trong kết quả là thông tin đọc được từ mã QR trên CCCD.
  Future<Json> uploadIdentityPhoto(
    Uint8List bytes, {
    required String documentType,
    required bool isGuardianDocument,
  }) async => Json.from(
    await client.upload(
      url('iam/me/identity-photo'),
      token: token,
      filename: 'identity-photo.jpg',
      bytes: bytes,
      fields: {
        'documentType': documentType,
        'isGuardianDocument': '$isGuardianDocument',
        'consent': 'true',
      },
    ),
  );

  Future<Uint8List> identityPhoto() =>
      client.imageBytes(url('iam/me/identity-photo'), token: token);

  Future<ActivityPage> photos(
    String eventId,
    String bib, {
    int page = 1,
  }) async {
    final bibs = photoSearchBibs(bib);
    if (bibs.isEmpty || bibs.length > 25) {
      throw ArgumentError('Nhập từ 1 đến 25 số BIB.');
    }
    return ActivityPage.fromJson(
      Json.from(
        await get('photo/photos', {
          'eventId': eventId,
          if (bibs.length > 1) 'bibs': bibs.join(',') else 'bib': bibs.single,
          'page': '$page',
          'pageSize': '20',
        }),
      ),
      page,
      20,
    );
  }

  Future<Json> photo(String id) async =>
      Json.from(await get('photo/photos/${Uri.encodeComponent(id)}'));
  Future<Uint8List> downloadPhoto(String id) => client.imageBytes(
    url('photo/photos/${Uri.encodeComponent(id)}/download'),
    token: token,
  );
  Future<void> reportPhoto(
    String id,
    String reason, {
    String kind = 'wrong-tag',
  }) async {
    await post('photo/photos/${Uri.encodeComponent(id)}/disputes', {
      'reason': reason.trim(),
      'kind': kind,
    });
  }

  Future<List<Json>> photoDisputes() async =>
      jsonRows(await get('photo/me/disputes'));
  Future<List<Json>> myResults() async =>
      jsonRows(await get('event/leaderboards/mine'));
  Future<List<Json>> events() async => jsonRows(await get('event'));
  Future<Set<String>> photoEventIds() async =>
      (await get('photo/public/event-ids') as List).cast<String>().toSet();
  Future<Json?> myLeaderboard(
    String eventId,
    String distanceId,
    String gender,
  ) async {
    if (token.isEmpty) return null;
    try {
      return personalLeaderboard(
        await get('event/leaderboards/mine', {
          'eventId': eventId,
          'distanceId': distanceId,
          'gender': gender,
        }),
      );
    } on AppException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<List<Json>> distances(String eventId) async =>
      jsonRows(await get('event/distances', {'eventId': eventId}));
  Future<LeaderboardPage> leaderboard(
    String eventId,
    String distanceId,
    String gender, {
    int page = 1,
  }) async => LeaderboardPage.fromResponse(
    await get(
      'event/${Uri.encodeComponent(eventId)}/distances/${Uri.encodeComponent(distanceId)}/leaderboard',
      {'gender': gender, 'page': '$page', 'pageSize': '50'},
    ),
    page,
    50,
  );
  Future<Json?> certificate(String registrationId) async {
    final data = await get(
      'event/registrations/${Uri.encodeComponent(registrationId)}/certificate',
    );
    return data == false || data == null ? null : Json.from(data);
  }

  Future<Json> course(String eventId, String distanceId) async => Json.from(
    await get(
      'map/events/${Uri.encodeComponent(eventId)}/distances/${Uri.encodeComponent(distanceId)}/course',
    ),
  );
  Future<ActivityPage> complaints({int page = 1}) async =>
      ActivityPage.fromJson(
        Json.from(
          await get('event/complaints/mine', {
            'page': '$page',
            'pageSize': '10',
          }),
        ),
        page,
        10,
      );
  Future<Json> complaint(String id) async =>
      Json.from(await get('event/complaints/detail', {'complaintId': id}));
  Future<void> createComplaint(
    Registration r,
    String title,
    String content,
    List<String> evidence, {
    required String category,
  }) async {
    await post('event/complaints', {
      'eventId': r.eventId,
      'distanceId': r.distanceId,
      'category': category,
      'title': title.trim(),
      'content': content.trim(),
      'evidenceLinks': evidence,
    });
  }

  Future<List<Json>> payments() async => jsonRows(await get('payment/mine'));
  Future<List<Json>> refunds() async =>
      jsonRows(await get('finance/runner/refunds'));
  Future<Json> refundQuote(String paymentId) async => Json.from(
    await get('finance/runner/refunds/quote', {
      'paymentId': paymentId,
      'systemErrorClaim': 'true',
    }),
  );
  Future<List<Json>> refundBanks() async =>
      jsonRows(await get('finance/runner/banks'));

  Future<Json> verifyRefundBank(String bin, String accountNumber) async =>
      Json.from(
        await post('finance/runner/bank-account/verify', {
          'bin': bin,
          'accountNumber': accountNumber.trim(),
        }),
      );

  Future<void> requestRefund(
    String paymentId,
    String reason, {
    required String bankName,
    required String accountNumber,
    required String accountHolderName,
    required String bin,
    required String verificationToken,
  }) async {
    await post('finance/runner/refunds', {
      'paymentId': paymentId,
      'reason': reason.trim(),
      'systemErrorClaim': true,
      'bankAccount': {
        'bin': bin,
        'verificationToken': verificationToken,
        'bankName': bankName.trim(),
        'accountNumber': accountNumber.trim(),
        'accountHolderName': accountHolderName.trim(),
      },
    });
  }

  Future<void> saveRefundBankAccount(
    String refundId, {
    required String bankName,
    required String accountNumber,
    required String accountHolderName,
    required String bin,
    required String verificationToken,
  }) async {
    await client.put(
      url('finance/runner/refunds/$refundId/bank-account'),
      token: token,
      body: {
        'bin': bin,
        'verificationToken': verificationToken,
        'bankName': bankName.trim(),
        'accountNumber': accountNumber.trim(),
        'accountHolderName': accountHolderName.trim(),
      },
    );
  }

  Future<Json> apparel(String eventId) async =>
      Json.from(await get('event/${Uri.encodeComponent(eventId)}/apparel'));

  Future<Json> eventReports(String eventId) async => Json.from(
    await get('event/${Uri.encodeComponent(eventId)}/reports/mine'),
  );

  Future<void> createEventReport(String eventId, Json body) async {
    await post('event/${Uri.encodeComponent(eventId)}/reports', body);
  }

  /// VĐV bấm «Tôi muốn check-in»: máy chủ sinh QR check-in và trả lại vé kèm qrPayload.
  Future<Json> activateTicket(String registrationId) async => Json.from(
    await post(
      'event/registrations/${Uri.encodeComponent(registrationId)}/activate-ticket',
      const {},
    ),
  );

  Future<Json> reportKitNotReceived(
    String registrationId,
    String note,
  ) async => Json.from(
    await post(
      'event/registrations/${Uri.encodeComponent(registrationId)}/kit-not-received',
      {'note': note.trim().isEmpty ? null : note.trim()},
    ),
  );

  Future<List<Json>> prizeBanks() async =>
      jsonRows(await get('finance/organizer/banks'));

  Future<Json> verifyPrizeBank(String bin, String accountNumber) async =>
      Json.from(
        await post('finance/organizer/bank-account/verify', {
          'bin': bin,
          'accountNumber': accountNumber.trim(),
        }),
      );

  Future<Json> submitPrizeBank(
    String registrationId,
    Json body,
  ) async => Json.from(
    await client.put(
      url(
        'event/registrations/${Uri.encodeComponent(registrationId)}/prize/bank-account',
      ),
      token: token,
      body: body,
    ),
  );

  Future<String> uploadPrizeEvidence(
    String registrationId,
    String purpose,
    String name,
    Uint8List bytes,
  ) async {
    if (!['prize-receipt', 'prize-dispute'].contains(purpose)) {
      throw ArgumentError('Loại minh chứng không hợp lệ.');
    }
    final error = prizeEvidenceFileError(name, bytes.length);
    if (error != null) throw ArgumentError(error);
    final result = await client.upload(
      url('event/uploads', {'purpose': purpose}),
      token: token,
      filename: name,
      bytes: bytes,
      fields: {'registrationId': registrationId},
    );
    final path = result['fileUrl'] as String? ?? '';
    if (!isPrizeUploadPath(path)) {
      throw AppException('Máy chủ chưa xác nhận ảnh minh chứng hợp lệ.');
    }
    return path;
  }

  Future<Json> confirmPrizeReceived(
    String registrationId,
    List<String> evidenceLinks,
  ) async {
    validatePrizeEvidence(evidenceLinks);
    return Json.from(
      await post(
        'event/registrations/${Uri.encodeComponent(registrationId)}/prize/received',
        {'evidenceLinks': evidenceLinks},
      ),
    );
  }

  Future<Json> reportPrizeNotReceived(
    String registrationId,
    String note,
    List<String> evidenceLinks,
  ) async {
    validatePrizeEvidence(evidenceLinks, dispute: true);
    if (note.trim().length > 500) {
      throw ArgumentError('Ghi chú tối đa 500 ký tự.');
    }
    return Json.from(
      await post(
        'event/registrations/${Uri.encodeComponent(registrationId)}/prize/not-received',
        {
          'note': note.trim().isEmpty ? null : note.trim(),
          'evidenceLinks': evidenceLinks,
        },
      ),
    );
  }
}
