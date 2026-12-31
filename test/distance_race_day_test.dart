import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';
import 'package:runner_mobile/features/runner/data/runner_mappers.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/presentation/screens/event_detail_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registered_events_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registration_detail_screen.dart';
import 'support/fake_runner_repository.dart';

const user = UserEntity(username: 'r', role: 'Runner', token: 't');

RaceDetail race({String? secondDay}) => raceDetailFromJson({
  'id': 'e1',
  'name': 'Giải hai ngày',
  'date': '2027-01-01',
  'endDate': '2027-01-02',
  'status': 'closed',
  'distances': [
    {
      'id': 'd1',
      'name': '5K',
      'distanceKm': 5,
      'basePrice': 100000,
      'startDate': '2027-01-01',
      'startAt': '22:00:00',
    },
    {
      'id': 'd2',
      'name': '10K',
      'distanceKm': 10,
      'basePrice': 200000,
      'startDate': secondDay,
      'startAt': '05:30:00',
    },
  ],
});

class _Events extends FakeRunnerRepository {
  _Events(this.detail);
  final RaceDetail detail;
  @override
  Future<RaceDetail> event(String id) async => detail;
}

Future<void> show(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pumpAndSettle();
}

Future<void> scrollTo(WidgetTester tester, String text) =>
    tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find.byType(Scrollable).first,
    );

void main() {
  testWidgets(
    'event detail lists a race day per distance only when they differ',
    (tester) async {
      await show(
        tester,
        EventDetailScreen(
          eventId: 'e1',
          user: user,
          repository: _Events(race(secondDay: '2027-01-02')),
        ),
      );
      await scrollTo(tester, 'Đường chạy và kết quả');
      expect(find.text('Ngày chạy'), findsNWidgets(2));
      expect(find.text('02/01/2027'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await show(
        tester,
        EventDetailScreen(
          eventId: 'e1',
          user: user,
          repository: _Events(race(secondDay: '2027-01-01')),
        ),
      );
      await scrollTo(tester, 'Đường chạy và kết quả');
      expect(find.text('Ngày chạy'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final (raceDate, shown) in [
    ('2027-01-02', '02/01/2027'),
    (null, '01/01/2027'),
  ]) {
    testWidgets('ticket shows $shown when raceDate is $raceDate', (
      tester,
    ) async {
      final repo = FakeRunnerRepository()
        ..status = 'confirmed'
        ..paymentStatus = 'paid'
        ..createdBody = {'raceDate': raceDate};
      await show(
        tester,
        RegistrationDetailScreen(
          registrationId: 'r1',
          user: user,
          repository: repo,
        ),
      );
      await scrollTo(tester, shown);
      expect(find.text(shown), findsOneWidget);
    });

    testWidgets('registered events show $shown when raceDate is $raceDate', (
      tester,
    ) async {
      final repo = FakeRunnerRepository()
        ..status = 'confirmed'
        ..createdBody = {'raceDate': raceDate};
      await show(
        tester,
        RegisteredEventsScreen(
          user: user,
          repository: repo,
          api: RunnerActivityApi(
            token: 'token',
            client: ApiClient(
              client: MockClient(
                (_) async => http.Response(
                  jsonEncode([
                    {
                      'id': 'e1',
                      'name': 'Giải hai ngày',
                      'date': '2027-01-01',
                      'location': 'Hà Nội',
                    },
                  ]),
                  200,
                  headers: {'content-type': 'application/json; charset=utf-8'},
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text(shown), findsOneWidget);
    });
  }
}
