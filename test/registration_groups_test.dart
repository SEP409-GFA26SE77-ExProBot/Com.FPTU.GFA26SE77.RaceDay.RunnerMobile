import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';
import 'package:runner_mobile/features/runner/data/registration_groups_api.dart';
import 'package:runner_mobile/features/runner/domain/registration_group.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/presentation/controllers/payment_controller.dart';
import 'package:runner_mobile/features/runner/presentation/screens/group_registration_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/payment_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/event_detail_screen.dart';
import 'support/fake_runner_repository.dart';

const runner = UserEntity(
  id: 'u1',
  username: 'runner',
  role: 'Runner',
  token: 'test',
);

class GroupRepository extends FakeRunnerRepository {
  bool grouped = true;
  @override
  Registration get reg => Registration({
    ...super.reg.data,
    if (grouped) 'groupId': 'g1',
    'isProxy': true,
  });
  RunnerPayment get parent => RunnerPayment(
    id: 'parent',
    purpose: 'registration_group',
    referenceId: 'g1',
    status: paymentStatus,
    amount: 1600000,
    currency: 'VND',
    createdAt: DateTime(2026),
    qrCode: 'GROUP QR',
  );
  @override
  Future<List<RunnerPayment>> payments() async =>
      hasPayment ? [pay, parent] : [];
  @override
  Future<RunnerPayment> sync(String paymentId) async => parent;
}

class GroupsFake extends RegistrationGroupsApi {
  final GroupRepository repository;
  int checkoutCalls = 0, cancelCalls = 0;
  GroupsFake(this.repository) : super(token: 'test');
  RegistrationGroup get value => RegistrationGroup({
    'id': 'g1',
    'eventId': 'e1',
    'eventName': 'RaceDay Test',
    'status': repository.status == 'cancelled'
        ? 'cancelled'
        : repository.paymentStatus == 'paid'
        ? 'paid'
        : 'pending_payment',
    'totalAmount': 1600000,
    'currency': 'VND',
    'members': [
      repository.reg.data,
      {...repository.reg.data, 'id': 'r2', 'fullName': 'Người thứ hai'},
    ],
  });
  @override
  Future<RegistrationGroup> get(String id) async => value;
  @override
  Future<RunnerPayment> checkout(String groupId, String registrationId) async {
    checkoutCalls++;
    repository.hasPayment = true;
    return repository.parent;
  }

  @override
  Future<RegistrationGroup> cancel(String id) async {
    cancelCalls++;
    repository.status = 'cancelled';
    return value;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'Group API sends members and creates one parent checkout with Bearer auth',
    () async {
      final requests = <http.Request>[];
      final api = RegistrationGroupsApi(
        token: 'runner-token',
        client: ApiClient(
          client: MockClient((r) async {
            requests.add(r);
            final body = r.url.path.endsWith('/check-member')
                ? {'ok': true}
                : r.url.path.endsWith('/checkout/group')
                ? {
                    'id': 'p1',
                    'status': 'pending',
                    'amount': 1600000,
                    'createdAtUtc': '2026-12-13T00:00:00Z',
                  }
                : {
                    'id': 'g1',
                    'eventId': 'e1',
                    'status': 'pending_payment',
                    'totalAmount': 1600000,
                    'members': [],
                  };
            return http.Response(jsonEncode(body), 200);
          }),
        ),
      );
      final members = [
        {'liabilityAccepted': true, 'idNumber': '012345678901', 'isSelf': true},
        {
          'liabilityAccepted': true,
          'idNumber': '012345678902',
          'isSelf': false,
        },
      ];
      expect(await api.checkMember('e1', members.first), isNull);
      await api.create('e1', members);
      expect(jsonDecode(requests.last.body), {
        'members': members,
        'liabilityAccepted': true,
      });
      await api.checkout('g1', 'r1');
      expect(requests.last.url.path, '/api/v1/payment/checkout/group');
      expect(jsonDecode(requests.last.body)['groupId'], 'g1');
      expect(
        Uri.parse(
          jsonDecode(requests.last.body)['returnUrl'] as String,
        ).queryParameters['registrationId'],
        'r1',
      );
      expect(
        jsonDecode(requests.last.body).containsKey('registrationId'),
        isFalse,
      );
      expect(
        requests.every(
          (r) => r.headers['Authorization'] == 'Bearer runner-token',
        ),
        isTrue,
      );
      await api.cancel('g1');
      expect(
        requests.last.url.path,
        '/api/v1/event/registration-groups/g1/cancel',
      );
    },
  );

  test('Group limits and normalized duplicate CCCD are rejected', () {
    expect(
      validateGroupMembers([
        {'liabilityAccepted': true, 'idNumber': '123'},
      ]),
      isNotNull,
    );
    expect(
      validateGroupMembers(
        List.generate(11, (i) => {'liabilityAccepted': true, 'idNumber': '$i'}),
      ),
      isNotNull,
    );
    expect(
      validateGroupMembers([
        {
          'liabilityAccepted': true,
          'idNumber': '012.345-678901',
          'email': 'a@example.com',
        },
        {
          'liabilityAccepted': true,
          'idNumber': '012345678901',
          'email': 'b@example.com',
        },
      ]),
      contains('trùng'),
    );
    expect(
      validateGroupMembers([
        {
          'liabilityAccepted': true,
          'idNumber': '1',
          'email': 'a@example.com',
          'medicalCodes': ['none'],
        },
        {
          'liabilityAccepted': true,
          'idNumber': '2',
          'email': 'b@example.com',
          'medicalCodes': ['injury'],
        },
      ]),
      startsWith('Người 2: Không đủ điều kiện'),
    );
    expect(
      validateGroupMembers([
        {'liabilityAccepted': true, 'idNumber': '1', 'isSelf': true},
        {'liabilityAccepted': true, 'idNumber': '2', 'isSelf': true},
      ]),
      isNotNull,
    );
  });

  test(
    'Opening a group member checks out the parent and never checks out one ticket',
    () async {
      final repo = GroupRepository()..hasPayment = false;
      final api = GroupsFake(repo);
      final controller = PaymentController(
        repository: repo,
        registrationId: 'r1',
        userId: 'u1',
        groupsApi: api,
      );
      await controller.refresh(prepareCheckout: true);
      expect(api.checkoutCalls, 1);
      expect(repo.checkoutCalls, 0);
      expect(controller.payment!.amount, 1600000);
      expect(controller.canPay, isTrue);
      repo.paymentStatus = 'paid';
      repo.status = 'pending_approval';
      await controller.poll();
      expect(controller.settled, isTrue);
      expect(controller.group!.members, hasLength(2));
      expect(controller.canPay, isFalse);
      controller.dispose();
    },
  );

  test(
    'Cancelling a group cancels all members and refuses an already-paid parent',
    () async {
      final repo = GroupRepository();
      final api = GroupsFake(repo);
      final controller = PaymentController(
        repository: repo,
        registrationId: 'r1',
        userId: 'u1',
        groupsApi: api,
      );
      await controller.refresh();
      expect(await controller.cancel(), isTrue);
      expect(api.cancelCalls, 1);
      expect(repo.cancelCalls, 0);
      expect(
        controller.group!.members.every((m) => m.status == 'cancelled'),
        isTrue,
      );
      repo.status = 'confirmed';
      repo.paymentStatus = 'paid';
      await controller.refresh();
      expect(await controller.cancel(), isFalse);
      expect(api.cancelCalls, 1);
      controller.dispose();
    },
  );

  testWidgets(
    'Group selector requires at least two people and keeps the existing cards',
    (tester) async {
      final repo = GroupRepository()..hasRegistration = false;
      await tester.pumpWidget(
        MaterialApp(
          home: GroupRegistrationScreen(
            race: await repo.event('e1'),
            user: runner,
            repository: repo,
            api: GroupsFake(repo),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('group-next')));
      await tester.pumpAndSettle();
      expect(find.text('Nhóm cần từ 2 đến 10 người.'), findsOneWidget);
      await tester.tap(find.byTooltip('Thêm Half Marathon'));
      await tester.pump();
      await tester.tap(find.byTooltip('Thêm Half Marathon'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('group-next')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('group-member-0')), findsOneWidget);
      expect(find.byKey(const Key('group-member-1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('group-next')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Vui lòng hoàn tất'), findsOneWidget);
    },
  );

  testWidgets(
    'Group payment displays both members and total instead of the first ticket price',
    (tester) async {
      final repo = GroupRepository();
      await tester.pumpWidget(
        MaterialApp(
          home: PaymentScreen(
            repository: repo,
            registrationId: 'r1',
            user: runner,
            groupsApi: GroupsFake(repo),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 người · Một giao dịch cho cả nhóm'), findsOneWidget);
      expect(find.text('Người thứ hai'), findsOneWidget);
      expect(find.text('Vé của từng thành viên'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Proxy ticket does not block self-registration on the event page',
    (tester) async {
      final repo = GroupRepository()..status = 'confirmed';
      await tester.pumpWidget(
        MaterialApp(
          home: EventDetailScreen(
            eventId: 'e1',
            user: runner,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Đăng ký cự ly đã chọn'), findsOneWidget);
      expect(find.byKey(const Key('register-group')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
