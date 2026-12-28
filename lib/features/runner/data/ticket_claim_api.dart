import 'package:flutter/foundation.dart';
import '../../../core/constants/api_endpoints.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../core/network/api_client.dart';
import '../domain/runner_models.dart';

String? ticketClaimTokenFromLink(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !['http', 'https', 'raceday'].contains(uri.scheme) ||
      uri.host.isEmpty) {
    return null;
  }
  if (uri.path != '/claim-ticket' &&
      !(uri.scheme == 'raceday' && uri.host == 'claim-ticket')) {
    return null;
  }
  return RegExp(r'^[a-f0-9]{32}\.[a-f0-9]{64}$').hasMatch(uri.fragment)
      ? uri.fragment
      : null;
}

class TicketClaimLinks {
  static final pending = ValueNotifier<String?>(null);
}

class TicketClaimApi {
  final ApiClient client;
  TicketClaimApi({ApiClient? client}) : client = client ?? ApiClient();
  String get _base => '${ApiEndpoints.baseUrl}/api/v1/event/ticket-claims';
  Future<Json> context(String token) async => Json.from(
    await client.post('$_base/context', body: {'token': token}) as Map,
  );
  Future<void> register(
    String token,
    String username,
    String password, {
    String? fullName,
    String? phone,
  }) async {
    await client.post(
      '$_base/register',
      body: {
        'token': token,
        'username': username,
        'password': password,
        'fullName': ?fullName,
        'phone': ?phone,
      },
    );
  }

  Future<String> accept(String token, String accessToken) async {
    final result = await client.post(
      '$_base/accept',
      token: accessToken,
      body: {'token': token},
    );
    if (result is! Map || result['registrationId'] is! String) {
      throw AppException('Máy chủ chưa xác nhận nhận vé.');
    }
    return result['registrationId'] as String;
  }
}
