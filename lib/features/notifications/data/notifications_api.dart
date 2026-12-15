import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../domain/runner_notification.dart';

class NotificationsApi {
  final String token;
  final ApiClient client;
  NotificationsApi({required this.token, ApiClient? client})
    : client = client ?? ApiClient();

  String _url(String path) => '${ApiEndpoints.baseUrl}/api/v1/$path';

  Future<NotificationPage> list({
    int page = 1,
    bool onlyUnread = false,
  }) async => NotificationPage(
    Map<String, dynamic>.from(
      await client.get(
        '${_url('event/notifications/me')}?page=$page&pageSize=20&onlyUnread=$onlyUnread',
        token: token,
      ),
    ),
  );

  Future<void> markRead(String id) async {
    await client.post(
      _url('event/notifications/${Uri.encodeComponent(id)}/read'),
      token: token,
      body: {},
    );
  }

  Future<void> markAllRead() async {
    await client.post(
      _url('event/notifications/read-all'),
      token: token,
      body: {},
    );
  }

  Future<void> registerToken(String value, String deviceLabel) async {
    await client.post(
      _url('iam/me/push-tokens'),
      token: token,
      body: {'token': value, 'platform': 'android', 'deviceLabel': deviceLabel},
    );
  }

  Future<void> removeToken(String value) async {
    await client.post(
      _url('iam/me/push-tokens/remove'),
      token: token,
      body: {'token': value},
    );
  }
}
