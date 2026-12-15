import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';
import 'package:runner_mobile/features/runner/data/registration_groups_api.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/presentation/controllers/payment_controller.dart';
import 'package:runner_mobile/features/runner/presentation/screens/payment_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registration_detail_screen.dart';
import 'support/fake_runner_repository.dart';

const user = UserEntity(
  id: 'u1',
  username: 'runner',
  role: 'User',
  token: 'test',
);
http.Response response(Object? body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
RunnerActivityApi service(
  FutureOr<http.Response> Function(http.Request) handle,
) => RunnerActivityApi(
  token: user.token,
  client: ApiClient(client: MockClient((r) async => handle(r))),
);

class _GroupRepository extends FakeRunnerRepository {
  @override
  Future<List<RunnerPayment>> payments() async => hasPayment
      ? [
          RunnerPayment(
            id: 'p1',
            status: paymentStatus,
            currency: 'VND',
            amount: 1600000,
            createdAt: DateTime(2026),
            purpose: 'registration_group',
            referenceId: 'g1',
          ),
        ]
      : [];
}

FakeRunnerRepository cancelled({bool grouped = false}) =>
    (grouped ? _GroupRepository() : FakeRunnerRepository())
      ..status = 'cancelled'
      ..paymentStatus = 'paid'
      ..createdBody = {
        'eventCancelled': true,
        'eventCancellationReason': 'Mưa lớn, không bảo đảm an toàn.',
        if (grouped) 'groupId': 'g1',
      };

Map<String, dynamic> refund([String status = 'requested']) => {
  'id': 'refund-r1',
  'registrationId': 'r1',
  'paymentId': 'p1',
  'amount': 500000,
  'refundPercent': 100,
  'status': status,
};

Future<void> open(
  WidgetTester tester,
  FakeRunnerRepository repo,
  RunnerActivityApi api, {
  bool openPayment = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: RegistrationDetailScreen(
        registrationId: 'r1',
        user: user,
        repository: repo,
        activityApi: api,
        openPayment: openPayment,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, String label) async {
  final target = find
      .ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      )
      .first;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder input(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dotenv.loadFromString(envString: 'API_URL=https://api.test');
  });

  testWidgets(
    'cancelled ticket shows its own refund, not another group member sharing a payment',
    (tester) async {
      final repo = cancelled();
      repo.createdBody!['groupId'] = 'g1';
      final api = service((r) {
        expect(r.method, 'GET');
        expect(r.url.path, '/api/v1/finance/runner/refunds');
        expect(r.headers['authorization'], 'Bearer test');
        return response([
          {...refund(), 'registrationId': 'r2', 'amount': 1200000},
          refund(),
        ]);
      });
      await open(tester, repo, api, openPayment: true);
      expect(find.text('Giải đã bị BTC hủy'), findsOneWidget);
      expect(find.textContaining('Mưa lớn'), findsOneWidget);
      expect(find.text('Hoàn 100% tiền vé'), findsOneWidget);
      expect(find.textContaining('500.000'), findsOneWidget);
      expect(find.textContaining('1.200.000'), findsNothing);
      expect(find.text('Nhập tài khoản nhận hoàn'), findsOneWidget);
      expect(find.textContaining('đăng ký đang cần xử lý'), findsNothing);
      expect(find.byType(PaymentScreen), findsNothing);
      expect(repo.checkoutCalls, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'ordinary paid cancellation keeps reconciliation and does not fetch an event refund',
    (tester) async {
      final repo = cancelled()..createdBody = {'eventCancelled': false};
      await open(
        tester,
        repo,
        service((_) => throw StateError('Must not load refunds')),
      );
      expect(find.textContaining('đăng ký đang cần xử lý'), findsOneWidget);
      expect(find.text('Giải đã bị BTC hủy'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'failed refund lookup is retryable and is distinct from no refund',
    (tester) async {
      var fail = true;
      var calls = 0;
      await open(
        tester,
        cancelled(),
        service((r) {
          calls++;
          return fail
              ? response({'message': 'Không tải được hoàn tiền.'}, 500)
              : response([]);
        }),
      );
      expect(find.text('Giải đã bị BTC hủy'), findsOneWidget);
      expect(find.textContaining('Chưa có yêu cầu hoàn tiền'), findsNothing);
      expect(find.text('Thử lại'), findsOneWidget);
      fail = false;
      await tap(tester, 'Thử lại');
      expect(find.textContaining('Chưa có yêu cầu hoàn tiền'), findsOneWidget);
      expect(find.text('Nhập tài khoản nhận hoàn'), findsNothing);
      expect(calls, 2);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'pending refund can arrive later and refresh does not create another claim',
    (tester) async {
      var ready = false;
      await open(
        tester,
        cancelled(),
        service((r) {
          expect(r.method, 'GET');
          return response(ready ? [refund()] : []);
        }),
      );
      expect(find.textContaining('Chưa có yêu cầu hoàn tiền'), findsOneWidget);
      ready = true;
      await tap(tester, 'Cập nhật hoàn tiền');
      expect(find.text('Nhập tài khoản nhận hoàn'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'bank details are verified, saved to the existing refund, reloaded and editable',
    (tester) async {
      var row = refund();
      var writes = 0;
      final api = service((r) {
        if (r.url.path.endsWith('/refunds')) {
          expect(r.method, 'GET');
          return response([row]);
        }
        if (r.url.path.endsWith('/runner/banks')) {
          return response([
            {'bin': '970436', 'name': 'VCB'},
          ]);
        }
        if (r.url.path.endsWith('/bank-account/verify')) {
          final body = jsonDecode(r.body) as Map;
          return response({
            ...body,
            'bankName': 'VCB',
            'accountHolderName': 'NGUYEN VAN A',
            'verificationToken': 'proof',
          });
        }
        expect(r.method, 'PUT');
        expect(
          r.url.path,
          '/api/v1/finance/runner/refunds/refund-r1/bank-account',
        );
        final body = jsonDecode(r.body) as Map<String, dynamic>;
        expect(body['accountNumber'], '001234');
        expect(body['verificationToken'], 'proof');
        expect(body['accountHolderName'], 'NGUYEN VAN A');
        writes++;
        row = {...row, 'bankAccount': body};
        return response(row);
      });
      await open(tester, cancelled(), api);
      await tap(tester, 'Nhập tài khoản nhận hoàn');
      expect(find.text('Mô tả lỗi hệ thống'), findsNothing);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('VCB').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(input('Số tài khoản'));
      await tester.pumpAndSettle();
      await tester.enterText(input('Số tài khoản'), '001234');
      await tap(tester, 'Kiểm tra tài khoản');
      expect(
        find.text('Đã xác minh tài khoản nhận hoàn tiền.'),
        findsOneWidget,
      );
      await tap(tester, 'Lưu tài khoản nhận hoàn');
      expect(writes, 1);
      expect(find.textContaining('001234'), findsOneWidget);
      await tap(tester, 'Sửa tài khoản nhận hoàn');
      expect(
        tester.widget<TextField>(input('Số tài khoản')).controller!.text,
        '001234',
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final status in ['approved', 'processing', 'refunded', 'rejected']) {
    testWidgets(
      '$status refund has accurate status and bank editing is locked',
      (tester) async {
        await open(
          tester,
          cancelled(),
          service(
            (_) => response([
              {
                ...refund(status),
                'bankAccount': {
                  'bankName': 'VCB',
                  'accountNumber': '001234',
                  'accountHolderName': 'NGUYEN VAN A',
                },
                if (status == 'refunded') ...{
                  'transferredAt': '2026-12-15T03:00:00Z',
                  'receiptUrl': 'https://example.com/receipt.png',
                },
                if (status == 'rejected')
                  'rejectReason': 'Cần kiểm tra giao dịch gốc.',
              },
            ]),
          ),
        );
        expect(find.text('Nhập tài khoản nhận hoàn'), findsNothing);
        expect(find.text('Sửa tài khoản nhận hoàn'), findsNothing);
        expect(find.textContaining('001234'), findsOneWidget);
        expect(
          find.text('RaceDay đã chuyển khoản hoàn tiền cho vé này.'),
          status == 'refunded' ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Xem biên nhận hoàn tiền'),
          status == 'refunded' ? findsOneWidget : findsNothing,
        );
        if (status == 'rejected') {
          expect(
            find.textContaining('Cần kiểm tra giao dịch gốc.'),
            findsOneWidget,
          );
        }
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'a ticket already open switches to cancellation and refund after polling',
    (tester) async {
      final repo = FakeRunnerRepository()..status = 'confirmed';
      var refundReads = 0;
      await open(
        tester,
        repo,
        service((_) {
          refundReads++;
          return response([refund()]);
        }),
      );
      expect(refundReads, 0);
      repo.status = 'cancelled';
      repo.createdBody = cancelled().createdBody;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Giải đã bị BTC hủy'), findsOneWidget);
      expect(find.text('Nhập tài khoản nhận hoàn'), findsOneWidget);
      expect(find.text('QR toàn màn hình'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'payment screen directs a cancelled event to ticket refunds without a payment-error notice',
    (tester) async {
      final repo = cancelled();
      await tester.pumpWidget(
        MaterialApp(
          home: PaymentScreen(
            registrationId: 'r1',
            user: user,
            repository: repo,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('đăng ký đang cần xử lý'), findsNothing);
      expect(find.text('Xem hoàn tiền'), findsOneWidget);
      expect(repo.checkoutCalls, 0);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final grouped in [false, true]) {
    test(
      'cancelled ${grouped ? 'group' : 'individual'} payment cannot start checkout or become reconciliation',
      () async {
        final repo = cancelled(grouped: grouped)
          ..status = 'pending_payment'
          ..hasPayment = false;
        final groups = RegistrationGroupsApi(
          token: 'test',
          client: ApiClient(
            client: MockClient((r) async {
              expect(r.method, 'GET');
              return response({
                'id': 'g1',
                'eventId': 'e1',
                'status': repo.hasPayment ? 'paid' : 'pending_payment',
                'members': [repo.reg.data],
              });
            }),
          ),
        );
        final c = PaymentController(
          repository: repo,
          registrationId: 'r1',
          userId: 'u1',
          groupsApi: groups,
        );
        await c.refresh(prepareCheckout: true);
        expect(c.error, isNull);
        expect(repo.checkoutCalls, 0);
        expect(c.orderPending, isFalse);
        expect(c.canPay, isFalse);
        repo.hasPayment = true;
        repo.status = 'cancelled';
        await c.refresh();
        expect(c.payment!.status, 'paid');
        expect(c.needsReconciliation, isFalse);
        expect(c.settled, isFalse);
        c.dispose();
      },
    );
  }
}
