import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:runner_mobile/core/errors/app_exceptions.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';
import 'package:runner_mobile/features/runner/data/registration_draft_store.dart';
import 'package:runner_mobile/features/runner/data/registration_groups_api.dart';
import 'package:runner_mobile/features/runner/domain/registration_group.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/presentation/screens/group_registration_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/payment_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registration_form_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/runner_profile_screen.dart';
import 'support/fake_runner_repository.dart';
import 'support/identity_fakes.dart';

const runner = UserEntity(
  id: 'u1',
  username: 'runner',
  role: 'Runner',
  token: 'test',
);
const member = {
  'status': 'found',
  'fullName': 'Trần Thị Bình',
  'phone': '09xxxx94xx',
  'gender': 'Female',
  'dateOfBirth': 'xx/xx/1998',
  'idNumber': '07xxxxxx43xx',
  'missingFields': <String>[],
};

/// Mục y tế và liên hệ khẩn cấp đã nhập sẵn, mỗi test chỉ cần nhập phần cá nhân.
const health = {
  'bloodType': 'O+',
  'medication': 'Không có',
  'medicalCodes': ['none'],
  'emergencyName': 'Nguyen Van B',
  'emergencyPhone': '0912345678',
  'emergencyRelation': 'Ba/Mẹ',
};

/// Phần cá nhân và lời cam kết của một người đã lưu trong bản nháp của nhóm.
const personal = {
  'phone': '0901234567',
  'dateOfBirth': '1999-03-12',
  'gender': 'Male',
  'liabilityAccepted': true,
};

class LookupApi extends RegistrationGroupsApi {
  LookupApi(this.answers) : super(token: 'test');

  /// Trả lời theo email: `Json` hoặc lỗi; email không có ở đây thì chưa có tài khoản.
  final Map<String, Object> answers;
  final lookups = <String>[], checked = <String>[];
  Completer<void>? gate;
  List<Json>? created;
  Object? createFailure;
  RegistrationGroup? group;

  @override
  Future<Json> lookupMember(String eventId, String email) async {
    lookups.add(email);
    await gate?.future;
    final answer = answers[email] ?? {'status': 'no_account'};
    if (answer is! Map) throw answer;
    return Json.from(answer);
  }

  @override
  Future<String?> checkMember(String eventId, Json member) async {
    checked.add(member['idNumber'] as String);
    return null;
  }

  @override
  Future<RegistrationGroup> create(String eventId, List<Json> members) async {
    created = members;
    if (createFailure != null) throw createFailure!;
    return group = _group();
  }

  RegistrationGroup _group() => RegistrationGroup({
    'id': 'g1',
    'eventId': 'e1',
    'status': 'pending_payment',
    'totalAmount': 1600000,
    'members': [
      for (var i = 1; i <= 2; i++)
        {
          'id': 'r$i',
          'eventId': 'e1',
          'status': 'pending_payment',
          'fullName': 'Người thứ $i',
        },
    ],
  });

  @override
  Future<RegistrationGroup> get(String id) async => group ?? _group();
}

void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(700, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Finder key(String name) => find.byKey(Key(name));

Future<void> press(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Xác nhận cam kết rồi lưu thông tin một người.
Future<void> pledgeAndSave(WidgetTester tester) async {
  await tester.ensureVisible(key('liability'));
  await tester.pumpAndSettle();
  await press(tester, key('liability'));
  await press(tester, key('form-next'));
}

/// Chưa kiểm tra được email thì phần y tế và cam kết cũng còn khóa.
void expectHealthLocked(WidgetTester tester, String reason) => expect(
  tester.widget<CheckboxListTile>(key('medical-none')).onChanged,
  isNull,
  reason: reason,
);

/// Gõ email rồi bấm Xong trên bàn phím.
Future<void> enterEmail(WidgetTester tester, String email) async {
  await tester.enterText(key('field-email'), email);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

bool enabled(WidgetTester tester, String field) =>
    tester.widget<TextFormField>(key('field-$field')).enabled;

String text(WidgetTester tester, String field) =>
    tester.widget<TextFormField>(key('field-$field')).controller!.text;

/// Mở form người thứ [number]; kết quả trả về màn nhóm nằm trong `result.value`.
Future<ValueNotifier<Json?>> openMember(
  WidgetTester tester,
  LookupApi api, {
  int number = 2,
  List<Json> group = const [
    {'isSelf': true, 'email': 'runner@example.com'},
    {'isSelf': false},
  ],
  Json saved = const {},
}) async {
  tall(tester);
  final result = ValueNotifier<Json?>(null);
  final repository = FakeRunnerRepository();
  final race = await repository.event('e1');
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result.value = await Navigator.push<Json>(
            context,
            MaterialPageRoute(
              builder: (_) => RegistrationFormScreen(
                race: race,
                distance: race.distances.first,
                user: runner,
                repository: repository,
                groupMember: {
                  'distanceId': 'd1',
                  'isSelf': false,
                  ...health,
                  ...saved,
                },
                memberNumber: number,
                groupMembers: group,
                groupsApi: api,
              ),
            ),
          ),
          child: const Text('Start'),
        ),
      ),
    ),
  );
  await press(tester, find.text('Start'));
  return result;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('email lookup posts only the email to the group endpoint', () async {
    late http.Request sent;
    final api = RegistrationGroupsApi(
      token: 'runner-token',
      client: ApiClient(
        client: MockClient((request) async {
          sent = request;
          return http.Response('{"status":"no_account"}', 200);
        }),
      ),
    );
    expect(await api.lookupMember('e1', 'binh@example.com'), {
      'status': 'no_account',
    });
    expect(sent.method, 'POST');
    expect(sent.url.path, '/api/v1/event/e1/registration-groups/lookup-member');
    expect(jsonDecode(sent.body), {'email': 'binh@example.com'});
    expect(sent.headers['Authorization'], 'Bearer runner-token');
  });

  test('every lookup status has its own outcome', () {
    MemberLookup read(Json data, [int? self]) =>
        MemberLookup.fromJson(data, selfNumber: self);

    final none = read({'status': 'no_account'});
    expect((none.error, none.hasAccount), (null, false));
    expect(none.locked, isEmpty);

    final found = read(member);
    expect((found.error, found.hasAccount), (null, true));
    expect(found.locked, {
      'fullName': 'Trần Thị Bình',
      'phone': '09xxxx94xx',
      'gender': 'Nữ',
      'dateOfBirth': 'xx/xx/1998',
      'idNumber': '07xxxxxx43xx',
    });
    // Hồ sơ thiếu ô nào thì chỉ ô đó mở.
    final thin = read({
      ...member,
      'phone': null,
      'dateOfBirth': '',
      'missingFields': ['phone', 'dateOfBirth'],
    });
    expect(thin.locked.keys, {'fullName', 'gender', 'idNumber'});

    expect(
      read({'status': 'already_registered'}).error,
      'Người này đã có suất đăng ký trên giải.',
    );
    expect(
      read({'status': 'self'}).error,
      'Đây là email của bạn. Hãy chọn «Tôi cũng tham gia» để đăng ký cho mình.',
    );
    expect(
      read({'status': 'self'}, 1).error,
      'Email trùng với người 1 trong nhóm.',
    );
    for (final status in ['unavailable', 'khác', null]) {
      expect(
        read({'status': status}).error,
        'Không dùng được email này để nhận vé.',
      );
    }
  });

  test('duplicate emails point to the other member, not to oneself', () {
    final members = [
      {'email': 'an@example.com'},
      {'email': ' Binh@Example.com '},
      <String, dynamic>{},
    ];
    expect(duplicateEmailNumber(members, 3, 'binh@example.com'), 2);
    expect(duplicateEmailNumber(members, 2, 'binh@example.com'), isNull);
    expect(duplicateEmailNumber(members, 3, 'cuong@example.com'), isNull);
  });

  test(
    'locked ID numbers pass the group check and stay out of the request',
    () {
      final locked = {
        'email': 'binh@example.com',
        'idNumber': '',
        'medicalCodes': ['none'],
        'liabilityAccepted': true,
        '_locked': {'idNumber': '07xxxxxx43xx'},
        '_checked': true,
        '_profile': 'v1',
      };
      final self = {
        'email': 'an@example.com',
        'idNumber': '001099012345',
        'isSelf': true,
        'liabilityAccepted': true,
      };
      expect(validateGroupMembers([self, locked]), isNull);
      expect(
        validateGroupMembers([
          self,
          {...locked, 'liabilityAccepted': false},
        ]),
        'Vui lòng xác nhận cam kết cho người 2.',
      );
      expect(
        validateGroupMembers([
          self,
          {...locked}..remove('_locked'),
        ]),
        'Vui lòng hoàn tất thông tin người 2.',
      );
      expect(groupMemberInput(locked).keys, {
        'email',
        'idNumber',
        'medicalCodes',
      });
      expect(locked.containsKey('_locked'), isTrue);
    },
  );

  testWidgets('email comes first and opens the other fields once checked', (
    tester,
  ) async {
    final api = LookupApi({});
    await openMember(tester, api);
    expect(
      tester.getTopLeft(key('field-email')).dy,
      lessThan(tester.getTopLeft(key('field-fullName')).dy),
    );
    expect(find.text('Email nhận vé *'), findsOneWidget);
    expect(
      find.text('Nhập email trước. Kiểm tra xong thì các ô bên dưới mở ra.'),
      findsOneWidget,
    );
    for (final field in ['fullName', 'phone', 'dateOfBirth', 'idNumber']) {
      expect(enabled(tester, field), isFalse, reason: field);
    }

    api.gate = Completer<void>();
    await tester.enterText(key('field-email'), 'moi@example.com');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('Đang kiểm tra email…'), findsOneWidget);
    expect(enabled(tester, 'fullName'), isFalse);
    api.gate!.complete();
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Email này chưa có tài khoản RaceDay. Bạn nhập thông tin bên dưới, vé sẽ được gửi về email này.',
      ),
      findsOneWidget,
    );
    for (final field in ['fullName', 'phone', 'dateOfBirth', 'idNumber']) {
      expect(enabled(tester, field), isTrue, reason: field);
      expect(text(tester, field), '', reason: field);
    }
    // Rời ô và bấm Xong dùng chung một lượt tra.
    expect(api.lookups, ['moi@example.com']);
  });

  testWidgets('touching outside the email field also checks it', (
    tester,
  ) async {
    final api = LookupApi({});
    await openMember(tester, api);
    await tester.enterText(key('field-email'), 'moi@example.com');
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.text('Thông tin cá nhân').last));
    await tester.pumpAndSettle();
    expect(api.lookups, ['moi@example.com']);
    expect(enabled(tester, 'fullName'), isTrue);
  });

  testWidgets('a RaceDay member is shown masked and cannot be edited', (
    tester,
  ) async {
    final api = LookupApi({'binh@example.com': member});
    final result = await openMember(tester, api);
    await enterEmail(tester, 'binh@example.com');
    expect(
      find.text(
        'Đã có tài khoản RaceDay. Thông tin được lấy từ hồ sơ của thành viên.',
      ),
      findsOneWidget,
    );
    for (final (field, value) in [
      ('fullName', 'Trần Thị Bình'),
      ('phone', '09xxxx94xx'),
      ('gender', 'Nữ'),
      ('dateOfBirth', 'xx/xx/1998'),
      ('idNumber', '07xxxxxx43xx'),
    ]) {
      expect(key('field-$field'), findsNothing, reason: field);
      expect(
        find.descendant(of: key('locked-$field'), matching: find.text(value)),
        findsOneWidget,
        reason: field,
      );
      expect(
        find.descendant(
          of: key('locked-$field'),
          matching: find.byType(EditableText),
        ),
        findsNothing,
        reason: field,
      );
    }

    await pledgeAndSave(tester);
    // Ô khóa gửi trống để máy chủ tự lấy giá trị thật.
    final saved = result.value!;
    expect(saved['email'], 'binh@example.com');
    for (final field in ['fullName', 'phone', 'gender', 'idNumber']) {
      expect(saved[field], '', reason: field);
    }
    expect(saved['dateOfBirth'], isNull);
    expect(lockedMemberFields(saved)['idNumber'], '07xxxxxx43xx');
    expect(saved['bloodType'], 'O+');
  });

  testWidgets('only the fields missing from the member profile stay open', (
    tester,
  ) async {
    final api = LookupApi({
      'binh@example.com': {
        ...member,
        'phone': null,
        'missingFields': ['phone'],
      },
    });
    final result = await openMember(tester, api);
    await enterEmail(tester, 'binh@example.com');
    expect(key('locked-phone'), findsNothing);
    expect(enabled(tester, 'phone'), isTrue);
    expect(key('locked-idNumber'), findsOneWidget);

    await press(tester, key('form-next'));
    expect(find.text('Vui lòng nhập thông tin này.'), findsOneWidget);
    await tester.enterText(key('field-phone'), '0987654321');
    await pledgeAndSave(tester);
    expect(result.value!['phone'], '0987654321');
    expect(result.value!['idNumber'], '');
  });

  testWidgets('changing the email drops the filled profile and checks again', (
    tester,
  ) async {
    final api = LookupApi({'binh@example.com': member});
    await openMember(tester, api);
    await enterEmail(tester, 'binh@example.com');
    expect(key('locked-fullName'), findsOneWidget);

    await tester.enterText(key('field-email'), 'binh2@example.com');
    await tester.pump();
    expect(key('locked-fullName'), findsNothing);
    expect(text(tester, 'fullName'), '');
    expect(enabled(tester, 'fullName'), isFalse);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(api.lookups, ['binh@example.com', 'binh2@example.com']);
    expect(enabled(tester, 'fullName'), isTrue);
    expect(text(tester, 'fullName'), '');
  });

  testWidgets('a late answer for an older email is ignored', (tester) async {
    final api = LookupApi({'binh@example.com': member})
      ..gate = Completer<void>();
    await openMember(tester, api);
    await tester.enterText(key('field-email'), 'binh@example.com');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.enterText(key('field-email'), 'khac@example.com');
    await tester.pump();
    api.gate!.complete();
    await tester.pumpAndSettle();
    expect(key('locked-fullName'), findsNothing);
    expect(enabled(tester, 'fullName'), isFalse);
  });

  testWidgets('emails that cannot hold a ticket keep the form closed', (
    tester,
  ) async {
    final api = LookupApi({
      'daco@example.com': {'status': 'already_registered'},
      'btc@example.com': {'status': 'unavailable'},
      'toi@example.com': {'status': 'self'},
    });
    await openMember(tester, api);
    for (final (email, message, asked) in [
      ('daco@example.com', 'Người này đã có suất đăng ký trên giải.', true),
      ('btc@example.com', 'Không dùng được email này để nhận vé.', true),
      ('toi@example.com', 'Email trùng với người 1 trong nhóm.', true),
      // Trùng trong nhóm hoặc sai dạng thì không cần hỏi máy chủ.
      ('Runner@example.com', 'Email trùng với người 1 trong nhóm.', false),
      ('sai-email', 'Email không hợp lệ.', false),
    ]) {
      final before = api.lookups.length;
      await enterEmail(tester, email);
      expect(find.text(message), findsOneWidget, reason: email);
      expect(enabled(tester, 'fullName'), isFalse, reason: email);
      expect(api.lookups.length - before, asked ? 1 : 0, reason: email);
      await press(tester, key('form-next'));
      expect(find.text(message), findsOneWidget, reason: email);
      expectHealthLocked(tester, email);
    }
  });

  testWidgets('own email is explained when the leader does not run', (
    tester,
  ) async {
    final api = LookupApi({
      'toi@example.com': {'status': 'self'},
    });
    await openMember(
      tester,
      api,
      number: 1,
      group: const [
        {'isSelf': false},
        {'isSelf': false},
      ],
    );
    await enterEmail(tester, 'toi@example.com');
    expect(
      find.text(
        'Đây là email của bạn. Hãy chọn «Tôi cũng tham gia» để đăng ký cho mình.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a failed check offers a retry and blocks saving', (
    tester,
  ) async {
    final api = LookupApi({'binh@example.com': NetworkException()});
    await openMember(tester, api);
    await enterEmail(tester, 'binh@example.com');
    expect(find.text('Chưa kiểm tra được email.'), findsOneWidget);
    expect(enabled(tester, 'fullName'), isFalse);
    await press(tester, key('form-next'));
    expect(key('form-next'), findsOneWidget);
    expectHealthLocked(tester, 'mất mạng');

    api.answers['binh@example.com'] = AppException(
      'Bạn thao tác quá nhanh. Vui lòng thử lại sau.',
      429,
    );
    await press(tester, find.text('Thử lại'));
    expect(
      find.text('Bạn thao tác quá nhanh. Vui lòng thử lại sau.'),
      findsOneWidget,
    );

    api.answers['binh@example.com'] = member;
    await press(tester, find.text('Thử lại'));
    expect(key('locked-fullName'), findsOneWidget);
    expect(find.text('Thử lại'), findsNothing);
  });

  testWidgets('pressing save right after typing the email checks it once', (
    tester,
  ) async {
    final api = LookupApi({'binh@example.com': member});
    await openMember(tester, api);
    await tester.enterText(key('field-email'), 'binh@example.com');
    await press(tester, key('form-next'));
    expect(api.lookups, ['binh@example.com']);
    // Hồ sơ thành viên đủ nên chỉ còn thiếu lời cam kết.
    expect(find.text('Cần chấp nhận điều khoản trách nhiệm.'), findsOneWidget);
  });

  testWidgets('reopening a saved member checks the email again', (
    tester,
  ) async {
    final api = LookupApi({'binh@example.com': member});
    await openMember(
      tester,
      api,
      saved: const {
        'email': 'binh@example.com',
        'fullName': '',
        'idNumber': '',
        '_locked': {'fullName': 'Tên cũ'},
      },
    );
    expect(api.lookups, ['binh@example.com']);
    expect(find.text('Trần Thị Bình'), findsOneWidget);
    expect(find.text('Tên cũ'), findsNothing);
  });

  group('group registration', () {
    late ProfileRepository repository;
    setUp(() {
      repository = ProfileRepository()
        ..hasRegistration = false
        ..hasPayment = false;
      repository.profileData.addAll({
        'fullName': 'Nguyễn Văn An',
        'dateOfBirth': '1999-03-12',
        'idNumber': '001099012345',
        'hasIdentityPhoto': true,
      });
    });

    Future<void> openGroup(WidgetTester tester, LookupApi api) async {
      tall(tester);
      final race = await repository.event('e1');
      await tester.pumpWidget(
        MaterialApp(
          home: GroupRegistrationScreen(
            race: race,
            user: runner,
            repository: repository,
            api: api,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> saveDraft({List<Json>? members}) =>
        const RegistrationDraftStore('u1', 'group_e1').save({
          'counts': {'d1': 2},
          'includeSelf': true,
          'selfDistanceId': 'd1',
          'members':
              members ??
              [
                {'distanceId': 'd1', 'isSelf': true},
                {'distanceId': 'd1', 'isSelf': false, ...health},
              ],
        });

    testWidgets('leader and member are filled from their own profiles', (
      tester,
    ) async {
      final api = LookupApi({'binh@example.com': member});
      await saveDraft();
      await openGroup(tester, api);

      // Trưởng nhóm: điền theo hồ sơ, số giấy tờ khóa theo hồ sơ.
      await press(tester, key('group-member-0'));
      expect(text(tester, 'fullName'), 'Nguyễn Văn An');
      expect(text(tester, 'idNumber'), '001099012345');
      expect(find.textContaining('Muốn đổi, hãy cập nhật'), findsOneWidget);
      expect(
        tester.getTopLeft(key('field-fullName')).dy,
        lessThan(tester.getTopLeft(key('field-email')).dy),
      );
      for (final (label, value) in [
        ('Nhóm máu *', 'O+'),
        ('Mối quan hệ *', 'Ba/Mẹ'),
      ]) {
        await press(tester, find.text(label));
        await press(tester, find.text(value).last);
      }
      await press(tester, key('medical-none'));
      await tester.enterText(key('field-medication'), 'Không có');
      await tester.enterText(key('field-emergencyName'), 'Nguyen Van B');
      await tester.enterText(key('field-emergencyPhone'), '0912345678');
      await pledgeAndSave(tester);
      expect(api.checked, ['001099012345']);
      expect(find.text('Nguyễn Văn An'), findsOneWidget);

      await press(tester, key('group-member-1'));
      await enterEmail(tester, 'binh@example.com');
      await pledgeAndSave(tester);
      expect(find.text('Trần Thị Bình'), findsOneWidget);
      // Số bị che thì app không tự kiểm được, bước tra email đã kiểm.
      expect(api.checked, ['001099012345']);
      expect(find.byIcon(Icons.check_circle), findsNWidgets(2));

      await press(tester, key('group-terms'));
      await tester.tap(key('group-next'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(PaymentScreen), findsOneWidget);
      final sent = api.created!;
      expect(sent, hasLength(2));
      expect(sent.expand((m) => m.keys).where((k) => k.startsWith('_')), []);
      expect(sent.expand((m) => m.keys), isNot(contains('liabilityAccepted')));
      expect(sent.first['fullName'], 'Nguyễn Văn An');
      expect(sent.first['idNumber'], '001099012345');
      expect(sent.last['email'], 'binh@example.com');
      expect(sent.last['isSelf'], isFalse);
      expect(
        [
          for (final field in ['fullName', 'phone', 'gender', 'idNumber'])
            sent.last[field],
        ],
        ['', '', '', ''],
      );
      expect(sent.last['dateOfBirth'], isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a leader with a thin profile sees what is missing first', (
      tester,
    ) async {
      repository.profileData.addAll({'idNumber': '', 'phone': ''});
      final api = LookupApi({});
      await openGroup(tester, api);
      expect(find.text('Hoàn thiện hồ sơ để đăng ký nhóm'), findsOneWidget);
      expect(
        find.text(
          'Trưởng nhóm cần có hồ sơ đầy đủ, kể cả khi không tham gia chạy. Hồ sơ của bạn còn thiếu:',
        ),
        findsOneWidget,
      );
      expect(find.text('• Số điện thoại'), findsOneWidget);
      expect(find.text('• Số CCCD hoặc hộ chiếu'), findsOneWidget);
      expect(find.text('• Ảnh CCCD hoặc hộ chiếu'), findsNothing);
      expect(key('group-next'), findsNothing);
      expect(find.byTooltip('Thêm Half Marathon'), findsNothing);

      await press(
        tester,
        find.widgetWithText(FilledButton, 'Hoàn thiện hồ sơ'),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Số điện thoại'),
        '0901234567',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Số CCCD hoặc hộ chiếu'),
        '001099012345',
      );
      await press(tester, find.widgetWithText(FilledButton, 'Lưu hồ sơ'));
      expect(find.byType(RunnerProfileScreen), findsNothing);
      expect(key('group-next'), findsOneWidget);
      expect(find.byTooltip('Thêm Half Marathon'), findsOneWidget);
    });

    testWidgets('an order waiting for payment does not need the profile', (
      tester,
    ) async {
      repository.profileData['hasIdentityPhoto'] = false;
      await const RegistrationDraftStore(
        'u1',
        'group_e1',
      ).save({'groupId': 'g1'});
      await openGroup(tester, LookupApi({}));
      expect(find.text('Đơn nhóm đã tạo'), findsOneWidget);
      expect(find.text('Xem đơn & thanh toán nhóm'), findsOneWidget);
      expect(find.text('Hoàn thiện hồ sơ để đăng ký nhóm'), findsNothing);
    });

    testWidgets('a refused order is explained where the runner can see it', (
      tester,
    ) async {
      // Số giấy tờ bị che nên chỉ máy chủ thấy hai người trùng số.
      final api = LookupApi(
        {},
      )..createFailure = AppException('Người 1 và người 2 trùng số CCCD.', 400);
      await saveDraft(
        members: [
          {
            'distanceId': 'd1',
            'isSelf': true,
            ...health,
            ...personal,
            'fullName': 'Nguyễn Văn An',
            'email': 'an@example.com',
            'idNumber': '001099012345',
            '_checked': true,
          },
          {
            'distanceId': 'd1',
            'isSelf': false,
            ...health,
            ...personal,
            'fullName': '',
            'email': 'binh@example.com',
            'idNumber': '',
            '_locked': {
              'fullName': 'Trần Thị Bình',
              'idNumber': '00xxxxxx23xx',
            },
            '_checked': true,
          },
        ],
      );
      await openGroup(tester, api);
      tester.view.physicalSize = const Size(390, 700);
      await tester.pumpAndSettle();
      expect(find.text('Trần Thị Bình'), findsOneWidget);
      await tester.scrollUntilVisible(
        key('group-terms'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await press(tester, key('group-terms'));
      await press(tester, key('group-next'));
      expect(api.created, hasLength(2));
      expect(
        find.text('Người 1 và người 2 trùng số CCCD.').hitTestable(),
        findsOneWidget,
      );
      // Lỗi rõ ràng từ máy chủ: sửa xong gửi lại được ngay.
      api.created = null;
      await press(tester, key('group-next'));
      expect(api.created, hasLength(2));
    });

    testWidgets('server refusal for the leader profile shows the list', (
      tester,
    ) async {
      final api = LookupApi({})
        ..createFailure = AppException(
          'Hồ sơ của bạn còn thiếu: ảnh CCCD hoặc hộ chiếu.',
          400,
          'PROFILE_INCOMPLETE',
        );
      await saveDraft(
        members: [
          for (final (i, email) in [
            'an@example.com',
            'moi@example.com',
          ].indexed)
            {
              'distanceId': 'd1',
              'isSelf': i == 0,
              ...health,
              ...personal,
              'fullName': 'Người $i',
              'email': email,
              'idNumber': '00109901234$i',
              '_checked': true,
            },
        ],
      );
      await openGroup(tester, api);
      repository.profileData['hasIdentityPhoto'] = false;
      await press(tester, key('group-terms'));
      await press(tester, key('group-next'));
      expect(find.text('Hoàn thiện hồ sơ để đăng ký nhóm'), findsOneWidget);
      expect(find.text('• Ảnh CCCD hoặc hộ chiếu'), findsOneWidget);
      expect(key('group-next'), findsNothing);
    });
  });
}
