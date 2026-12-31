import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registration_detail_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registration_list_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/runner_profile_screen.dart';
import 'package:runner_mobile/features/runner/presentation/widgets/runner_widgets.dart';

import 'support/fake_runner_repository.dart';

const _user = UserEntity(username: 'runner', role: 'Runner', token: 'test');

class _Repository extends FakeRunnerRepository {
  _Repository() {
    status = 'confirmed';
  }
  bool offline = false;
  String? checkedAt;
  int requests = 0;

  @override
  Registration get reg =>
      Registration({...super.reg.data, 'checkedInAtUtc': checkedAt});

  @override
  Future<Registration> registration(String id) async {
    requests++;
    if (offline) throw Exception('Offline');
    return reg;
  }

  @override
  Future<List<Registration>> registrations() async {
    if (offline) throw Exception('Offline');
    return [reg];
  }
}

class _InactiveRepository extends _Repository {
  bool activated = false;

  @override
  Registration get reg => Registration({
    ...super.reg.data,
    if (!activated) 'qrPayload': null,
    'canActivateTicket': !activated,
  });
}

Future<void> _open(WidgetTester tester, _Repository repo) async {
  await tester.pumpWidget(
    MaterialApp(
      home: RegistrationDetailScreen(
        registrationId: 'r1',
        user: _user,
        repository: repo,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('Email and ordinary tickets read the same check-in timestamp', () {
    for (final emailTicket in [false, true]) {
      final registration = Registration({
        'id': 'r1',
        'status': 'confirmed',
        'requiresTicketClaim': emailTicket,
        'checkedInAtUtc': '2026-12-22T02:00:00Z',
      });
      expect(registration.checkedInAt, DateTime.utc(2026, 12, 22, 2));
    }
  });

  testWidgets(
    'confirmed ticket updates check-in and stops polling after success',
    (tester) async {
      final repo = _Repository();
      await _open(tester, repo);
      expect(find.text('Chưa check-in'), findsOneWidget);
      repo.checkedAt = '2026-10-22T08:00:00Z';
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.text('Đã check-in'), findsOneWidget);
      expect(
        find.text(localTime(DateTime.parse(repo.checkedAt!))),
        findsOneWidget,
      );
      final requests = repo.requests;
      await tester.pump(const Duration(seconds: 9));
      expect(repo.requests, requests);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'failed polling and manual refresh preserve ticket; recovery clears warning',
    (tester) async {
      final repo = _Repository();
      await _open(tester, repo);
      repo.offline = true;
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(
        find.textContaining('Chưa cập nhật được trạng thái'),
        findsOneWidget,
      );
      final refresh = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      await refresh.onRefresh();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byType(QrImageView),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('1001'), findsOneWidget);
      repo.offline = false;
      repo.checkedAt = '2026-10-22T08:00:00Z';
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.byType(CheckInStatus),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Đã check-in'), findsOneWidget);
      expect(
        find.textContaining('Chưa cập nhật được trạng thái'),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'pauses requests in background and refreshes immediately on resume',
    (tester) async {
      final repo = _Repository();
      await _open(tester, repo);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      final requests = repo.requests;
      repo.checkedAt = '2026-10-22T08:00:00Z';
      await tester.pump(const Duration(seconds: 6));
      expect(repo.requests, requests);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(find.text('Đã check-in'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('list retains checked-in ticket on refresh failure', (
    tester,
  ) async {
    final repo = _Repository()..checkedAt = '2026-10-22T08:00:00Z';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RegistrationListScreen(user: _user, repository: repo),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Đã check-in'), findsOneWidget);
    repo.offline = true;
    await tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Chưa cập nhật được danh sách vé'),
      findsOneWidget,
    );
    expect(find.text('Đã check-in'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('runner activates the ticket before a QR is shown', (
    tester,
  ) async {
    final repo = _InactiveRepository();
    final calls = <String>[];
    var fail = true;
    final api = RunnerActivityApi(
      token: 'test',
      client: ApiClient(
        client: MockClient((request) async {
          calls.add('${request.method} ${request.url.path}');
          if (fail) return http.Response('{"message":"Loi"}', 400);
          repo.activated = true;
          return http.Response.bytes(
            utf8.encode(jsonEncode(repo.reg.data)),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RegistrationDetailScreen(
          registrationId: 'r1',
          user: _user,
          repository: repo,
          activityApi: api,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);

    await tester.ensureVisible(find.text('Tôi muốn check-in'));
    await tester.tap(find.text('Tôi muốn check-in'));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Tôi muốn check-in'), findsOneWidget);

    fail = false;
    await tester.tap(find.text('Tôi muốn check-in'));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('Tôi muốn check-in'), findsNothing);
    expect(calls.last, endsWith('/event/registrations/r1/activate-ticket'));
    expect(calls.last, startsWith('POST'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an incomplete profile is explained where the QR would appear', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _InactiveRepository();
    const reason =
        'Hồ sơ của bạn còn thiếu: ảnh CCCD hoặc hộ chiếu. Hãy hoàn thiện hồ sơ trước khi lấy mã QR check-in.';
    var body = {'error': reason, 'code': 'PROFILE_INCOMPLETE'};
    final api = RunnerActivityApi(
      token: 'test',
      client: ApiClient(
        client: MockClient(
          (request) async => request.url.path.endsWith('/activate-ticket')
              ? http.Response.bytes(utf8.encode(jsonEncode(body)), 400)
              : http.Response('{}', 404),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: RegistrationDetailScreen(
          registrationId: 'r1',
          user: _user,
          repository: repo,
          activityApi: api,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final complete = find.widgetWithText(FilledButton, 'Hoàn thiện hồ sơ');
    expect(complete, findsNothing);

    await tester.tap(find.text('Tôi muốn check-in'));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text(reason), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(complete);
    await tester.pumpAndSettle();
    expect(find.byType(RunnerProfileScreen), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Lưu hồ sơ'));
    await tester.pumpAndSettle();
    expect(find.byType(RunnerProfileScreen), findsNothing);
    expect(find.text(reason), findsNothing);
    expect(find.text('Tôi muốn check-in'), findsOneWidget);

    // Lỗi khác vẫn báo như cũ, không mời hoàn thiện hồ sơ.
    body = {'error': 'Chưa đến giờ check-in.'};
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await tester.tap(find.text('Tôi muốn check-in'));
    await tester.pumpAndSettle();
    expect(find.text('Chưa đến giờ check-in.'), findsOneWidget);
    expect(complete, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
