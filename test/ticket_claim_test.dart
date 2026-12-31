import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';
import 'package:runner_mobile/features/authentication/domain/repositories/auth_repository.dart';
import 'package:runner_mobile/features/authentication/presentation/widgets/otp_code_input.dart';
import 'package:runner_mobile/features/authentication/presentation/screens/account_screen.dart';
import 'package:runner_mobile/features/authentication/presentation/screens/login_screen.dart';
import 'package:runner_mobile/features/runner/data/ticket_claim_api.dart';
import 'package:runner_mobile/features/runner/data/registration_groups_api.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/domain/registration_group.dart';
import 'package:runner_mobile/features/runner/presentation/controllers/payment_controller.dart';
import 'package:runner_mobile/features/runner/presentation/screens/ticket_claim_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registration_detail_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/managed_groups_screen.dart';
import 'support/fake_runner_repository.dart';

final token = '${'a' * 32}.${'b' * 64}';
final claimLink = 'https://raceday.site/claim-ticket#$token';
const user = UserEntity(
  id: 'u1',
  username: 'runner',
  role: 'Runner',
  token: 'access',
  email: 'runner@example.com',
);
http.Response response(Object data, [int code = 200]) => http.Response(
  jsonEncode(data),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

class ClaimAuth implements AuthRepository {
  UserEntity? saved;
  int logins = 0;
  @override
  Future<UserEntity?> getSavedUser() async => saved;
  @override
  Future<UserEntity> login(String username, String password) async {
    logins++;
    return saved = user;
  }

  @override
  Future<void> logout() async => saved = null;
  @override
  Future<void> deleteToken() async => saved = null;
}

class PurchaseRepository extends FakeRunnerRepository {
  @override
  Future<Registration> registration(String id) async =>
      throw StateError('Purchaser cannot read a participant ticket');
}

class PurchaseGroups extends RegistrationGroupsApi {
  PurchaseGroups() : super(token: 'access');
  int checkouts = 0;
  @override
  Future<RegistrationGroup> get(String id) async => RegistrationGroup({
    'id': 'g1',
    'eventId': 'e1',
    'eventName': 'Race',
    'status': 'pending_payment',
    'totalAmount': 20000,
    'members': [
      {
        'id': 'r1',
        'eventId': 'e1',
        'distanceId': 'd1',
        'status': 'pending_payment',
        'requiresTicketClaim': true,
      },
      {
        'id': 'r2',
        'eventId': 'e1',
        'distanceId': 'd1',
        'status': 'pending_payment',
        'requiresTicketClaim': true,
      },
    ],
  });
  @override
  Future<RunnerPayment> checkout(String groupId, String registrationId) async {
    checkouts++;
    return RunnerPayment(
      id: 'p1',
      purpose: 'registration_group',
      referenceId: groupId,
      status: 'pending',
      amount: 20000,
      currency: 'VND',
      createdAt: DateTime(2026),
      qrCode: 'qr',
    );
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'Only a complete claim link yields a token; parser never performs network requests',
    () {
      expect(ticketClaimTokenFromLink(claimLink), token);
      expect(
        ticketClaimTokenFromLink('http://localhost:3000/claim-ticket#$token'),
        token,
      );
      expect(ticketClaimTokenFromLink('raceday://claim-ticket#$token'), token);
      for (final bad in [
        token,
        'file:///claim-ticket#$token',
        'https://raceday.site/other#$token',
        'https://raceday.site/claim-ticket?token=$token',
        'http:/claim-ticket#$token',
        '${claimLink}x',
      ]) {
        expect(ticketClaimTokenFromLink(bad), isNull, reason: bad);
      }
    },
  );

  test(
    'Claim requests use configured API with token in body and bearer only at accept',
    () async {
      final calls = <http.Request>[];
      final api = TicketClaimApi(
        client: ApiClient(
          client: MockClient((r) async {
            calls.add(r);
            return response(
              r.url.path.endsWith('/context')
                  ? {'email': 'runner@example.com', 'account': 'new'}
                  : r.url.path.endsWith('/accept')
                  ? {'registrationId': 'r1'}
                  : {},
            );
          }),
        ),
      );
      expect((await api.context(token))['account'], 'new');
      await api.register(token, 'runner', 'Password123');
      expect(await api.accept(token, 'access'), 'r1');
      expect(calls.map((r) => r.url.path), [
        '/api/v1/event/ticket-claims/context',
        '/api/v1/event/ticket-claims/register',
        '/api/v1/event/ticket-claims/accept',
      ]);
      expect(
        calls.every((r) => r.url.fragment.isEmpty && r.url.query.isEmpty),
        isTrue,
      );
      expect(calls[0].headers.containsKey('authorization'), isFalse);
      expect(calls[1].headers.containsKey('authorization'), isFalse);
      expect(calls[2].headers['authorization'], 'Bearer access');
      expect(jsonDecode(calls[1].body), {
        'token': token,
        'username': 'runner',
        'password': 'Password123',
      });
    },
  );

  test(
    'New ticket requires ownership, approval, BIB and unsuspended state for QR',
    () {
      final row = <String, dynamic>{
        'id': 'r1',
        'status': 'confirmed',
        'bibNumber': '1001',
        'requiresTicketClaim': true,
        'qrPayload': {'registration_id': 'r1', 'revision': 2, 'sig': 'signed'},
      };
      expect(Registration(row).hasTicket, isFalse);
      final owned = {...row, 'claimedAtUtc': '2026-12-18T01:00:00Z'};
      expect(Registration(owned).hasTicket, isTrue);
      for (final patch in [
        {'status': 'pending_approval'},
        {'ticketSuspended': true},
        {'eventCancelled': true},
        {'qrPayload': null},
        {'bibNumber': ''},
      ]) {
        expect(Registration({...owned, ...patch}).hasTicket, isFalse);
      }
      expect(
        Registration({'status': 'confirmed', 'bibNumber': '123'}).hasTicket,
        isFalse,
      );
      expect(
        Registration({...owned, 'qrPayload': 'signed-qr'}).qrJson,
        'signed-qr',
      );
    },
  );

  test(
    'Purchaser resumes group checkout without loading another participant ticket',
    () async {
      final repo = PurchaseRepository()..hasPayment = false;
      final groups = PurchaseGroups();
      final c = PaymentController(
        repository: repo,
        registrationId: 'r1',
        userId: 'u1',
        groupId: 'g1',
        groupsApi: groups,
      );
      await c.refresh(prepareCheckout: true);
      expect(c.error, isNull);
      expect(c.group!.members, hasLength(2));
      expect(groups.checkouts, 1);
      expect(repo.checkoutCalls, 0);
      expect(c.canPay, isTrue);
      c.dispose();
    },
  );

  test(
    'Group emails are required and normalized duplicates cannot be submitted',
    () {
      expect(
        validateGroupMembers([
          {
            'liabilityAccepted': true,
            'idNumber': '1',
            'email': ' A@example.com ',
          },
          {
            'liabilityAccepted': true,
            'idNumber': '2',
            'email': 'a@EXAMPLE.com',
          },
        ]),
        contains('email riêng'),
      );
      expect(
        validateGroupMembers([
          {
            'liabilityAccepted': true,
            'idNumber': '1',
            'email': 'a@example.com',
          },
          {'liabilityAccepted': true, 'idNumber': '2'},
        ]),
        isNotNull,
      );
      expect(
        validateGroupMembers([
          {
            'liabilityAccepted': true,
            'idNumber': '1',
            'email': 'a@example.com',
          },
          {
            'liabilityAccepted': true,
            'idNumber': '2',
            'email': 'b@example.com',
          },
        ]),
        isNull,
      );
    },
  );

  testWidgets(
    'Six OTP boxes accept a full paste, preserve digits and reject an incomplete code',
    (tester) async {
      final c = TextEditingController();
      final form = GlobalKey<FormState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Form(
              key: form,
              child: OtpCodeInput(controller: c),
            ),
          ),
        ),
      );
      expect(find.byType(TextField), findsNWidgets(6));
      await tester.enterText(find.byType(TextField).first, '123456');
      await tester.pump();
      expect(c.text, '123456');
      expect(form.currentState!.validate(), isTrue);
      expect(
        find
            .byType(TextField)
            .evaluate()
            .map((e) => (e.widget as TextField).controller!.text),
        ['1', '2', '3', '4', '5', '6'],
      );
      await tester.enterText(find.byType(TextField).at(2), '');
      expect(c.text, '12456');
      expect(form.currentState!.validate(), isFalse);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );

  testWidgets(
    'Invitation reuses signup with editable profile, locked email, OTP and automatic claim after login',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 1100);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final calls = <http.Request>[];
      final auth = ClaimAuth();
      final api = TicketClaimApi(
        client: ApiClient(
          client: MockClient((r) async {
            calls.add(r);
            if (r.url.path.endsWith('/context')) {
              return response({
                'email': 'runner@example.com',
                'account': 'new',
                'fullName': 'Original Runner',
                'phone': '0901234567',
              });
            }
            if (r.url.path.endsWith('/accept')) {
              return response({'message': 'Thử lại nhận vé.'}, 503);
            }
            return response({});
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TicketClaimScreen(link: claimLink, api: api, auth: auth),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AccountScreen), findsOneWidget);
      Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      final email = tester.widget<TextField>(field('Email'));
      expect(email.controller!.text, 'runner@example.com');
      expect(email.readOnly, isTrue);
      expect(
        tester.widget<TextField>(field('Họ và tên')).controller!.text,
        'Original Runner',
      );
      expect(
        tester
            .widget<TextField>(field('Số điện thoại (không bắt buộc)'))
            .controller!
            .text,
        '0901234567',
      );
      await tester.enterText(field('Họ và tên'), 'Edited Runner');
      await tester.enterText(field('Số điện thoại (không bắt buộc)'), '');
      await tester.enterText(field('Tên đăng nhập'), 'runner');
      await tester.enterText(field('Mật khẩu mới'), 'Password123');
      await tester.enterText(field('Xác nhận mật khẩu'), 'Password123');
      final register = find.widgetWithText(FilledButton, 'Tạo tài khoản');
      await tester.ensureVisible(register);
      await tester.tap(register);
      await tester.pumpAndSettle();
      expect(jsonDecode(calls.last.body), {
        'token': token,
        'username': 'runner',
        'password': 'Password123',
        'fullName': 'Edited Runner',
        'phone': '',
      });
      expect(calls.last.url.path, '/api/v1/event/ticket-claims/register');
      await tester.enterText(find.byType(TextField).at(1), '654321');
      final verify = find.widgetWithText(FilledButton, 'Xác thực email');
      await tester.ensureVisible(verify);
      await tester.tap(verify);
      await tester.pumpAndSettle();
      expect(calls.last.url.path, '/api/v1/iam/auth/verify-email');
      expect(jsonDecode(calls.last.body), {
        'email': 'runner@example.com',
        'otp': '654321',
      });
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(calls.where((r) => r.url.path.endsWith('/accept')), isEmpty);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.first, 'runner');
      await tester.enterText(fields.last, 'Password123');
      final login = find.widgetWithText(ElevatedButton, 'Đăng nhập');
      await tester.ensureVisible(login);
      await tester.tap(login);
      await tester.pumpAndSettle();
      expect(auth.logins, 1);
      final accept = calls.where((r) => r.url.path.endsWith('/accept')).single;
      expect(accept.headers['authorization'], 'Bearer access');
      expect(jsonDecode(accept.body), {'token': token});
      expect(find.text('Thử lại nhận vé.'), findsOneWidget);
      expect(find.text('Tiếp tục nhận vé'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Wrong account cannot accept; changing account retains invitation and uses shared login',
    (tester) async {
      final calls = <http.Request>[];
      final auth = ClaimAuth()
        ..saved = const UserEntity(
          id: 'other',
          username: 'other',
          role: 'Runner',
          token: 'other',
          email: 'other@example.com',
        );
      final api = TicketClaimApi(
        client: ApiClient(
          client: MockClient((r) async {
            calls.add(r);
            return response({
              'email': 'runner@example.com',
              'account': 'existing',
            });
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TicketClaimScreen(link: claimLink, api: api, auth: auth),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls.where((r) => r.url.path.endsWith('/accept')), isEmpty);
      await tester.tap(find.text('Đổi tài khoản'));
      await tester.pumpAndSettle();
      expect(auth.saved, isNull);
      expect(find.byType(LoginScreen), findsOneWidget);
      Navigator.of(tester.element(find.byType(LoginScreen))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Email nhận vé: runner@example.com'), findsOneWidget);
      expect(calls, hasLength(1));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Managed group shows independent five claims, five kits, three present without QR',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 740);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final calls = <http.Request>[];
      final api = RegistrationGroupsApi(
        token: 'access',
        client: ApiClient(
          client: MockClient((r) async {
            calls.add(r);
            return response([
              {
                'id': 'g1',
                'eventId': 'e1',
                'eventName': 'Nhóm chạy',
                'status': 'paid',
                'totalAmount': 50000,
                'memberCount': 5,
                'members': List.generate(
                  5,
                  (i) => {
                    'id': 'r$i',
                    'eventId': 'e1',
                    'distanceId': 'd1',
                    'status': 'confirmed',
                    'fullName': 'Thành viên $i',
                    'email': 'runner$i@example.com',
                    'requiresTicketClaim': true,
                    'claimedAtUtc': '2026-12-18T01:00:00Z',
                    'kitCollectedAtUtc': '2026-12-18T02:00:00Z',
                    if (i < 3) 'checkedInAtUtc': '2026-12-18T03:00:00Z',
                  },
                ),
              },
            ]);
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ManagedGroupsScreen(
            user: user,
            repository: FakeRunnerRepository(),
            api: api,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nhận vé 5/5'), findsOneWidget);
      expect(find.text('Nhận kit 5/5'), findsOneWidget);
      expect(find.text('Check-in 3/5'), findsOneWidget);
      expect(find.text('Gửi lại link'), findsNothing);
      expect(calls.single.url.path, '/api/v1/event/registration-groups/mine');
      expect(calls.single.headers['authorization'], 'Bearer access');
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'Representative resend targets exactly one member using authorized endpoint',
    () async {
      late http.Request call;
      final api = RegistrationGroupsApi(
        token: 'access',
        client: ApiClient(
          client: MockClient((r) async {
            call = r;
            return response({});
          }),
        ),
      );
      await api.resend('g1', 'r2');
      expect(
        call.url.path,
        '/api/v1/event/registration-groups/g1/members/r2/resend',
      );
      expect(call.method, 'POST');
      expect(call.headers['authorization'], 'Bearer access');
    },
  );
  testWidgets(
    'Pending invitation uses shared verification without replacing credentials and requires login',
    (tester) async {
      final calls = <http.Request>[];
      final api = TicketClaimApi(
        client: ApiClient(
          client: MockClient((r) async {
            calls.add(r);
            return response(
              r.url.path.endsWith('/context')
                  ? {'email': 'runner@example.com', 'account': 'pending'}
                  : {},
            );
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TicketClaimScreen(
            link: claimLink,
            api: api,
            auth: ClaimAuth()..saved = user,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AccountScreen), findsOneWidget);
      expect(find.byType(OtpCodeInput), findsOneWidget);
      final email = tester.widget<TextField>(find.byType(TextField).first);
      expect(email.readOnly, isTrue);
      await tester.enterText(find.byType(TextField).at(1), '123456');
      final verify = find.widgetWithText(FilledButton, 'Xác thực email');
      await tester.ensureVisible(verify);
      await tester.tap(verify);
      await tester.pumpAndSettle();
      expect(calls.last.url.path, '/api/v1/iam/auth/verify-email');
      expect(
        calls.where(
          (r) =>
              r.url.path.endsWith('/register') ||
              r.url.path.endsWith('/accept'),
        ),
        isEmpty,
      );
      expect(find.byType(LoginScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Verified recipient automatically accepts without a second button',
    (tester) async {
      final calls = <http.Request>[];
      final api = TicketClaimApi(
        client: ApiClient(
          client: MockClient((r) async {
            calls.add(r);
            return r.url.path.endsWith('/context')
                ? response({
                    'email': 'runner@example.com',
                    'account': 'existing',
                  })
                : response({'message': 'Vé tạm khóa.'}, 400);
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TicketClaimScreen(
            link: claimLink,
            api: api,
            auth: ClaimAuth()..saved = user,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls.map((r) => r.url.path), [
        '/api/v1/event/ticket-claims/context',
        '/api/v1/event/ticket-claims/accept',
      ]);
      expect(find.text('Vé tạm khóa.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Expired invitation preserves link and permits a replacement without registering',
    (tester) async {
      final api = TicketClaimApi(
        client: ApiClient(
          client: MockClient(
            (r) async => response({'message': 'Link nhận vé đã hết hạn.'}, 400),
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: TicketClaimScreen(link: claimLink, api: api, auth: ClaimAuth()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Link nhận vé đã hết hạn.'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        claimLink,
      );
      expect(find.text('Kiểm tra lời mời'), findsOneWidget);
    },
  );

  testWidgets('Successful automatic claim opens the recipient ticket detail', (
    tester,
  ) async {
    final calls = <http.Request>[];
    final api = TicketClaimApi(
      client: ApiClient(
        client: MockClient((r) async {
          calls.add(r);
          if (r.url.path.endsWith('/context')) {
            return response({'email': user.email, 'account': 'existing'});
          }
          if (r.url.path.endsWith('/accept'))
            return response({'registrationId': 'r1'});
          if (r.url.path.endsWith('/registrations/r1')) {
            return response({
              'id': 'r1',
              'eventId': 'e1',
              'distanceId': 'd1',
              'status': 'pending_approval',
              'fullName': 'Original Runner',
              'requiresTicketClaim': true,
            });
          }
          return response({'id': 'e1', 'name': 'Race', 'distances': []});
        }),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: TicketClaimScreen(
          link: claimLink,
          api: api,
          auth: ClaimAuth()..saved = user,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final detail = tester.widget<RegistrationDetailScreen>(
      find.byType(RegistrationDetailScreen),
    );
    expect(detail.registrationId, 'r1');
    expect(detail.user, user);
    expect(
      calls
          .where((r) => r.url.path.endsWith('/accept'))
          .single
          .headers['authorization'],
      'Bearer access',
    );
    await tester.pumpWidget(const SizedBox());
  });
}
