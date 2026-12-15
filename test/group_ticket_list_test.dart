import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/domain/ticket_entries.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registration_detail_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registration_list_screen.dart';
import 'package:runner_mobile/features/runner/presentation/widgets/group_ticket_card.dart';
import 'package:runner_mobile/features/runner/presentation/widgets/runner_widgets.dart';
import 'support/fake_runner_repository.dart';

const user = UserEntity(
  id: 'u1',
  username: 'runner',
  role: 'User',
  token: 'test',
);
Registration member(
  String id, {
  String? group = 'g1',
  String status = 'confirmed',
  bool proxy = true,
  Json extra = const {},
}) => Registration({
  'id': id,
  'eventId': 'e1',
  'distanceId': 'd1',
  'groupId': group,
  'eventName': 'Giải nhóm',
  'distanceLabel': '21 km',
  'fullName': 'Runner $id',
  'status': status,
  'isProxy': proxy,
  'price': 100,
  'currency': 'VND',
  ...extra,
});

class _Repository extends FakeRunnerRepository {
  List<Registration> rows = [
    member(
      'r2',
      status: 'rejected',
      extra: {
        'fullName': 'Nguyễn Đăng',
        'price': 200,
        'rejectionReason': 'Thiếu hồ sơ sức khỏe.',
      },
    ),
    member(
      'r1',
      proxy: false,
      extra: {'fullName': 'Chính Tôi', 'bibNumber': '0001'},
    ),
    member(
      'r3',
      extra: {
        'fullName': 'Đỗ Ánh',
        'price': 300,
        'bibNumber': '0003',
        'prize': {'status': 'notified', 'canSubmitBankAccount': true},
      },
    ),
  ];
  final opened = <String>[];
  @override
  Future<List<Registration>> registrations() async => rows;
  @override
  Future<Registration> registration(String id) async {
    opened.add(id);
    return rows.firstWhere((r) => r.id == id);
  }
}

Future<void> open(
  WidgetTester tester,
  FakeRunnerRepository repo, {
  double scale = 1,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: RegistrationListScreen(user: user, repository: repo),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => dotenv.loadFromString(envString: 'API_URL=https://api.test'));

  test(
    'grouping preserves order, separate groups and full membership under status filters',
    () {
      final rows = [
        member('r1'),
        member('single', group: null),
        member('r3', group: 'g2'),
        member('r2', status: 'rejected'),
        member('r4', group: 'g2'),
        member('only', group: 'g3'),
      ];
      final entries = buildTicketEntries(rows);
      expect(entries.map((e) => e.key), [
        'group:g1',
        'ticket:single',
        'group:g2',
        'ticket:only',
      ]);
      expect(entries.first.members.map((r) => r.id), ['r1', 'r2']);
      final filtered = buildTicketEntries(rows, status: 'rejected');
      expect(filtered.single.members, hasLength(2));
      expect(filtered.single.matches.single.id, 'r2');
      expect(groupTicketTotal(filtered.single.members), 200);
      expect(buildTicketEntries(rows, status: 'running'), isEmpty);
      expect(
        buildTicketEntries([
          member('r', extra: {'raceStatus': 'running'}),
        ], status: 'running'),
        hasLength(1),
      );
    },
  );

  test(
    'group total uses quoted prices and keeps unknown prices distinct from free tickets',
    () {
      expect(
        groupTicketTotal([
          member('a', extra: {'price': 0}),
          member('b', extra: {'price': 0}),
        ]),
        0,
      );
      expect(
        groupTicketTotal([
          member('a', extra: {'price': null, 'distancePrice': 250}),
          member('b'),
        ]),
        350,
      );
      expect(
        groupTicketTotal([
          member('a', extra: {'price': null}),
          member('b'),
        ]),
        isNull,
      );
      expect(
        groupTicketTotal([
          member('a'),
          member('b', extra: {'currency': 'USD'}),
        ]),
        isNull,
      );
    },
  );

  test(
    'member actions respect prize permissions and are suppressed for cancelled events',
    () {
      expect(
        ticketActionNeeded(member('r', status: 'rejected')),
        'Hồ sơ bị từ chối',
      );
      expect(
        ticketActionNeeded(
          member(
            'r',
            extra: {
              'prize': {'status': 'notified', 'canSubmitBankAccount': true},
            },
          ),
        ),
        'Cần nhập tài khoản nhận thưởng',
      );
      expect(
        ticketActionNeeded(
          member(
            'r',
            extra: {
              'prize': {
                'status': 'notified',
                'canSubmitBankAccount': true,
                'bankAccountNumber': '00123',
              },
            },
          ),
        ),
        isNull,
      );
      expect(
        ticketActionNeeded(
          member(
            'r',
            extra: {
              'prize': {'status': 'paid', 'canConfirmReceived': true},
            },
          ),
        ),
        'Cần xác nhận tiền thưởng',
      );
      expect(
        ticketActionNeeded(
          member(
            'r',
            extra: {
              'prize': {'status': 'paid', 'canConfirmReceived': false},
            },
          ),
        ),
        isNull,
      );
      expect(
        ticketActionNeeded(
          member('r', status: 'rejected', extra: {'eventCancelled': true}),
        ),
        isNull,
      );
    },
  );

  test(
    'member search supports Vietnamese names, combining accents and leading-zero BIBs',
    () {
      final rows = [
        member('a', extra: {'fullName': 'Nguyễn Đăng', 'bibNumber': '00012'}),
        member('b', extra: {'fullName': 'Đỗ Ánh'}),
        member('c', extra: {'fullName': 'Nguye\u0302\u0303n'}),
      ];
      expect(searchTicketMembers(rows, '  NGUYEN ').map((r) => r.id), [
        'a',
        'c',
      ]);
      expect(searchTicketMembers(rows, 'do anh').single.id, 'b');
      expect(searchTicketMembers(rows, '00012').single.id, 'a');
      expect(searchTicketMembers(rows, 'khongco'), isEmpty);
    },
  );

  testWidgets(
    'list shows one group card alongside single tickets, with owner and action badges',
    (tester) async {
      final repo = _Repository()
        ..rows.add(
          member('solo', group: null, extra: {'eventName': 'Giải cá nhân'}),
        );
      await open(tester, repo);
      expect(find.byType(GroupTicketCard), findsOneWidget);
      expect(find.text('Giải nhóm'), findsOneWidget);
      expect(find.text('Nhóm · 3 người'), findsOneWidget);
      expect(find.text('4 đăng ký · 1 nhóm'), findsOneWidget);
      expect(find.text(money(600)), findsOneWidget);
      expect(find.text('Vé của bạn'), findsOneWidget);
      expect(find.text('2 thành viên cần xử lý'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('group-member:r1'))).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('group-member:r2'))).dy,
        ),
      );
      await tester.scrollUntilVisible(
        find.text('Giải cá nhân'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Giải cá nhân'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'status filtering keeps the total and group size while showing only matching members',
    (tester) async {
      await open(tester, _Repository());
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hồ sơ bị từ chối').last);
      await tester.pumpAndSettle();
      expect(find.text('Nhóm · 3 người'), findsOneWidget);
      expect(find.text('1/3 người khớp trạng thái'), findsOneWidget);
      expect(find.text(money(600)), findsOneWidget);
      expect(find.byKey(const ValueKey('group-member:r2')), findsOneWidget);
      expect(find.byKey(const ValueKey('group-member:r1')), findsNothing);
      expect(find.byKey(const ValueKey('group-member:r3')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'search narrows members without changing total; opening a member uses its ID and refreshes on return',
    (tester) async {
      final repo = _Repository();
      await open(tester, repo);
      final search = find.byType(TextField);
      await tester.enterText(search, 'nguyen');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('group-member:r2')), findsOneWidget);
      expect(find.byKey(const ValueKey('group-member:r1')), findsNothing);
      expect(find.text(money(600)), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('group-member:r2')));
      expect(
        tester
            .widget<RegistrationDetailScreen>(
              find.byType(RegistrationDetailScreen),
            )
            .registrationId,
        'r2',
      );
      expect(repo.opened, ['r2']);
      repo.rows = repo.rows
          .map(
            (r) => r.id == 'r2'
                ? Registration({...r.data, 'status': 'confirmed'})
                : r,
          )
          .toList();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('1 thành viên cần xử lý'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '0003');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('group-member:r3')), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'khongco');
      await tester.pumpAndSettle();
      expect(find.text('Không có thành viên phù hợp.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'long groups collapse and cancelled groups keep access to individual refunds without payment CTA',
    (tester) async {
      final repo = _Repository()
        ..rows = List.generate(
          5,
          (i) => member(
            'r$i',
            status: 'pending_payment',
            extra: {'eventCancelled': true},
          ),
        );
      await open(tester, repo);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Thanh toán chung cả nhóm'), findsNothing);
      expect(find.textContaining('Giải đã bị BTC hủy'), findsOneWidget);
      await tap(tester, find.text('Xem thành viên (5)'));
      expect(find.text('Xem vé / Hoàn tiền'), findsNWidgets(5));
      await tap(tester, find.text('Ẩn thành viên'));
      expect(find.byType(TextField), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'group payment shortcut targets a pending member and calls the existing open flow',
    (tester) async {
      String? opened;
      final rows = [
        member('done'),
        member('pending', status: 'pending_payment'),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                GroupTicketCard(
                  entry: buildTicketEntries(rows).single,
                  filtered: false,
                  onOpen: (r) => opened = r.id,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('Thanh toán chung cả nhóm'));
      expect(opened, 'pending');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'group card fits a narrow phone with long names and larger text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repository()
        ..rows = [
          member(
            'r1',
            proxy: false,
            extra: {
              'fullName': 'Nguyễn Thị Minh Anh Tên Dài Để Kiểm Tra Hiển Thị',
            },
          ),
          member('r2', status: 'rejected'),
        ];
      await open(tester, repo, scale: 1.6);
      expect(tester.takeException(), isNull);
      expect(find.byType(GroupTicketCard), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
