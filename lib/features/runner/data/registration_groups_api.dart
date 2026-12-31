import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../domain/registration_group.dart';
import '../domain/runner_models.dart';
import 'payment_callbacks.dart';
import 'runner_mappers.dart';

class RegistrationGroupsApi {
  final String token;
  final ApiClient client;
  RegistrationGroupsApi({required this.token, ApiClient? client})
    : client = client ?? ApiClient();
  String get _base => '${ApiEndpoints.baseUrl}/api/v1';

  Future<String?> checkMember(String eventId, Json member) async {
    final result = await client.post(
      '$_base/event/${Uri.encodeComponent(eventId)}/registration-groups/check-member',
      token: token,
      body: {
        'idNumber': member['idNumber'],
        'isSelf': member['isSelf'] == true,
      },
    );
    return result['ok'] == true
        ? null
        : result['message'] as String? ?? 'CCCD đã được đăng ký trên giải.';
  }

  /// Email nhận vé của người được đăng ký hộ đã có tài khoản chưa, kèm hồ sơ đã che.
  Future<Json> lookupMember(String eventId, String email) async => Json.from(
    await client.post(
      '$_base/event/${Uri.encodeComponent(eventId)}/registration-groups/lookup-member',
      token: token,
      body: {'email': email},
    ),
  );

  Future<RegistrationGroup> create(String eventId, List<Json> members) async =>
      RegistrationGroup(
        Map<String, dynamic>.from(
          await client.post(
            '$_base/event/${Uri.encodeComponent(eventId)}/registration-groups',
            token: token,
            body: {'members': members, 'liabilityAccepted': true},
          ),
        ),
      );

  Future<List<RegistrationGroup>> managed() async {
    final rows =
        await client.get('$_base/event/registration-groups/mine', token: token)
            as List;
    return rows.map((row) => RegistrationGroup(Json.from(row as Map))).toList();
  }

  Future<void> resend(String groupId, String registrationId) async {
    await client.post(
      '$_base/event/registration-groups/${Uri.encodeComponent(groupId)}/members/${Uri.encodeComponent(registrationId)}/resend',
      token: token,
    );
  }

  Future<RegistrationGroup> get(String id) async => RegistrationGroup(
    Map<String, dynamic>.from(
      await client.get(
        '$_base/event/registration-groups/${Uri.encodeComponent(id)}',
        token: token,
      ),
    ),
  );

  Future<RegistrationGroup> cancel(String id) async => RegistrationGroup(
    Map<String, dynamic>.from(
      await client.post(
        '$_base/event/registration-groups/${Uri.encodeComponent(id)}/cancel',
        token: token,
      ),
    ),
  );

  Future<RunnerPayment> checkout(String groupId, String registrationId) async {
    final callbacks = PaymentCallbacks.forRegistration(
      ApiEndpoints.baseUrl,
      registrationId,
    );
    return paymentFromJson(
      Map<String, dynamic>.from(
        await client.post(
          '$_base/payment/checkout/group',
          token: token,
          body: {
            'groupId': groupId,
            'returnUrl': callbacks.returnUrl,
            'cancelUrl': callbacks.cancelUrl,
          },
        ),
      ),
    );
  }
}
