import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/domain/complaint_categories.dart';
import 'package:runner_mobile/features/runner/presentation/screens/complaints_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/photos_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/runner_profile_screen.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';

import 'support/fake_runner_repository.dart';

http.Response response(Object data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

RunnerActivityApi api(http.Response Function(http.Request) handler) =>
    RunnerActivityApi(
      token: 'token',
      client: ApiClient(
        client: MockClient((request) async => handler(request)),
      ),
    );

Future<void> tap(WidgetTester tester, String label) async {
  final button = find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
  );
  final finder = button.evaluate().isEmpty
      ? find.text(label).last
      : button.first;
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.text(label),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> fill(WidgetTester tester, String label, String text) async {
  final finder = find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.enterText(finder, text);
  await tester.pumpAndSettle();
}

void main() {
  setUp(
    () => dotenv.loadFromString(envString: 'API_URL=https://api.example.com'),
  );

  testWidgets(
    'profile preserves calendar birthday, numeric gender strings and formatted phone',
    (tester) async {
      final repository = FakeRunnerRepository();
      repository.profileData.addAll({
        'fullName': 'An',
        'phone': '090 123 4567',
        'gender': ' 2 ',
        'dateOfBirth': '2000-01-02T23:00:00-07:00',
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RunnerProfileScreen(
              user: const UserEntity(
                username: 'runner',
                role: 'Runner',
                token: 'test',
              ),
              repository: repository,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Mục ảnh giấy tờ nằm trên cùng nên phải cuộn xuống phần thông tin.
      await tester.scrollUntilVisible(
        find.text('02/01/2000'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('02/01/2000'), findsOneWidget);
      expect(
        tester
            .widget<DropdownButtonFormField<int>>(
              find.byType(DropdownButtonFormField<int>),
            )
            .initialValue,
        2,
      );
      await fill(tester, 'Họ và tên', 'A');
      await tap(tester, 'Lưu hồ sơ');
      expect(repository.profileData['gender'], 2);
      expect(repository.profileData['dateOfBirth'], '2000-01-02');
      expect(repository.profileData['fullName'], 'A');
    },
  );
  test('registration displays current UserWeb distance and price fields', () {
    final registration = Registration({
      'distanceName': 'Half Marathon',
      'distanceKm': 21.1,
      'distancePrice': 250000,
    });
    expect(registration.distanceLabel, 'Half Marathon · 21.1 km');
    expect(registration.price, 250000);
    expect(Registration({...registration.data, 'price': 0}).price, 0);
    expect(Registration({'distanceKm': 5}).distanceLabel, '5 km');
    expect(Registration({'distanceName': '10 km'}).distanceLabel, '10 km');
    expect(
      Registration({
        ...registration.data,
        'distanceLabel': 'Legacy',
      }).distanceLabel,
      'Legacy',
    );
    expect(Registration({}).price, isNull);
  });

  test('photo search supports normalized group BIBs like UserWeb', () async {
    final service = api((request) {
      expect(request.url.queryParameters['bibs'], 'A01,B02');
      expect(request.url.queryParameters.containsKey('bib'), isFalse);
      return response({'items': [], 'total': 0});
    });
    await service.photos('e1', ' a01, b02; a01 ');
  });

  test(
    'photo search rejects more than 25 BIBs before calling the API',
    () async {
      var calls = 0;
      final service = api((_) {
        calls++;
        return response({});
      });
      await expectLater(
        service.photos('e1', List.generate(26, (i) => '$i').join(',')),
        throwsArgumentError,
      );
      expect(calls, 0);
    },
  );

  test('complaint categories exclude system-created photo copies', () {
    expect(complaintCategories.containsKey('photo'), isFalse);
    expect(complaintCategoryLabel('photo'), 'Ảnh sự kiện');
    expect(complaintCategoryLabel(null), 'Khác');
  });

  testWidgets(
    'complaint requires a category and sends it with the selected distance',
    (tester) async {
      var posts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: CreateComplaintScreen(
            api: api((request) {
              posts++;
              final body = jsonDecode(request.body) as Map;
              expect(body['eventId'], 'e1');
              expect(body['distanceId'], 'd1');
              expect(body['category'], 'result-time');
              expect(body['evidenceLinks'], ['https://example.com/evidence']);
              expect(body['title'], 'Sai kết quả');
              return response({'message': 'Chưa gửi được'}, 503);
            }),
            repository: FakeRunnerRepository()..status = 'confirmed',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await fill(tester, 'Tiêu đề', ' Sai kết quả ');
      await fill(tester, 'Nội dung', 'Kiểm tra thời gian về đích giúp tôi.');
      await fill(
        tester,
        'Bằng chứng (1–5 liên kết)',
        'https://example.com/evidence',
      );
      await tap(tester, 'Gửi khiếu nại');
      expect(posts, 0);
      final category = find.byKey(const Key('complaint-category'));
      await tester.ensureVisible(category);
      await tester.pumpAndSettle();
      expect(find.text('Vui lòng chọn danh mục khiếu nại.'), findsOneWidget);
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tap(tester, 'Sai thời gian thi đấu');
      await tap(tester, 'Gửi khiếu nại');
      expect(posts, 1);
      expect(find.text('Chưa gửi được'), findsOneWidget);
      await tap(tester, 'Gửi khiếu nại');
      expect(posts, 2);
    },
  );

  testWidgets('unconfirmed registrations cannot create a complaint', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CreateComplaintScreen(
          api: api((_) => response({})),
          repository: FakeRunnerRepository()..status = 'pending_payment',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNothing);
    expect(
      find.textContaining('được xác nhận hoặc đã hoàn thành'),
      findsOneWidget,
    );
  });

  testWidgets(
    'photo removal sends the removal kind and preserves notes on failure',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var posts = 0;
      final service = api((request) {
        if (request.method == 'POST') {
          posts++;
          final body = jsonDecode(request.body) as Map;
          expect(body['kind'], 'removal');
          expect(body['reason'], contains('riêng tư'));
          expect(body['reason'], contains('Gỡ giúp tôi'));
          return response({'message': 'Chưa gửi được'}, 503);
        }
        return response({'id': 'p1', 'url': '', 'tags': []});
      });
      await tester.pumpWidget(
        MaterialApp(
          home: PhotoDetailScreen(api: service, photoId: 'p1'),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Báo sai');
      await tap(tester, 'BIB trên ảnh không phải của tôi');
      await tap(tester, 'Yêu cầu gỡ ảnh (lý do riêng tư)');
      await tester.enterText(find.byType(TextFormField), 'Gỡ giúp tôi');
      await tap(tester, 'Gửi yêu cầu gỡ ảnh');
      expect(posts, 1);
      expect(find.text('Chưa gửi được'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        'Gỡ giúp tôi',
      );
      await tap(tester, 'Gửi yêu cầu gỡ ảnh');
      expect(posts, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
