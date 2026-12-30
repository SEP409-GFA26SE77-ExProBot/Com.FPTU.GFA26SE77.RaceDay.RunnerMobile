import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/authentication/presentation/screens/login_screen.dart';
import 'package:runner_mobile/features/home/domain/usecases/get_events_usecase.dart';
import 'package:runner_mobile/features/home/presentation/controller/home_controller.dart';
import 'package:runner_mobile/features/home/presentation/screens/home_screen.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/presentation/screens/event_detail_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/photos_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/results_hub_screen.dart';
import 'home_discovery_test.dart' as discovery;
import 'support/fake_runner_repository.dart';

class GuestRepository extends FakeRunnerRepository {
  int privateCalls = 0;
  @override
  Future<List<Registration>> registrations() async {
    privateCalls++;
    throw StateError('Guest must not load registrations');
  }
}

http.Response response(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<void> tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(envString: 'API_URL=https://api.example.test');
  });

  for (final width in [320.0, 768.0]) {
    testWidgets('guest discovery and personal access gates fit $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = GuestRepository();
      final events = discovery.MockEventsRepository([
        discovery.createEvent(
          id: 'e1',
          name: 'Public race',
          date: '2027-01-01',
        ),
      ]);
      final controller = HomeController(
        getEventsUseCase: GetEventsUseCase(events),
        clock: () => DateTime(2026, 12, 30),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: HomeScreen(controller: controller, repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Public race'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Đăng nhập'), findsOneWidget);
      expect(find.byTooltip('Thông báo'), findsNothing);
      await tap(tester, 'Đăng ký của tôi');
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(repository.privateCalls, 0);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, 'Hoạt động');
      expect(find.text('Ảnh sự kiện'), findsOneWidget);
      expect(find.text('Kết quả giải chạy'), findsOneWidget);
      expect(find.text('Đăng nhập để xem hoạt động cá nhân'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'guest event details load without registration data and gate registration',
    (tester) async {
      final repository = GuestRepository();
      await tester.pumpWidget(
        MaterialApp(
          home: EventDetailScreen(
            eventId: 'e1',
            repository: repository,
            clock: () => DateTime(2026, 12, 30),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('RaceDay Test'), findsOneWidget);
      expect(repository.privateCalls, 0);
      await tap(tester, 'Đăng nhập để đăng ký');
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(repository.createCalls, 0);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(EventDetailScreen), findsOneWidget);
      expect(repository.privateCalls, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'guest photo search sends only public requests and hides private inbox',
    (tester) async {
      final requests = <http.Request>[];
      final repository = GuestRepository();
      final api = RunnerActivityApi(
        token: '',
        client: ApiClient(
          client: MockClient((r) async {
            requests.add(r);
            if (r.url.path.endsWith('/event')) {
              return response([
                {
                  'id': 'e1',
                  'name': 'Public race',
                  'status': 'completed',
                  'date': '2026-01-01',
                },
              ]);
            }
            if (r.url.path.endsWith('/event-ids')) return response(['e1']);
            return response({'items': [], 'total': 0});
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PhotosScreen(
            api: api,
            repository: repository,
            initialEventId: 'e1',
            initialBib: '1001',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(repository.privateCalls, 0);
      expect(requests.any((r) => r.url.path.endsWith('/photos')), isTrue);
      expect(
        requests.every((r) => !r.headers.containsKey('authorization')),
        isTrue,
      );
      expect(find.byTooltip('Khiếu nại ảnh của tôi'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('guest photo reporting requires login before submission', (
    tester,
  ) async {
    var posts = 0;
    final api = RunnerActivityApi(
      token: '',
      client: ApiClient(
        client: MockClient((r) async {
          if (r.method != 'GET') posts++;
          return response({'id': 'p1', 'url': '', 'tags': []});
        }),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoDetailScreen(api: api, photoId: 'p1'),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Báo sai');
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(posts, 0);
  });

  testWidgets(
    'guest results omit personal actions and authenticated leaderboard lookup',
    (tester) async {
      var mineCalls = 0;
      final api = RunnerActivityApi(
        token: '',
        client: ApiClient(
          client: MockClient((r) async {
            if (r.url.path.endsWith('/mine')) mineCalls++;
            return response([]);
          }),
        ),
      );
      expect(await api.myLeaderboard('e1', 'd1', 'All'), isNull);
      await tester.pumpWidget(MaterialApp(home: ResultsHubScreen(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('Thành tích của tôi'), findsNothing);
      expect(mineCalls, 0);
    },
  );
}
