import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:runner_mobile/core/errors/app_exceptions.dart';
import 'package:runner_mobile/features/runner/data/registration_draft_store.dart';
import 'package:runner_mobile/features/runner/data/registration_groups_api.dart';
import 'package:runner_mobile/features/runner/data/runner_mappers.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/domain/registration_form_rules.dart';
import 'package:runner_mobile/features/runner/domain/registration_form_values.dart';
import 'package:runner_mobile/features/runner/domain/registration_validation.dart';
import 'package:runner_mobile/features/runner/presentation/controllers/payment_controller.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registration_form_screen.dart';
import 'package:runner_mobile/features/runner/presentation/widgets/pledge_widgets.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registration_detail_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/runner_profile_screen.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';
import 'support/fake_runner_repository.dart';

const runner = UserEntity(
  id: 'u1',
  username: 'runner',
  role: 'Runner',
  token: 'test',
);
Json validForm() => {
  'distanceId': 'd1',
  'fullName': 'Runner Test',
  'email': 'runner@example.com',
  'phone': '0901234567',
  'dateOfBirth': '2000-01-01',
  'idNumber': '012345678901',
  'gender': 'Male',
  'bloodType': 'O+',
  'medicalCodes': ['none'],
  'medication': 'None',
  'emergencyName': 'Nguyen Van B',
  'emergencyPhone': '0912345678',
  'emergencyRelation': 'Ba/Mẹ',
  'liabilityAccepted': true,
  'paymentTermsAccepted': true,
};

class HistoryWithoutQr extends FakeRunnerRepository {
  @override
  Future<List<RunnerPayment>> payments() async => [withoutQr()];
  RunnerPayment withoutQr() => RunnerPayment(
    id: pay.id,
    registrationId: pay.registrationId,
    status: paymentStatus,
    amount: pay.amount,
    currency: pay.currency,
    createdAt: pay.createdAt,
    checkoutUrl: pay.checkoutUrl,
  );
  @override
  Future<RunnerPayment> sync(String paymentId) async => withoutQr();
}

class PendingReadRepository extends FakeRunnerRepository {
  bool failRead = false;
  int detailReads = 0;
  @override
  Future<List<Registration>> registrations() async => [
    Registration({...reg.data, 'fullName': 'Stale list name'}),
  ];
  @override
  Future<Registration> registration(String id) async {
    detailReads++;
    if (failRead) throw Exception('offline');
    return reg;
  }
}

/// Email của người được đăng ký hộ chưa có tài khoản RaceDay.
class NewMemberGroups extends RegistrationGroupsApi {
  NewMemberGroups() : super(token: 'test');
  @override
  Future<Json> lookupMember(String eventId, String email) async => {
    'status': 'no_account',
  };
}

/// Hồ sơ có thể còn thiếu; bổ sung xong thì máy chủ hết báo thiếu.
class ProfileRepository extends FakeRunnerRepository {
  List<String> missing = [];
  bool refuse = false;
  @override
  Future<RunnerProfile> profile() async =>
      RunnerProfile({...profileData, 'missingProfileFields': missing});
  @override
  Future<RunnerProfile> updateProfile(Json body) async {
    profileData.addAll(body);
    missing = [];
    return profile();
  }

  @override
  Future<Registration> createRegistration(String eventId, Json body) async {
    if (refuse) {
      missing = ['identityPhoto'];
      throw AppException(
        'Hồ sơ của bạn còn thiếu: ảnh CCCD hoặc hộ chiếu.',
        400,
        'PROFILE_INCOMPLETE',
      );
    }
    return super.createRegistration(eventId, body);
  }
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> openForm(
  WidgetTester tester,
  FakeRunnerRepository repo, {
  bool rejected = false,
}) async {
  final race = await repo.event('e1');
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final reg = await Navigator.push<Registration>(
                context,
                MaterialPageRoute(
                  builder: (_) => RegistrationFormScreen(
                    race: race,
                    user: runner,
                    repository: repo,
                    existing: rejected ? repo.reg : null,
                  ),
                ),
              );
              if (context.mounted && reg != null) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => RegistrationDetailScreen(
                      registrationId: reg.id,
                      user: runner,
                      repository: repo,
                    ),
                  ),
                );
              }
            },
            child: const Text('Start'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Start'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('prefill normalizes dates, gender sources and medical JSON safely', () {
    expect(registrationBirthDate('2000-01-02T23:00:00-07:00'), '2000-01-02');
    expect(registrationBirthDate(' 2000-01-02 '), '2000-01-02');
    expect(registrationBirthDate('2000-02-30T00:00:00Z'), '');
    expect(registrationBirthDate('not a date'), '');
    expect(registrationBirthDate(null), '');
    for (final value in [1, ' 1 ', 'Male', 'NAM', 'm']) {
      expect(registrationGender(value), 'Male');
    }
    for (final value in [2, 'Female', 'nữ', 'nu', ' f ']) {
      expect(registrationGender(value), 'Female');
    }
    for (final value in [0, 3, 'Other', 'khác', ' khac ']) {
      expect(registrationGender(value), 'Other');
    }
    expect(registrationGender(0, fromProfile: true), isNull);
    expect(registrationGender('Unknown', fromProfile: true), isNull);
    expect(registrationMedicalCodes(['injury', ' none ']), ['injury', 'none']);
    expect(registrationMedicalCodes('["injury","respiratory"]'), [
      'injury',
      'respiratory',
    ]);
    expect(registrationMedicalCodes('{broken'), isEmpty);
    expect(registrationMedicalCodes('{"injury":true}'), isEmpty);
    expect(registrationMedicalCodes(null), isEmpty);
  });

  test('birth date validation and picker share local inclusive age bounds', () {
    final today = DateTime(2026, 10, 19, 0, 1);
    expect(runnerBirthDateAtAge(today, 5), DateTime(2021, 10, 19));
    expect(runnerBirthDateAtAge(today, 100), DateTime(1926, 10, 19));
    expect(
      validateRegistrationField('dateOfBirth', '2021-10-19', today: today),
      isNull,
    );
    expect(
      validateRegistrationField('dateOfBirth', '2021-10-20', today: today),
      isNotNull,
    );
    expect(
      validateRegistrationField('dateOfBirth', '1926-10-19', today: today),
      isNull,
    );
    expect(
      validateRegistrationField('dateOfBirth', '1926-10-18', today: today),
      isNotNull,
    );
    final leapDay = DateTime(2028, 2, 29);
    expect(runnerBirthDateAtAge(leapDay, 5), DateTime(2023, 2, 28));
    expect(
      validateRegistrationField('dateOfBirth', '2023-02-28', today: leapDay),
      isNull,
    );
    expect(
      validateRegistrationField('dateOfBirth', '2023-03-01', today: leapDay),
      isNotNull,
    );
  });

  testWidgets(
    'shirt size can be cleared and BIB name is limited while typing',
    (tester) async {
      final repo = FakeRunnerRepository()..hasRegistration = false;
      await const RegistrationDraftStore(
        'u1',
        'e1',
      ).save({...validForm(), 'shirtSize': 'M'});
      await openForm(tester, repo);
      await tapVisible(tester, find.byKey(const Key('form-next')));
      expect(find.textContaining('người giám hộ'), findsOneWidget);
      await tapVisible(tester, find.byKey(const ValueKey('shirtSize-M')));
      await tester.tap(find.text('Để trống / Chọn size').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shirtSize-null')), findsOneWidget);
      final bib = find.byKey(const Key('field-bibName'));
      await tester.ensureVisible(bib);
      await tester.enterText(bib, List.filled(41, 'A').join());
      expect(tester.widget<TextFormField>(bib).controller!.text.length, 40);
      await tapVisible(tester, find.byKey(const Key('form-next')));
      final draft = await const RegistrationDraftStore('u1', 'e1').read();
      expect(draft!['shirtSize'], isNull);
      expect((draft['bibName'] as String).length, 40);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('IAM profile date and gender prefill without editing the date', (
    tester,
  ) async {
    final repo = FakeRunnerRepository()..hasRegistration = false;
    repo.profileData.addAll({
      'dateOfBirth': '2000-01-02T00:00:00Z',
      'gender': ' 2 ',
    });
    await openForm(tester, repo);
    await tapVisible(tester, find.byKey(const Key('distance-d1')));
    await tapVisible(tester, find.byKey(const Key('form-next')));
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('field-dateOfBirth')))
          .controller!
          .text,
      '2000-01-02',
    );
    expect(find.byKey(const ValueKey('gender-Female')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'pending order uses fresh server data, offers only resume and never creates again',
    (tester) async {
      final repo = PendingReadRepository()
        ..createdBody = {...validForm(), 'fullName': 'Saved server name'};
      await const RegistrationDraftStore('u1', 'e1').save({
        ...validForm(),
        'fullName': 'Unsaved draft name',
        'distanceId': 'd2',
      });
      await openForm(tester, repo);
      expect(repo.detailReads, 1);
      final name = tester.widget<TextFormField>(
        find.byKey(const Key('field-fullName')),
      );
      expect(name.controller!.text, 'Saved server name');
      expect(name.enabled, isFalse);
      expect(find.byKey(const Key('form-next')), findsNothing);
      expect(find.byKey(const Key('resume-payment')), findsOneWidget);
      await tapVisible(tester, find.byKey(const Key('resume-payment')));
      expect(find.byKey(const Key('payment-qr')), findsOneWidget);
      expect(repo.createCalls, 0);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('field-fullName')), findsOneWidget);
      expect(find.byKey(const Key('resume-payment')), findsOneWidget);
      expect(repo.createCalls, 0);
      expect(
        (await const RegistrationDraftStore('u1', 'e1').read())!['fullName'],
        'Unsaved draft name',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('failed pending lookup blocks new order and can retry', (
    tester,
  ) async {
    final repo = PendingReadRepository()
      ..failRead = true
      ..createdBody = validForm();
    await openForm(tester, repo);
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('form-next'))).onPressed,
      isNull,
    );
    repo.failRead = false;
    await tapVisible(tester, find.text('Thử lại'));
    expect(find.byKey(const Key('resume-payment')), findsOneWidget);
    expect(repo.createCalls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'resuming an order already paid opens the ticket without checkout',
    (tester) async {
      final repo = PendingReadRepository()..createdBody = validForm();
      await openForm(tester, repo);
      repo.status = 'confirmed';
      repo.paymentStatus = 'paid';
      await tapVisible(tester, find.byKey(const Key('resume-payment')));
      expect(find.byType(RegistrationDetailScreen), findsOneWidget);
      expect(repo.checkoutCalls, 0);
      expect(repo.createCalls, 0);
      expect(await const RegistrationDraftStore('u1', 'e1').read(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('resuming an order cancelled elsewhere resets to a fresh form', (
    tester,
  ) async {
    final repo = PendingReadRepository()..createdBody = validForm();
    repo.profileData['idNumber'] = 'B1234567';
    await const RegistrationDraftStore('u1', 'e1').save(validForm());
    await openForm(tester, repo);
    repo.status = 'cancelled';
    await tapVisible(tester, find.byKey(const Key('resume-payment')));
    expect(find.byKey(const Key('distance-d1')), findsOneWidget);
    expect(find.byKey(const Key('resume-payment')), findsNothing);
    expect(find.byKey(const Key('form-next')), findsOneWidget);
    expect(repo.checkoutCalls, 0);
    expect(repo.createCalls, 0);
    expect(await const RegistrationDraftStore('u1', 'e1').read(), isNull);
    await tapVisible(tester, find.byKey(const Key('distance-d1')));
    await tapVisible(tester, find.byKey(const Key('form-next')));
    expect(tester.widget<TextFormField>(find.byKey(const Key('field-idNumber'))).controller!.text, 'B1234567');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'four steps require the same personal, medical and payment inputs as UserWeb',
    () {
      final data = validForm();
      for (var step = 0; step < 4; step++) {
        expect(validateRunnerStep(step, data), isEmpty);
      }
      for (final key in ['gender', 'dateOfBirth', 'idNumber']) {
        expect(validateRunnerStep(1, {...data, key: ''}), contains(key));
      }
      expect(
        validateRunnerStep(2, {...data, 'emergencyPhone': '+84 901 234 567'}),
        contains('emergencyPhone'),
      );
      expect(
        validateRunnerStep(2, {...data, 'emergencyRelation': ''}),
        contains('emergencyRelation'),
      );
      expect(
        validateRunnerStep(2, {...data, 'bloodType': ''}),
        contains('bloodType'),
      );
      expect(
        validateRunnerStep(3, {...data, 'paymentTermsAccepted': false}),
        contains('paymentTermsAccepted'),
      );
    },
  );

  test(
    'medical none is exclusive; any declared condition is refused at once',
    () {
      expect(toggleMedical(['none'], 'injury'), ['injury']);
      expect(toggleMedical(['injury', 'respiratory'], 'none'), ['none']);
      final data = {
        ...validForm(),
        'medicalCodes': ['injury'],
      };
      expect(validateRunnerStep(2, data), {
        'medicalCodes': medicalRefusedMessage,
      });
      for (final code in medicalOptions.keys) {
        expect(hasMedicalCondition([code]), code != 'none', reason: code);
      }
      expect(validateRunnerStep(2, validForm()), isEmpty);
    },
  );

  test('drafts are isolated by account and event and can be cleared', () async {
    const draft = RegistrationDraftStore('u1', 'e1');
    await draft.save(validForm());
    expect((await draft.read())?['fullName'], 'Runner Test');
    expect(await const RegistrationDraftStore('u2', 'e1').read(), isNull);
    expect(await const RegistrationDraftStore('u1', 'e2').read(), isNull);
    await draft.clear();
    expect(await draft.read(), isNull);
  });

  test(
    'checkout QR and transfer information survive history and sync responses',
    () async {
      final repo = HistoryWithoutQr();
      final c = PaymentController(
        repository: repo,
        registrationId: 'r1',
        userId: 'u1',
      );
      await c.refresh(prepareCheckout: true);
      expect(repo.checkoutCalls, 1);
      expect(c.payment?.qrCode, repo.pay.qrCode);
      await c.poll();
      await c.refresh(prepareCheckout: true);
      expect(repo.checkoutCalls, 1);
      expect(c.payment?.accountNumber, '123456789');
      final parsed = paymentFromJson({
        'id': 'p2',
        'status': 'pending',
        'amount': 100,
        'createdAtUtc': '2026-01-01T00:00:00Z',
        'qrCode': 'bank payload',
        'accountName': 'BTC',
        'accountNumber': '999',
        'bin': '970422',
        'transferDescription': 'RD 123',
      });
      expect(parsed.qrCode, 'bank payload');
      expect(parsed.transferDescription, 'RD 123');
      expect(parsed.withCheckoutData(c.payment).accountNumber, '999');
      c.dispose();
    },
  );

  test(
    'cancel closes the mock payment before cancelling registration',
    () async {
      final repo = FakeRunnerRepository();
      final c = PaymentController(
        repository: repo,
        registrationId: 'r1',
        userId: 'u1',
      );
      await c.refresh();
      expect(await c.cancel(), isTrue);
      expect(repo.mockCancelCalls, 1);
      expect(repo.cancelCalls, 1);
      expect(repo.paymentStatus, 'cancelled');
      c.dispose();
    },
  );

  testWidgets('four steps, payment back keeps form, cancel resets it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = FakeRunnerRepository()..hasRegistration = false;
    await const RegistrationDraftStore('u1', 'e1').save(validForm());
    await openForm(tester, repo);
    for (var i = 0; i < 3; i++) {
      await tapVisible(tester, find.byKey(const Key('form-next')));
    }
    await tapVisible(tester, find.byKey(const Key('form-next')));
    expect(find.byKey(const Key('payment-qr')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('field-fullName')))
          .controller!
          .text,
      'Runner Test',
    );
    expect(find.byKey(const Key('form-next')), findsNothing);
    expect(repo.createCalls, 1);
    expect(find.byKey(const Key('resume-payment')), findsOneWidget);
    await tapVisible(tester, find.byKey(const Key('resume-payment')));
    await tapVisible(tester, find.text('Hủy thanh toán'));
    await tapVisible(tester, find.text('Hủy đơn'));
    expect(repo.cancelCalls, 1);
    expect(repo.mockCancelCalls, 1);
    expect(repo.createCalls, 1);
    expect(find.byKey(const Key('distance-d1')), findsOneWidget);
    expect(find.byKey(const Key('resume-payment')), findsNothing);
    expect(await const RegistrationDraftStore('u1', 'e1').read(), isNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'mock success returns approval screen; approval polling reveals BIB',
    (tester) async {
      final repo = FakeRunnerRepository()..hasRegistration = false;
      await const RegistrationDraftStore('u1', 'e1').save(validForm());
      await openForm(tester, repo);
      for (var i = 0; i < 4; i++) {
        await tapVisible(tester, find.byKey(const Key('form-next')));
      }
      await tapVisible(tester, find.byKey(const Key('mock-pay')));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(RegistrationDetailScreen), findsOneWidget);
      expect(find.text('Chờ BTC duyệt'), findsOneWidget);
      expect(find.text('1001'), findsNothing);
      repo.status = 'confirmed';
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('1001'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('rejected runner resubmits without creating a payment', (
    tester,
  ) async {
    final repo = FakeRunnerRepository()
      ..status = 'rejected'
      ..paymentStatus = 'paid'
      ..createdBody = {
        ...validForm(),
        'gender': 'khac',
        'dateOfBirth': '2000-01-01T00:00:00Z',
        'medicalCodes': '["none"]',
      };
    await openForm(tester, repo, rejected: true);
    await tapVisible(tester, find.byKey(const Key('form-next')));
    // Nộp lại phải tự xác nhận lại, không được tích sẵn.
    await tapVisible(tester, find.byKey(const Key('form-next')));
    expect(repo.resubmitCalls, 0);
    await tapVisible(tester, find.byKey(const Key('liability')));
    await tapVisible(tester, find.byKey(const Key('form-next')));
    expect(repo.status, 'pending_approval');
    expect(repo.checkoutCalls, 0);
    expect(repo.createCalls, 0);
    expect(repo.resubmitCalls, 1);
    expect(repo.createdBody!['gender'], 'Other');
    expect(repo.createdBody!['dateOfBirth'], '2000-01-01');
    expect(repo.createdBody!['medicalCodes'], ['none']);
    expect(find.byType(RegistrationDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('declared illness blocks the medical step until it is removed', (
    tester,
  ) async {
    final repo = FakeRunnerRepository()..hasRegistration = false;
    await const RegistrationDraftStore('u1', 'e1').save(validForm());
    await openForm(tester, repo);
    await tapVisible(tester, find.byKey(const Key('form-next')));
    await tapVisible(tester, find.byKey(const Key('form-next')));
    FilledButton next() =>
        tester.widget<FilledButton>(find.byKey(const Key('form-next')));
    expect(find.byKey(const Key('field-medication')), findsOneWidget);
    expect(find.byType(MedicalRefusalNotice), findsNothing);
    expect(next().onPressed, isNotNull);

    final injury = find.text(medicalOptions['injury']!);
    await tapVisible(tester, injury);
    expect(find.text('Không đủ điều kiện đăng ký'), findsOneWidget);
    expect(find.byKey(const Key('health-file')), findsNothing);
    expect(next().onPressed, isNull);

    await tapVisible(tester, injury);
    await tapVisible(tester, find.text(medicalOptions['none']!));
    expect(find.byType(MedicalRefusalNotice), findsNothing);
    expect(next().onPressed, isNotNull);
    expect(repo.createCalls, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('group member with an illness cannot be saved', (tester) async {
    final repo = FakeRunnerRepository();
    final race = await repo.event('e1');
    await tester.pumpWidget(
      MaterialApp(
        home: RegistrationFormScreen(
          race: race,
          user: runner,
          repository: repo,
          groupMember: {
            ...validForm(),
            'isSelf': false,
            'medicalCodes': ['cardiovascular'],
          },
          memberNumber: 2,
          groupsApi: NewMemberGroups(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(MedicalRefusalNotice),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(MedicalRefusalNotice), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('form-next'))).onPressed,
      isNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'incomplete profile shows what is missing, then returns to the form',
    (tester) async {
      final repo = ProfileRepository()
        ..hasRegistration = false
        ..missing = ['phone', 'identityPhoto'];
      await openForm(tester, repo);
      expect(find.text('Hoàn thiện hồ sơ để đăng ký'), findsOneWidget);
      expect(find.text('• Số điện thoại'), findsOneWidget);
      expect(find.text('• Ảnh CCCD hoặc hộ chiếu'), findsOneWidget);
      expect(find.byKey(const Key('form-next')), findsNothing);
      expect(find.byKey(const Key('distance-d1')), findsNothing);

      await tapVisible(
        tester,
        find.widgetWithText(FilledButton, 'Hoàn thiện hồ sơ'),
      );
      expect(find.byType(RunnerProfileScreen), findsOneWidget);
      await tapVisible(tester, find.widgetWithText(FilledButton, 'Lưu hồ sơ'));
      expect(find.byType(RunnerProfileScreen), findsNothing);
      expect(find.byKey(const Key('distance-d1')), findsOneWidget);
      expect(find.byKey(const Key('form-next')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('own ID number follows the profile even with an older draft', (
    tester,
  ) async {
    final repo = ProfileRepository()..hasRegistration = false;
    repo.profileData.addAll({
      'fullName': 'Nguyễn Văn An',
      'dateOfBirth': '1999-03-12',
      'gender': 2,
      'idNumber': '001099012345',
    });
    await const RegistrationDraftStore('u1', 'e1').save(validForm());
    await openForm(tester, repo);
    await tapVisible(tester, find.byKey(const Key('form-next')));
    String text(String key) => tester
        .widget<TextFormField>(find.byKey(Key('field-$key')))
        .controller!
        .text;
    expect(text('idNumber'), '001099012345');
    // Nháp lưu trước khi hồ sơ được sửa theo CCCD: lấy lại theo hồ sơ.
    expect(text('fullName'), 'Nguyễn Văn An');
    expect(text('dateOfBirth'), '1999-03-12');
    expect(find.text('Nữ'), findsOneWidget);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const Key('field-idNumber')),
              matching: find.byType(EditableText),
            ),
          )
          .readOnly,
      isTrue,
    );
    expect(find.textContaining('Muốn đổi, hãy cập nhật'), findsOneWidget);

    // VĐV sửa họ tên trong form rồi mở lại: hồ sơ không đổi nên giữ bản đã sửa.
    await tester.enterText(
      find.byKey(const Key('field-fullName')),
      'Nguyễn Văn An B',
    );
    await tapVisible(tester, find.byKey(const Key('form-next')));
    await tester.pumpWidget(const SizedBox.shrink());
    await openForm(tester, repo);
    await tapVisible(tester, find.byKey(const Key('form-next')));
    expect(text('fullName'), 'Nguyễn Văn An B');
    expect(text('idNumber'), '001099012345');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'server refusal for an incomplete profile replaces the form with the list',
    (tester) async {
      final repo = ProfileRepository()
        ..hasRegistration = false
        ..refuse = true;
      await const RegistrationDraftStore('u1', 'e1').save(validForm());
      await openForm(tester, repo);
      for (var i = 0; i < 4; i++) {
        await tapVisible(tester, find.byKey(const Key('form-next')));
      }
      expect(find.text('Hoàn thiện hồ sơ để đăng ký'), findsOneWidget);
      expect(find.text('• Ảnh CCCD hoặc hộ chiếu'), findsOneWidget);
      expect(find.byKey(const Key('form-next')), findsNothing);
      expect(repo.createCalls, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a rejected registration can be resubmitted with a thin profile',
    (tester) async {
      final repo = ProfileRepository()
        ..status = 'rejected'
        ..createdBody = validForm()
        ..missing = ['identityPhoto'];
      await openForm(tester, repo, rejected: true);
      expect(find.byKey(const Key('form-next')), findsOneWidget);
      expect(find.text('Hoàn thiện hồ sơ để đăng ký'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('passport and medication rules match UserWeb', () {
    for (final id in ['012345678901', 'B1234567', 'ab1234']) {
      expect(validateRegistrationField('idNumber', id), isNull, reason: id);
    }
    // CMND 9 số không còn được nhận.
    for (final id in [
      '123456789',
      '123456',
      'A1234',
      'B1234567890123',
      'B123-456',
    ]) {
      expect(validateRegistrationField('idNumber', id), isNotNull, reason: id);
    }
    expect(
      validateRunnerStep(2, {...validForm(), 'medication': ''}),
      contains('medication'),
    );
    expect(
      validateRunnerStep(2, {...validForm(), 'medication': 'a' * 201}),
      contains('medication'),
    );
    expect(
      validateRunnerStep(2, {...validForm(), 'medication': 'Không có'}),
      isEmpty,
    );
  });

  testWidgets('profile identity overrides a stale draft and is locked', (
    tester,
  ) async {
    final repo = FakeRunnerRepository()..hasRegistration = false;
    repo.profileData['idNumber'] = 'B1234567';
    await const RegistrationDraftStore('u1', 'e1').save(validForm());
    await openForm(tester, repo);
    await tapVisible(tester, find.byKey(const Key('form-next')));
    final identity = tester.widget<TextFormField>(
      find.byKey(const Key('field-idNumber')),
    );
    expect(identity.controller!.text, 'B1234567');
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('field-idNumber')),
              matching: find.byType(TextField),
            ),
          )
          .readOnly,
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'group form saves BIB and medication only after explicit member consent',
    (tester) async {
      final repo = FakeRunnerRepository();
      final race = await repo.event('e1');
      Json? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () async {
                  result = await Navigator.push<Json>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RegistrationFormScreen(
                        race: race,
                        distance: race.distances.first,
                        user: runner,
                        repository: repo,
                        memberNumber: 2,
                        groupsApi: NewMemberGroups(),
                        groupMember: {
                          ...validForm(),
                          'isSelf': false,
                          'liabilityAccepted': false,
                        },
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tapVisible(tester, find.text('Open'));
      expect(find.text('Lưu thông tin người này'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('field-bibName')),
        'RUNNER TWO',
      );
      await tapVisible(tester, find.byKey(const Key('form-next')));
      expect(result, isNull);
      await tapVisible(tester, find.byKey(const Key('liability')));
      await tester.ensureVisible(find.byKey(const Key('field-medication')));
      await tester.enterText(
        find.byKey(const Key('field-medication')),
        'Không có',
      );
      await tester.pump();
      await tapVisible(tester, find.byKey(const Key('form-next')));
      expect(
        result,
        isNull,
        reason: 'Editing health data invalidates the previous consent',
      );
      await tapVisible(tester, find.byKey(const Key('liability')));
      await tapVisible(tester, find.byKey(const Key('form-next')));
      expect(result?['bibName'], 'RUNNER TWO');
      expect(result?['medication'], 'Không có');
      expect(result?['liabilityAccepted'], isTrue);
      expect(find.byKey(const Key('health-file')), findsNothing);
    },
  );
}
