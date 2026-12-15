import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/core/theme/app_theme.dart';
import 'package:runner_mobile/features/notifications/data/notifications_api.dart';
import 'package:runner_mobile/features/notifications/domain/runner_notification.dart';
import 'package:runner_mobile/features/notifications/presentation/notifications_screen.dart';

http.Response response(Object value, [int status = 200]) => http.Response(
  jsonEncode(value),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test(
    'Token registration/removal and inbox use the UserWeb API contracts',
    () async {
      final calls = <http.Request>[];
      final api = NotificationsApi(
        token: 'runner-jwt',
        client: ApiClient(
          client: MockClient((request) async {
            calls.add(request);
            expect(request.headers['Authorization'], 'Bearer runner-jwt');
            return response({
              'items': [],
              'unreadCount': 2,
              'totalCount': 0,
              'page': 3,
              'pageSize': 20,
            });
          }),
        ),
      );
      final inbox = await api.list(page: 3, onlyUnread: true);
      expect(inbox.unreadCount, 2);
      expect(calls.last.url.path, '/api/v1/event/notifications/me');
      expect(calls.last.url.queryParameters, {
        'page': '3',
        'pageSize': '20',
        'onlyUnread': 'true',
      });
      await api.registerToken('fcm-token', 'Google Pixel 6');
      expect(calls.last.url.path, '/api/v1/iam/me/push-tokens');
      expect(jsonDecode(calls.last.body), {
        'token': 'fcm-token',
        'platform': 'android',
        'deviceLabel': 'Google Pixel 6',
      });
      await api.removeToken('fcm-token');
      expect(calls.last.url.path, '/api/v1/iam/me/push-tokens/remove');
      expect(jsonDecode(calls.last.body), {'token': 'fcm-token'});
      await api.markRead('notification-1');
      expect(
        calls.last.url.path,
        '/api/v1/event/notifications/notification-1/read',
      );
      await api.markAllRead();
      expect(calls.last.url.path, '/api/v1/event/notifications/read-all');
      expect(calls.skip(1).every((request) => request.method == 'POST'), true);
    },
  );

  test(
    'Notification targets open native runner destinations and reject external URLs',
    () {
      expect(
        NotificationTarget.fromData({'url': '/my-registrations'}).route,
        NotificationRoute.registrations,
      );
      final ticket = NotificationTarget.fromData({
        'url': '/my-registrations',
        'registrationId': 'ticket-1',
      });
      expect(ticket.route, NotificationRoute.registration);
      expect(ticket.id, 'ticket-1');
      expect(
        NotificationTarget.fromData({'url': '/my-registrations/ticket-2'}).id,
        'ticket-2',
      );
      expect(
        NotificationTarget.fromData({'url': '/events/event-1'}).id,
        'event-1',
      );
      expect(
        NotificationTarget.fromData({'url': '/results'}).route,
        NotificationRoute.results,
      );
      for (final url in [
        'https://outside.example/my-registrations',
        '//outside.example/results',
        'javascript:alert(1)',
        '/organizer/events/event-1',
      ]) {
        expect(
          NotificationTarget.fromData({'url': url}).route,
          NotificationRoute.inbox,
        );
      }
    },
  );

  testWidgets(
    'Inbox filters unread, marks all read and handles empty/error states',
    (tester) async {
      var marked = false, fail = false;
      final calls = <http.Request>[];
      final api = NotificationsApi(
        token: 'runner-jwt',
        client: ApiClient(
          client: MockClient((request) async {
            calls.add(request);
            if (request.method == 'POST') {
              marked = true;
              return response({'markedCount': 1});
            }
            if (fail) return response({'error': 'Lỗi tải thông báo'}, 500);
            return response({
              'unreadCount': marked ? 0 : 1,
              'totalCount': marked ? 0 : 1,
              'page': 1,
              'pageSize': 20,
              'items': marked
                  ? []
                  : [
                      {
                        'id': 'notice-1',
                        'title': 'Vé đã được duyệt',
                        'body': 'BIB 90002',
                        'category': 'ticket_confirmed',
                        'isRead': false,
                        'clickUrl': '/my-registrations',
                      },
                    ],
            });
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: NotificationsScreen(api: api, onOpen: (_) {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Vé đã được duyệt'), findsOneWidget);
      await tester.tap(find.text('Chưa đọc (1)'));
      await tester.pumpAndSettle();
      expect(calls.last.url.queryParameters['onlyUnread'], 'true');
      await tester.tap(find.text('Đánh dấu tất cả đã đọc'));
      await tester.pumpAndSettle();
      expect(marked, true);
      expect(find.text('Không có thông báo chưa đọc.'), findsOneWidget);
      fail = true;
      await tester.tap(find.text('Tất cả'));
      await tester.pumpAndSettle();
      expect(find.text('Lỗi tải thông báo'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Opening an unread notification marks it read before navigation',
    (tester) async {
      String? markedId;
      Map<String, dynamic>? opened;
      final api = NotificationsApi(
        token: 'runner-jwt',
        client: ApiClient(
          client: MockClient((request) async {
            if (request.method == 'POST') {
              markedId = 'notice-1';
              return response({'marked': true});
            }
            return response({
              'items': [
                {
                  'id': 'notice-1',
                  'title': 'Kết quả đã công bố',
                  'body': 'Xem thành tích',
                  'isRead': markedId != null,
                  'category': 'results_published',
                  'clickUrl': '/results',
                  'eventId': 'event-1',
                },
              ],
            });
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: NotificationsScreen(
            api: api,
            onOpen: (data) {
              expect(markedId, 'notice-1');
              opened = data;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kết quả đã công bố'));
      await tester.pumpAndSettle();
      expect(opened!['url'], '/results');
      expect(opened!['type'], 'results_published');
      await tester.pumpWidget(const SizedBox());
    },
  );
}
