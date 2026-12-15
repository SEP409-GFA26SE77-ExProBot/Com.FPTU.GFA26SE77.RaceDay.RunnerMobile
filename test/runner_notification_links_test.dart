import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:runner_mobile/core/domain/event_lifecycle.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';
import 'package:runner_mobile/features/home/domain/entities/event_entity.dart';
import 'package:runner_mobile/features/home/domain/repositories/event_repository.dart';
import 'package:runner_mobile/features/home/domain/usecases/get_events_usecase.dart';
import 'package:runner_mobile/features/home/presentation/controller/home_controller.dart';
import 'package:runner_mobile/features/home/presentation/screens/home_screen.dart';
import 'package:runner_mobile/features/notifications/data/push_notifications.dart';
import 'package:runner_mobile/features/notifications/domain/runner_notification.dart';
import 'package:runner_mobile/features/notifications/presentation/runner_notification_destination.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/presentation/screens/photos_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/payment_screen.dart';
import 'support/fake_runner_repository.dart';

const user = UserEntity(
  id: 'u1',
  username: 'runner',
  role: 'Runner',
  token: 'test',
);
http.Response response(Object? data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
RunnerActivityApi api(http.Response Function(http.Request) handler) =>
    RunnerActivityApi(
      token: 'test',
      client: ApiClient(client: MockClient((r) async => handler(r))),
    );
Future<void> open(
  WidgetTester tester,
  String url,
  FakeRunnerRepository repo,
  RunnerActivityApi service,
) async {
  final screen = runnerNotificationDestination(
    NotificationTarget.fromData({'url': url}),
    user: user,
    repository: repo,
    api: service,
  )!;
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pumpAndSettle();
}

class _GroupRepository extends FakeRunnerRepository {
  String? opened;
  @override
  Future<List<RunnerPayment>> payments() async => [
    RunnerPayment(
      id: 'p1',
      status: 'paid',
      amount: 10,
      currency: 'VND',
      createdAt: DateTime(2026),
      purpose: 'registration_group',
      referenceId: 'g1',
    ),
  ];
  @override
  Future<List<Registration>> registrations() async => [
    Registration({
      ...reg.data,
      'id': 'proxy',
      'groupId': 'g1',
      'isProxy': true,
    }),
    Registration({...reg.data, 'id': 'own', 'groupId': 'g1', 'isProxy': false}),
  ];
  @override
  Future<Registration> registration(String id) async {
    opened = id;
    return Registration({...reg.data, 'id': id});
  }
}

class _Events implements EventRepository {
  @override
  Future<List<EventEntity>> getEvents() async => [];
  @override
  Future<EventLifecycle> getLifecycle(String id) async =>
      throw StateError('No events');
}

void main() {
  setUp(() {
    dotenv.loadFromString(envString: 'API_URL=https://api.test');
    PushNotifications.instance.pendingOpen.value = null;
  });

  test('all supported runner paths retain their destination identifiers', () {
    for (final (url, route, id) in [
      ('/results', NotificationRoute.results, null),
      ('/results/e1?distanceId=d1', NotificationRoute.eventResults, 'e1'),
      ('/photos?photoId=p1', NotificationRoute.photo, 'p1'),
      ('/photos?eventId=e1&bib=0007', NotificationRoute.photos, null),
      ('/certificates', NotificationRoute.certificates, null),
      ('/certificates/r1', NotificationRoute.certificate, 'r1'),
      ('/payments', NotificationRoute.payments, null),
      ('/payments?paymentId=p1', NotificationRoute.payments, 'p1'),
      ('/payments/p1/continue', NotificationRoute.continuePayment, 'p1'),
      ('/disputes', NotificationRoute.complaints, null),
      ('/disputes/detail?complaintId=c1', NotificationRoute.complaint, 'c1'),
      ('/dispute/e1?distanceId=d1', NotificationRoute.createComplaint, 'e1'),
      ('/registered-events', NotificationRoute.registeredEvents, null),
      ('/events/e1/payment?regId=r1', NotificationRoute.registration, 'r1'),
    ]) {
      final target = NotificationTarget.fromData({'url': url});
      expect(target.route, route, reason: url);
      expect(target.id, id, reason: url);
    }
    final photos = NotificationTarget.fromData({
      'url': '/photos?eventId=e1&bib=A%2B001',
    });
    expect(photos.eventId, 'e1');
    expect(photos.bib, 'A+001');
    expect(
      NotificationTarget.fromData({
        'url': '/results/e1?distanceId=d1',
      }).distanceId,
      'd1',
    );
    expect(
      NotificationTarget.fromData({
        'url': '/events/e1/payment?regId=r1',
      }).openPayment,
      isTrue,
    );
  });

  test(
    'inbox and FCM metadata resolve generic links to specific resources',
    () {
      final notification = RunnerNotification({
        'id': 'notice-1',
        'category': 'results_published',
        'clickUrl': '/results',
        'eventId': 'e1',
        'distanceId': 'd1',
        'registrationId': 'r1',
      });
      final target = NotificationTarget.fromData(notification.destination);
      expect(target.route, NotificationRoute.eventResults);
      expect(target.id, 'e1');
      expect(target.distanceId, 'd1');
      expect(notification.destination['registrationId'], 'r1');
      expect(
        NotificationTarget.fromData({
          'clickUrl': '/certificates',
          'registrationId': 'r1',
        }).id,
        'r1',
      );
      expect(
        NotificationTarget.fromData({
          'url': '/disputes',
          'complaintId': 'c1',
        }).id,
        'c1',
      );
    },
  );

  test(
    'trusted HTTPS/custom scheme routes are allowed and other URLs are rejected',
    () {
      for (final url in [
        'https://raceday.site/photos?photoId=p1',
        'https://www.raceday.site/photos?photoId=p1',
        'raceday://runner/photos?photoId=p1',
      ]) {
        expect(
          NotificationTarget.fromData({'url': url}).route,
          NotificationRoute.photo,
        );
      }
      for (final url in [
        'https://raceday.site.evil.test/photos?photoId=p1',
        '//raceday.site/results',
        'https://user@raceday.site/results',
        'https://raceday.site:444/results',
        'http://raceday.site/results',
        'javascript:alert(1)',
        'raceday://other/results',
        '/organizer/events/e1',
        '/results/%2Fprivate',
        '/certificates/%00',
        '/results/e1/extra',
      ]) {
        expect(
          NotificationTarget.fromData({'url': url, 'eventId': 'e1'}).route,
          NotificationRoute.inbox,
          reason: url,
        );
      }
    },
  );

  testWidgets('linked results load the event and select the exact distance', (
    tester,
  ) async {
    final queries = <String?>[];
    final service = api((r) {
      if (r.url.path.endsWith('/distances')) {
        return response([
          {'id': 'd0', 'type': '5K', 'distanceKm': 5},
          {'id': 'd1', 'type': '21K', 'distanceKm': 21},
        ]);
      }
      if (r.url.path.endsWith('/mine')) return response([]);
      queries.add(r.url.path);
      return response({'items': [], 'totalCount': 0});
    });
    await open(
      tester,
      '/results/e1?distanceId=d1',
      FakeRunnerRepository(),
      service,
    );
    expect(find.text('RaceDay Test'), findsOneWidget);
    expect(queries.single, '/api/v1/event/e1/distances/d1/leaderboard');
  });

  testWidgets(
    'photo links search the specified event and BIB rather than another registration',
    (tester) async {
      Map<String, String>? query;
      await open(
        tester,
        '/photos?eventId=e2&bib=0007',
        FakeRunnerRepository()..status = 'confirmed',
        api((r) {
          if (r.url.path == '/api/v1/event') {
            return response([
              {'id': 'e2', 'name': 'Giải khác', 'date': '2020-01-01'},
            ]);
          }
          if (r.url.path.endsWith('/event-ids')) return response(['e2']);
          query = r.url.queryParameters;
          return response({'items': [], 'total': 0});
        }),
      );
      expect(query?['eventId'], 'e2');
      expect(query?['bib'], '0007');
      expect(find.text('0 ảnh · BIB 0007'), findsOneWidget);
    },
  );

  testWidgets(
    'photo, certificate and complaint detail links call the exact APIs',
    (tester) async {
      final paths = <String>[];
      final service = api((r) {
        paths.add(r.url.toString());
        if (r.url.path.endsWith('/certificate')) return response(false);
        if (r.url.path.endsWith('/detail')) {
          return response({'title': 'Khiếu nại đúng', 'status': 'open'});
        }
        return response({'url': '', 'tags': []});
      });
      await open(
        tester,
        '/photos?photoId=photo-7',
        FakeRunnerRepository(),
        service,
      );
      expect(paths.last, endsWith('/photo/photos/photo-7'));
      await open(
        tester,
        '/certificates/reg-7',
        FakeRunnerRepository(),
        service,
      );
      expect(paths.last, endsWith('/event/registrations/reg-7/certificate'));
      await open(
        tester,
        '/disputes/detail?complaintId=complaint-7',
        FakeRunnerRepository(),
        service,
      );
      expect(
        paths.last,
        endsWith('/event/complaints/detail?complaintId=complaint-7'),
      );
      expect(find.text('Khiếu nại đúng'), findsOneWidget);
    },
  );

  testWidgets(
    'payment links focus the requested payment in the owned history',
    (tester) async {
      await open(
        tester,
        '/payments?paymentId=selected',
        FakeRunnerRepository(),
        api(
          (r) => response(
            r.url.path.endsWith('/refunds')
                ? []
                : [
                    {
                      'id': 'other',
                      'status': 'paid',
                      'amount': 10,
                      'eventName': 'Giải khác',
                    },
                    {
                      'id': 'selected',
                      'status': 'paid',
                      'amount': 20,
                      'eventName': 'Giải đúng',
                    },
                  ],
          ),
        ),
      );
      expect(find.text('Giải đúng'), findsOneWidget);
      expect(find.text('Giải khác'), findsNothing);
    },
  );

  testWidgets(
    'paid continuation cannot start another checkout and unknown payments do not redirect',
    (tester) async {
      final repo = FakeRunnerRepository()..paymentStatus = 'paid';
      await open(
        tester,
        '/payments/p1/continue',
        repo,
        api((_) => response([])),
      );
      expect(repo.checkoutCalls, 0);
      expect(find.byType(PaymentScreen), findsNothing);
      expect(
        find.textContaining('Đã nhận thanh toán, đăng ký đang cần xử lý'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await open(
        tester,
        '/payments/not-owned/continue',
        repo,
        api((_) => response([])),
      );
      expect(
        find.textContaining(
          'Không tìm thấy giao dịch trong tài khoản của bạn.',
        ),
        findsOneWidget,
      );
      expect(repo.checkoutCalls, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'group payment continuation resolves the own member before proxy members',
    (tester) async {
      final repo = _GroupRepository()..status = 'confirmed';
      await open(
        tester,
        '/payments/p1/continue',
        repo,
        api((_) => response([])),
      );
      expect(repo.opened, 'own');
      expect(repo.checkoutCalls, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'pending links are consumed once Home is ready and warm taps open another native screen',
    (tester) async {
      final pending = PushNotifications.instance.pendingOpen;
      pending.value = {'url': 'raceday://runner/photos?photoId=photo-1'};
      final paths = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(
            user: user,
            controller: HomeController(
              getEventsUseCase: GetEventsUseCase(_Events()),
            ),
            repository: FakeRunnerRepository(),
            activityApi: api((r) {
              paths.add(r.url.path);
              return response({'url': '', 'tags': []});
            }),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(pending.value, isNull);
      expect(find.byType(PhotoDetailScreen), findsOneWidget);
      pending.value = {'url': 'https://raceday.site/photos?photoId=photo-2'};
      await tester.pumpAndSettle();
      expect(paths, contains('/api/v1/photo/photos/photo-2'));
      expect(pending.value, isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
