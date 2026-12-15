import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:runner_mobile/core/errors/app_exceptions.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/home/data/datasources/event_remote_data_source.dart';
import 'package:runner_mobile/features/home/data/repositories/event_repository_impl.dart';
import 'package:runner_mobile/features/home/domain/usecases/get_events_usecase.dart';
import 'package:runner_mobile/features/home/presentation/controller/home_controller.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';

Map<String, dynamic> race(String id) => {
  'id': id,
  'name': 'Giải $id',
  'date': '2027-01-01',
  'status': 'registration-open',
  'location': 'Hà Nội',
  'distanceKms': [10],
  'distanceTypes': ['10 km'],
  'registrationOpensAtUtc': null,
  'registrationClosesAtUtc': null,
  'packageExpiresAtUtc': null,
};
http.Response response(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  setUp(() => dotenv.loadFromString(envString: 'API_URL=https://api.test'));

  test(
    'discovery sends the current account token; guest and different accounts do not share a catalog',
    () async {
      final client = ApiClient(
        client: MockClient((r) async {
          expect(r.method, 'GET');
          expect(r.url.path, '/api/v1/event/discover');
          expect(r.url.queryParameters, isEmpty);
          return response(switch (r.headers['authorization']) {
            'Bearer organizer-A' => [race('B')],
            'Bearer runner-B' => [race('A')],
            null => [race('A'), race('B')],
            _ => throw StateError('Unexpected account'),
          });
        }),
      );
      final a = EventRemoteDataSourceImpl(client: client, token: 'organizer-A');
      final b = EventRemoteDataSourceImpl(client: client, token: 'runner-B');
      final guest = EventRemoteDataSourceImpl(client: client);
      expect((await a.getEvents()).map((e) => e.id), ['B']);
      expect((await b.getEvents()).map((e) => e.id), ['A']);
      expect((await guest.getEvents()).map((e) => e.id), ['A', 'B']);
      expect((await a.getEvents()).map((e) => e.id), ['B']);
    },
  );

  test(
    'home refresh and lifecycle requests use only the discovered events and preserve authentication',
    () async {
      var empty = false;
      final paths = <String>[];
      final source = EventRemoteDataSourceImpl(
        token: 'organizer-token',
        client: ApiClient(
          client: MockClient((r) async {
            paths.add(r.url.path);
            expect(r.headers['authorization'], 'Bearer organizer-token');
            if (r.url.path.endsWith('/discover')) {
              return response(empty ? [] : [race('other-race')]);
            }
            expect(r.url.path, '/api/v1/event/other-race');
            return response(race('other-race'));
          }),
        ),
      );
      final controller = HomeController(
        clock: () => DateTime.utc(2026, 12, 15),
        getEventsUseCase: GetEventsUseCase(EventRepositoryImpl(remote: source)),
      );
      addTearDown(controller.dispose);
      await controller.fetchEvents();
      await Future<void>.delayed(Duration.zero);
      expect(controller.allEvents.map((e) => e.id), ['other-race']);
      expect(controller.bannerEvents.map((e) => e.id), ['other-race']);
      expect(controller.pendingLifecycleCount, 0);
      expect(paths, ['/api/v1/event/discover', '/api/v1/event/other-race']);
      empty = true;
      await controller.fetchEvents();
      expect(controller.allEvents, isEmpty);
      expect(controller.bannerEvents, isEmpty);
      expect(controller.pagedEvents, isEmpty);
      expect(controller.error, isNull);
      expect(paths.last, '/api/v1/event/discover');
    },
  );

  test(
    'photo and result event catalogs remain public catalogs with the signed-in token',
    () async {
      final paths = <String>[];
      final client = ApiClient(
        client: MockClient((r) async {
          paths.add(r.url.path);
          expect(r.headers['authorization'], 'Bearer organizer-token');
          return response(
            r.url.path.endsWith('/discover')
                ? [race('other')]
                : [race('own'), race('other')],
          );
        }),
      );
      final discovery = EventRemoteDataSourceImpl(
        client: client,
        token: 'organizer-token',
      );
      final activity = RunnerActivityApi(
        client: client,
        token: 'organizer-token',
      );
      expect((await discovery.getEvents()).map((e) => e.id), ['other']);
      expect((await activity.events()).map((e) => e['id']), ['own', 'other']);
      expect(paths, ['/api/v1/event/discover', '/api/v1/event']);
    },
  );

  for (final status in [401, 500]) {
    test(
      'HTTP $status is surfaced without retrying discovery anonymously or using the public catalog',
      () async {
        var requests = 0, expired = 0;
        ApiClient.onSessionExpired = () => expired++;
        addTearDown(() => ApiClient.onSessionExpired = null);
        final source = EventRemoteDataSourceImpl(
          token: 'token',
          client: ApiClient(
            client: MockClient((r) async {
              requests++;
              expect(r.headers['authorization'], 'Bearer token');
              expect(r.url.path, '/api/v1/event/discover');
              return response({'message': 'Không tải được danh sách.'}, status);
            }),
          ),
        );
        await expectLater(source.getEvents(), throwsA(isA<AppException>()));
        expect(requests, 1);
        expect(expired, status == 401 ? 1 : 0);
      },
    );
  }
}
