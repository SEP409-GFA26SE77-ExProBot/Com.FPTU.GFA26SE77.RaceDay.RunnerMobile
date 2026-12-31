import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:runner_mobile/core/errors/app_exceptions.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';
import 'package:runner_mobile/features/runner/domain/identity_photo.dart';
import 'package:runner_mobile/features/runner/domain/profile_completeness.dart';
import 'package:runner_mobile/features/runner/presentation/screens/runner_profile_screen.dart';
import 'support/identity_fakes.dart';

const user = UserEntity(
  id: 'u1',
  username: 'runner',
  role: 'Runner',
  token: 'test',
);
const consent = Key('identity-consent');

/// Màn hình cao để cả form nằm trong khung nhìn.
void tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(700, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> openProfile(
  WidgetTester tester,
  ProfileRepository repository,
  PhotoApi api, {
  PhotoPicker? picker,
}) async {
  tall(tester);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: RunnerProfileScreen(
          user: user,
          repository: repository,
          activityApi: api,
          imagePicker: picker ?? PhotoPicker(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

String fieldText(WidgetTester tester, String label) => tester
    .widget<TextFormField>(find.widgetWithText(TextFormField, label))
    .controller!
    .text;

Future<void> save(WidgetTester tester) =>
    press(tester, find.widgetWithText(FilledButton, 'Lưu hồ sơ'));

void main() {
  test(
    'photo upload sends the document type, consent and bearer token',
    () async {
      final requests = <http.Request>[];
      final api = RunnerActivityApi(
        token: 'runner-token',
        client: ApiClient(
          client: MockClient((request) async {
            requests.add(request);
            if (request.method == 'GET') {
              return http.Response.bytes(
                identityPhotoBytes,
                200,
                headers: {'content-type': 'image/jpeg'},
              );
            }
            return http.Response(
              jsonEncode({'documentType': 'passport', 'fields': null}),
              200,
            );
          }),
        ),
      );
      final result = await api.uploadIdentityPhoto(
        identityPhotoBytes,
        documentType: 'passport',
        isGuardianDocument: true,
      );
      expect(result['documentType'], 'passport');
      final upload = requests.single;
      expect(upload.method, 'POST');
      expect(upload.url.path, '/api/v1/iam/me/identity-photo');
      expect(upload.headers['Authorization'], 'Bearer runner-token');
      final body = latin1.decode(upload.bodyBytes).replaceAll('\r\n', '\n');
      for (final (field, value) in [
        ('documentType', 'passport'),
        ('isGuardianDocument', 'true'),
        ('consent', 'true'),
      ]) {
        expect(body, contains('name="$field"\n\n$value\n'));
      }
      expect(body, contains('name="file"'));

      expect(await api.identityPhoto(), identityPhotoBytes);
      expect(requests.last.url.path, '/api/v1/iam/me/identity-photo');
      expect(requests.last.headers['Authorization'], 'Bearer runner-token');
    },
  );

  test('API errors keep the server code beside the message', () async {
    for (final (body, code) in [
      (
        {
          'error': 'Hồ sơ của bạn còn thiếu: ngày sinh.',
          'code': 'PROFILE_INCOMPLETE',
        },
        'PROFILE_INCOMPLETE',
      ),
      ({'error': 'Cự ly đã hết suất.'}, null),
    ]) {
      final api = RunnerActivityApi(
        token: 'test',
        client: ApiClient(
          client: MockClient(
            (_) async =>
                http.Response.bytes(utf8.encode(jsonEncode(body)), 400),
          ),
        ),
      );
      try {
        await api.post('event/e1/register', {});
        fail('must throw');
      } on AppException catch (e) {
        expect(e.message, body['error']);
        expect(e.statusCode, 400);
        expect(e.code, code);
        expect(isProfileIncomplete(e), code != null);
      }
    }
    expect(isProfileIncomplete(NetworkException()), isFalse);
    expect(isProfileIncomplete(Exception('PROFILE_INCOMPLETE')), isFalse);
  });

  test('missing profile fields are named in Vietnamese', () {
    expect(missingProfileLabels({}), isEmpty);
    expect(missingProfileLabels({'missingProfileFields': []}), isEmpty);
    expect(
      missingProfileLabels({
        'missingProfileFields': [
          'fullName',
          'phone',
          'dateOfBirth',
          'gender',
          'idNumber',
          'identityPhoto',
        ],
      }),
      [
        'Họ tên',
        'Số điện thoại',
        'Ngày sinh',
        'Giới tính',
        'Số CCCD hoặc hộ chiếu',
        'Ảnh CCCD hoặc hộ chiếu',
      ],
    );
  });

  test('only CCCD and passport numbers are accepted, never CMND', () {
    for (final (id, type, valid) in [
      ('001099012345', null, true),
      ('B1234567', null, true),
      ('b1234567', null, true),
      ('123456789', null, false), // CMND 9 số
      ('12345678', null, false),
      ('0010990123456', null, false),
      ('001099012345', 'cccd', true),
      ('B1234567', 'cccd', false),
      ('123456789', 'cccd', false),
      ('B1234567', 'passport', true),
      ('123456789', 'passport', true), // hộ chiếu nước ngoài chỉ có số
      ('001099012345', 'passport', false),
      ('B12', 'passport', false),
      ('', null, true), // ô trống đã có luật «bắt buộc» riêng
    ]) {
      expect(
        identityNumberProblem(id, type),
        valid ? isNull : isNotNull,
        reason: '$id / $type',
      );
    }
    expect(identityNumberProblem('123456789'), contains('Không nhận CMND'));
  });

  test('a guardian document is only for children under 14', () {
    final today = DateTime(2026, 12, 31);
    expect(canUseGuardianDocument(null, today: today), isFalse);
    expect(canUseGuardianDocument(DateTime(2013, 1, 1), today: today), isTrue);
    expect(
      canUseGuardianDocument(DateTime(2012, 12, 31), today: today),
      isFalse,
    );
    expect(
      canUseGuardianDocument(DateTime(1999, 3, 12), today: today),
      isFalse,
    );
  });

  test('card data fills empty fields, corrects wrong ones, keeps the rest', () {
    const card = {
      'fullName': 'Nguyễn Văn An',
      'idNumber': '001099012345',
      'dateOfBirth': '1999-03-12',
      'gender': 1,
    };
    final empty = applyCardFields({
      'fullName': '',
      'idNumber': ' ',
      'dateOfBirth': '',
      'gender': '',
    }, card);
    expect(empty.values, {
      'fullName': 'Nguyễn Văn An',
      'idNumber': '001099012345',
      'dateOfBirth': '1999-03-12',
      'gender': 'Male',
    });
    expect(empty.corrected, isEmpty);

    final wrong = applyCardFields({
      'fullName': 'Nguyen Van An',
      'idNumber': '001099012345',
      'dateOfBirth': '1998-03-12',
      'gender': 'Female',
    }, card);
    expect(wrong.values.keys, {'fullName', 'dateOfBirth', 'gender'});
    expect(wrong.corrected, {'fullName', 'dateOfBirth', 'gender'});

    // Chỉ khác chữ hoa, chữ thường hoặc khoảng trắng thì giữ cách viết của VĐV.
    final same = applyCardFields({
      'fullName': 'NGUYỄN  VĂN AN',
      'idNumber': '001099012345',
      'dateOfBirth': '1999-03-12',
      'gender': 'Male',
    }, card);
    expect(same.values, isEmpty);
    expect(same.corrected, isEmpty);

    // Thẻ thiếu mục nào thì không đụng tới ô đó.
    final partial = applyCardFields(
      {
        'fullName': 'Runner Test',
        'idNumber': '',
        'dateOfBirth': '2000-01-01',
        'gender': 'Female',
      },
      {'idNumber': '001099012345'},
    );
    expect(partial.values, {'idNumber': '001099012345'});
    expect(partial.corrected, isEmpty);
  });

  testWidgets(
    'a readable QR fills and corrects the form, saved only by the runner',
    (tester) async {
      final repository = ProfileRepository();
      final picker = PhotoPicker();
      final api = PhotoApi(repository)
        ..card = {
          'fullName': 'Nguyễn Văn An',
          'idNumber': '001099012345',
          'dateOfBirth': '1999-03-12',
          'gender': 1,
        };
      await openProfile(tester, repository, api, picker: picker);
      expect(
        find.text(
          'Hồ sơ chưa đủ để đăng ký giải. Còn thiếu: ngày sinh, số CCCD hoặc hộ chiếu, ảnh CCCD hoặc hộ chiếu.',
        ),
        findsOneWidget,
      );
      await press(tester, find.byKey(consent));
      await press(tester, find.text('Chụp ảnh'));

      expect(picker.sources, [ImageSource.camera]);
      expect(api.uploads, [('cccd', false)]);
      expect(fieldText(tester, 'Họ và tên'), 'Nguyễn Văn An');
      expect(fieldText(tester, 'Số CCCD hoặc hộ chiếu'), '001099012345');
      expect(find.text('12/03/1999'), findsOneWidget);
      // Chỉ họ tên từng có giá trị khác nên chỉ ô đó ghi là đã sửa.
      expect(find.text('Đã sửa theo CCCD'), findsOneWidget);
      expect(find.textContaining('Kiểm tra lại rồi bấm'), findsOneWidget);
      expect(find.text('Xem ảnh'), findsOneWidget);
      expect(repository.saves, 0);
      expect(repository.profileData['fullName'], 'Runner Test');

      await save(tester);
      expect(repository.saves, 1);
      expect(repository.profileData['fullName'], 'Nguyễn Văn An');
      expect(repository.profileData['idNumber'], '001099012345');
      expect(repository.profileData['dateOfBirth'], '1999-03-12');
      expect(find.text('Đã sửa theo CCCD'), findsNothing);
      expect(find.textContaining('Hồ sơ chưa đủ'), findsNothing);
      expect(find.text('6/6'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a photo without a readable QR is kept with no QR message', (
    tester,
  ) async {
    final repository = ProfileRepository();
    final api = PhotoApi(repository);
    await openProfile(tester, repository, api);
    await press(tester, find.byKey(consent));
    await press(tester, find.text('Chọn ảnh'));
    expect(api.uploads, hasLength(1));
    expect(
      find.text('Đã lưu ảnh. Nhập đủ thông tin bên dưới rồi bấm «Lưu hồ sơ».'),
      findsOneWidget,
    );
    expect(find.textContaining(RegExp('QR|nhận diện')), findsNothing);
    expect(fieldText(tester, 'Họ và tên'), 'Runner Test');
    expect(find.text('Đã sửa theo CCCD'), findsNothing);
    expect(find.textContaining('Ảnh CCCD, tải lên'), findsOneWidget);
  });

  testWidgets('nothing leaves the phone before the consent box is ticked', (
    tester,
  ) async {
    final repository = ProfileRepository();
    final picker = PhotoPicker();
    final api = PhotoApi(repository);
    await openProfile(tester, repository, api, picker: picker);
    await press(tester, find.text('Chụp ảnh'));
    expect(
      find.text('Bạn cần tích ô đồng ý trước khi tải ảnh.'),
      findsOneWidget,
    );
    expect(picker.sources, isEmpty);
    expect(api.uploads, isEmpty);

    await press(tester, find.byKey(consent));
    expect(find.text('Bạn cần tích ô đồng ý trước khi tải ảnh.'), findsNothing);
    // Đóng máy ảnh mà không chụp thì không gửi gì.
    picker.cancelled = true;
    await press(tester, find.text('Chụp ảnh'));
    expect(picker.sources, hasLength(1));
    expect(api.uploads, isEmpty);
    expect(find.text('Đang tải ảnh…'), findsNothing);
  });

  testWidgets('a refused photo is explained and the saved photo stays', (
    tester,
  ) async {
    final repository = ProfileRepository();
    repository.profileData.addAll({
      'hasIdentityPhoto': true,
      'identityDocumentType': 'passport',
      'identityPhotoUploadedAt': '2026-12-30T02:00:00Z',
    });
    final api = PhotoApi(repository)
      ..failure = AppException('Chỉ nhận ảnh JPEG hoặc PNG.', 400);
    await openProfile(tester, repository, api);
    expect(find.text('Chụp ảnh'), findsNothing);
    await press(tester, find.text('Thay ảnh'));
    // Mở sẵn đúng loại giấy tờ đang lưu.
    expect(find.text('Hộ chiếu'), findsOneWidget);
    await press(tester, find.byKey(consent));
    await press(tester, find.text('Chọn ảnh'));
    expect(api.uploads, [('passport', false)]);
    expect(find.text('Chỉ nhận ảnh JPEG hoặc PNG.'), findsOneWidget);
    expect(find.textContaining('Ảnh hộ chiếu, tải lên'), findsOneWidget);

    api.failure = NetworkException();
    await press(tester, find.text('Chọn ảnh'));
    expect(
      find.text('Chưa tải được ảnh vì mất kết nối. Vui lòng thử lại.'),
      findsOneWidget,
    );

    await press(tester, find.text('Hủy'));
    expect(find.text('Chụp ảnh'), findsNothing);
    expect(find.textContaining('Ảnh hộ chiếu, tải lên'), findsOneWidget);
  });

  testWidgets('the profile cannot be saved while a photo is uploading', (
    tester,
  ) async {
    final repository = ProfileRepository();
    final api = PhotoApi(repository)..gate = Completer<void>();
    await openProfile(tester, repository, api);
    await press(tester, find.byKey(consent));
    await tester.tap(find.text('Chụp ảnh'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Đang tải ảnh…'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Lưu hồ sơ'))
          .onPressed,
      isNull,
    );
    api.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Đang tải ảnh…'), findsNothing);
    expect(find.text('Xem ảnh'), findsOneWidget);
  });

  testWidgets('a photo survives Android closing the app during the capture', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      final repository = ProfileRepository();
      final picker = PhotoPicker()..lost = XFile.fromData(identityPhotoBytes);
      final api = PhotoApi(repository);
      await openProfile(tester, repository, api, picker: picker);
      expect(find.textContaining('Ảnh bạn vừa chụp vẫn còn'), findsOneWidget);
      await press(tester, find.text('Tải ảnh vừa chụp'));
      expect(api.uploads, isEmpty);
      await press(tester, find.byKey(consent));
      await press(tester, find.text('Tải ảnh vừa chụp'));
      expect(api.uploads, hasLength(1));
      expect(picker.sources, isEmpty);
      expect(find.text('Tải ảnh vừa chụp'), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('children under 14 can use a guardian document', (tester) async {
    final repository = ProfileRepository();
    final now = DateTime.now();
    repository.profileData['dateOfBirth'] = '${now.year - 10}-01-01';
    final api = PhotoApi(repository);
    await openProfile(tester, repository, api);
    await press(tester, find.text('Dùng giấy tờ của người giám hộ'));
    expect(
      find.textContaining('Người giám hộ đã đồng ý cho tải ảnh này.'),
      findsOneWidget,
    );
    await press(tester, find.byKey(consent));
    await press(tester, find.text('Chụp ảnh'));
    expect(api.uploads, [('cccd', true)]);
    expect(
      find.textContaining('Ảnh CCCD của người giám hộ, tải lên'),
      findsOneWidget,
    );
  });

  testWidgets('a runner aged 14 or more replaces a guardian document', (
    tester,
  ) async {
    final repository = ProfileRepository();
    repository.profileData.addAll({
      'dateOfBirth': '1999-03-12',
      'hasIdentityPhoto': true,
      'identityDocumentType': 'cccd',
      'isGuardianDocument': true,
    });
    await openProfile(tester, repository, PhotoApi(repository));
    expect(
      find.text('Bạn đã đủ 14 tuổi, hãy thay bằng ảnh giấy tờ của chính mình.'),
      findsOneWidget,
    );
    await press(tester, find.text('Thay ảnh'));
    expect(find.text('Dùng giấy tờ của người giám hộ'), findsNothing);
  });

  testWidgets('the runner can open the saved photo, and a failure is told', (
    tester,
  ) async {
    final repository = ProfileRepository();
    repository.profileData.addAll({
      'hasIdentityPhoto': true,
      'identityDocumentType': 'cccd',
    });
    final api = PhotoApi(repository);
    await openProfile(tester, repository, api);
    await tester.tap(find.text('Xem ảnh'));
    await tester.pumpAndSettle();
    expect(find.text('Ảnh CCCD'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await press(tester, find.text('Đóng'));
    expect(find.byType(InteractiveViewer), findsNothing);

    api.failure = NetworkException();
    await press(tester, find.text('Xem ảnh'));
    expect(
      find.text('Không tải được ảnh. Hãy đóng rồi thử lại.'),
      findsOneWidget,
    );
    await press(tester, find.text('Đóng'));
    expect(api.views, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new CMND number is refused, an old one only gets a hint', (
    tester,
  ) async {
    final repository = ProfileRepository();
    repository.profileData['idNumber'] = '123456789';
    await openProfile(tester, repository, PhotoApi(repository));
    expect(find.textContaining('Không nhận CMND'), findsOneWidget);
    // Số cũ không đổi thì vẫn lưu được các ô khác.
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Họ và tên'),
      'Tên mới',
    );
    await save(tester);
    expect(repository.saves, 1);

    final id = find.widgetWithText(TextFormField, 'Số CCCD hoặc hộ chiếu');
    await tester.enterText(id, '987654321');
    await save(tester);
    expect(repository.saves, 1);
    expect(find.textContaining('Không nhận CMND'), findsOneWidget);
    await tester.enterText(id, 'B1234567');
    await save(tester);
    expect(repository.saves, 2);
    expect(repository.profileData['idNumber'], 'B1234567');
  });

  testWidgets('returns to the blocked page only once the profile is complete', (
    tester,
  ) async {
    tall(tester);
    final repository = ProfileRepository();
    final api = PhotoApi(repository)
      ..card = {
        'fullName': 'Nguyễn Văn An',
        'idNumber': '001099012345',
        'dateOfBirth': '1999-03-12',
        'gender': 1,
      };
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  body: RunnerProfileScreen(
                    user: user,
                    repository: repository,
                    activityApi: api,
                    imagePicker: PhotoPicker(),
                    returnWhenComplete: true,
                  ),
                ),
              ),
            ),
            child: const Text('Start'),
          ),
        ),
      ),
    );
    await press(tester, find.text('Start'));
    await save(tester);
    expect(find.byType(RunnerProfileScreen), findsOneWidget);
    expect(find.text('Đã lưu hồ sơ runner.'), findsOneWidget);

    await press(tester, find.byKey(consent));
    await press(tester, find.text('Chụp ảnh'));
    expect(find.byType(RunnerProfileScreen), findsOneWidget);
    await save(tester);
    expect(find.byType(RunnerProfileScreen), findsNothing);
    expect(repository.missing, isEmpty);
  });
}
