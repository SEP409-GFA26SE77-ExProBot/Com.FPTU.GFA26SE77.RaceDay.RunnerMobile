import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';
import 'package:runner_mobile/features/runner/data/runner_mappers.dart';
import 'package:runner_mobile/features/runner/domain/race_progress.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/presentation/screens/event_reports_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/race_kit_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registration_detail_screen.dart';
import 'package:runner_mobile/features/runner/presentation/widgets/event_runner_info.dart';
import 'package:runner_mobile/features/runner/presentation/widgets/prize_award_panel.dart';
import 'package:runner_mobile/features/runner/presentation/widgets/registration_progress_panel.dart';
import 'package:runner_mobile/features/runner/presentation/widgets/runner_terms_links.dart';
import 'support/fake_runner_repository.dart';

http.Response response(Object? data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
RunnerActivityApi service(
  FutureOr<http.Response> Function(http.Request) handler,
) => RunnerActivityApi(
  token: 'test-token',
  client: ApiClient(client: MockClient((r) async => handler(r))),
);
Future<void> show(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(home: child));
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, String text) async {
  final finder = find
      .ancestor(
        of: find.text(text),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      )
      .last;
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.text(text),
      300,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(find.text(text).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

Finder field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);
Future<void> fill(WidgetTester tester, String label, String text) async {
  await tester.ensureVisible(field(label));
  await tester.enterText(field(label), text);
  await tester.pump();
}

class ImagePicker extends FilePickerPlatform {
  Uint8List? bytes;
  String? name;
  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    name = fileName;
    this.bytes = bytes;
    return Uri.parse('content://test/qr');
  }
}

void main() {
  setUp(
    () => dotenv.loadFromString(envString: 'API_URL=https://api.example.test'),
  );

  test(
    'day progress supports timeline, publication and server kit capability',
    () {
      Registration reg(Json patch) => Registration({
        ...FakeRunnerRepository().reg.data,
        'status': 'confirmed',
        ...patch,
      });
      final running = reg({
        'raceStatus': 'running',
        'timeline': [
          {'step': 'Confirmed', 'occurredAtUtc': '2026-12-01T01:00:00Z'},
          {'step': 'StartChip', 'occurredAtUtc': '2026-12-14T01:00:00Z'},
        ],
      });
      expect(raceProgress(running).take(3).every((step) => step.done), isTrue);
      expect(raceProgress(running)[2].at, '2026-12-14T01:00:00Z');
      expect(raceProgress(running).last.done, isFalse);
      expect(
        raceProgress(
          reg({'raceStatus': 'finished', 'resultsPublished': true}),
        ).last.done,
        isTrue,
      );
      expect(
        canReportKitNotReceived(reg({'kitCollectedAtUtc': 'now'})),
        isTrue,
      );
      expect(
        canReportKitNotReceived(
          reg({'kitCollectedAtUtc': 'now', 'canReportKitNotReceived': false}),
        ),
        isFalse,
      );
      for (final status in ['running', 'dns', 'dnf', 'dq']) {
        expect(
          canReportKitNotReceived(
            reg({'raceStatus': status, 'kitCollectedAtUtc': 'now'}),
          ),
          isFalse,
        );
      }
      expect(
        canReportKitNotReceived(
          reg({
            'kitCollectedAtUtc': 'now',
            'kitNotReceivedReportedAtUtc': 'now',
          }),
        ),
        isFalse,
      );
    },
  );

  test(
    'runner APIs use existing backend routes, authorization and prize DTOs',
    () async {
      final requests = <http.Request>[];
      final api = service((r) {
        requests.add(r);
        if (r.url.path.endsWith('/banks')) return response([]);
        return response({'reportedAtUtc': 'now', 'status': 'received'});
      });
      await api.apparel('e1');
      await api.eventReports('e1');
      await api.createEventReport('e1', {
        'category': 'safety',
        'title': 'Test',
        'content': 'Issue',
        'evidenceLinks': [],
      });
      await api.reportKitNotReceived('r1', ' Thiếu áo ');
      await api.prizeBanks();
      await api.verifyPrizeBank('970436', '001234567');
      await api.submitPrizeBank('r1', {
        'bankName': 'VCB',
        'accountNumber': '001234567',
        'accountHolder': 'RUNNER',
      });
      const evidence =
          '/api/v1/event/prize-evidence/11111111-1111-1111-1111-111111111111';
      await api.confirmPrizeReceived('r1', [evidence]);
      await api.reportPrizeNotReceived('r1', ' Chưa có tiền ', []);
      expect(requests.map((r) => '${r.method} ${r.url.path}'), [
        'GET /api/v1/event/e1/apparel',
        'GET /api/v1/event/e1/reports/mine',
        'POST /api/v1/event/e1/reports',
        'POST /api/v1/event/registrations/r1/kit-not-received',
        'GET /api/v1/finance/organizer/banks',
        'POST /api/v1/finance/organizer/bank-account/verify',
        'PUT /api/v1/event/registrations/r1/prize/bank-account',
        'POST /api/v1/event/registrations/r1/prize/received',
        'POST /api/v1/event/registrations/r1/prize/not-received',
      ]);
      expect(
        requests.every(
          (r) => r.headers['Authorization'] == 'Bearer test-token',
        ),
        isTrue,
      );
      expect(jsonDecode(requests[3].body)['note'], 'Thiếu áo');
      expect(jsonDecode(requests[6].body)['accountNumber'], '001234567');
      expect(jsonDecode(requests[7].body)['evidenceLinks'], [evidence]);
      expect(jsonDecode(requests.last.body)['evidenceLinks'], isEmpty);
    },
  );

  testWidgets(
    'event info preserves API content and groups prizes by distance and gender on phone',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final race = raceDetailFromJson({
        'id': 'e1',
        'name': 'Test',
        'rules': {
          'kitPickup': 'Quảng trường, 5 giờ',
          'cutOff': '3 giờ',
          'schedule': [
            {'time': '06:00', 'activity': 'Xuất phát'},
          ],
          'items': ['Đeo BIB đúng quy định'],
          'guidelines': ['Đến trước 30 phút'],
          'penalties': ['Đi tắt sẽ bị loại'],
        },
        'distances': [
          {'id': 'd1', 'name': '5K', 'distanceKm': 5, 'basePrice': 100000},
        ],
        'prizes': [
          {
            'distanceId': 'd1',
            'gender': 'female',
            'rank': 1,
            'title': 'Nữ vô địch',
            'amount': 0,
            'reward': 'Cúp',
          },
          {
            'distanceId': 'd1',
            'gender': 'male',
            'rank': 1,
            'title': 'Nam vô địch',
            'amount': 500000,
          },
        ],
      });
      await show(
        tester,
        Scaffold(
          body: SingleChildScrollView(child: EventRunnerInfo(race: race)),
        ),
      );
      expect(find.text('Quảng trường, 5 giờ'), findsOneWidget);
      expect(find.text('Xuất phát'), findsOneWidget);
      expect(find.text('• Đi tắt sẽ bị loại'), findsOneWidget);
      expect(find.text('5K · Nam'), findsOneWidget);
      expect(find.text('5K · Nữ'), findsOneWidget);
      expect(find.text('Cúp'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('apparel failure retries and displays the size chart and sizes', (
    tester,
  ) async {
    var attempts = 0;
    await show(
      tester,
      RaceKitScreen(
        eventId: 'e1',
        api: service((_) {
          if (++attempts == 1) {
            return response({'error': 'Không tải được áo'}, 500);
          }
          return response({
            'shirt': {
              'name': 'Áo chạy',
              'imageUrl': 'https://cdn.test/shirt.png',
              'sizeChartImageUrl': 'https://cdn.test/size.png',
            },
            'bib': null,
            'shirtSizes': ['M', 'XM'],
          });
        }),
      ),
    );
    expect(find.text('Không tải được áo'), findsOneWidget);
    await tap(tester, 'Thử lại');
    expect(find.text('Mẫu áo · Áo chạy'), findsOneWidget);
    expect(find.text('Mặt trước và mặt sau'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('XM'), 200);
    expect(find.text('Bảng size áo'), findsOneWidget);
    expect(find.text('M'), findsOneWidget);
  });

  testWidgets(
    'kit report failure keeps dialog and success updates capability once',
    (tester) async {
      var posts = 0;
      Json? patch;
      final api = service((r) {
        expect(jsonDecode(r.body)['note'], 'Thiếu áo');
        if (++posts == 1) return response({'error': 'Lỗi kết nối'}, 500);
        return response({'reportedAtUtc': '2026-12-14T00:00:00Z'});
      });
      await show(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: RegistrationProgressPanel(
              api: api,
              registration: Registration({
                ...FakeRunnerRepository().reg.data,
                'status': 'confirmed',
                'kitCollectedAtUtc': '2026-12-14T00:00:00Z',
              }),
              onChanged: (next) => patch = next,
            ),
          ),
        ),
      );
      await tap(tester, 'Chưa nhận kit');
      await fill(tester, 'Lý do', 'Thiếu áo');
      await tap(tester, 'Gửi');
      expect(find.text('Lỗi kết nối'), findsOneWidget);
      expect(patch, isNull);
      expect(find.text('Thiếu áo'), findsOneWidget);
      await tap(tester, 'Gửi');
      expect(patch?['canReportKitNotReceived'], isFalse);
      expect(posts, 2);
    },
  );

  testWidgets(
    'prize controls obey capabilities and receipt requires an image',
    (tester) async {
      var posts = 0;
      Json? updated;
      Widget panel(Json prize) => Scaffold(
        body: SingleChildScrollView(
          child: PrizeAwardPanel(
            registration: Registration({
              ...FakeRunnerRepository().reg.data,
              'prize': prize,
            }),
            api: service((_) {
              posts++;
              return response({'status': 'received'});
            }),
            repository: FakeRunnerRepository(),
            onChanged: (next) => updated = next,
          ),
        ),
      );
      await show(
        tester,
        panel({
          'status': 'paid',
          'canConfirmReceived': false,
          'canSubmitBankAccount': false,
        }),
      );
      expect(find.text('Đã nhận đủ tiền thưởng'), findsNothing);
      await show(
        tester,
        panel({'status': 'paid', 'amount': 500000, 'canConfirmReceived': true}),
      );
      await tap(tester, 'Đã nhận đủ tiền thưởng');
      expect(posts, 0);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Xác nhận đã nhận tiền'),
            )
            .onPressed,
        isNull,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(posts, 0);
      expect(updated?['status'], isNot('received'));
    },
  );

  testWidgets(
    'prize bank requires verification and editing invalidates the verified account',
    (tester) async {
      final writes = <Json>[];
      final api = service((r) {
        if (r.url.path.endsWith('/banks')) {
          return response([
            {'bin': '970436', 'name': 'VCB'},
          ]);
        }
        if (r.url.path.endsWith('/verify')) {
          return response({'accountHolderName': 'NGUYEN VAN A'});
        }
        writes.add(Json.from(jsonDecode(r.body) as Map));
        return response({'status': 'notified'});
      });
      await show(
        tester,
        Scaffold(
          body: PrizeAwardPanel(
            registration: Registration({
              ...FakeRunnerRepository().reg.data,
              'prize': {
                'status': 'notified',
                'amount': 500000,
                'canSubmitBankAccount': true,
              },
            }),
            api: api,
            repository: FakeRunnerRepository(),
            onChanged: (_) {},
          ),
        ),
      );
      await tap(tester, 'Nhập TK nhận tiền');
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Gửi cho BTC'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('VCB').last);
      await tester.pumpAndSettle();
      await fill(tester, 'Số tài khoản *', '001234567');
      await tap(tester, 'Xác minh tài khoản');
      expect(find.text('NGUYEN VAN A'), findsOneWidget);
      await fill(tester, 'Số tài khoản *', '009876543');
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Gửi cho BTC'),
            )
            .onPressed,
        isNull,
      );
      expect(find.text('NGUYEN VAN A'), findsNothing);
      await tap(tester, 'Xác minh tài khoản');
      await tap(tester, 'Gửi cho BTC');
      expect(writes.single, {
        'bankName': 'VCB',
        'accountNumber': '009876543',
        'accountHolder': 'NGUYEN VAN A',
      });
    },
  );

  testWidgets(
    'reports respect eligibility and reject invalid evidence without posting',
    (tester) async {
      var posts = 0;
      final api = service((r) {
        if (r.method == 'GET') {
          return response({'canReport': true, 'items': []});
        }
        posts++;
        return response({});
      });
      await show(tester, EventReportsScreen(api: api, eventId: 'e1'));
      await tap(tester, 'Gửi báo cáo');
      await fill(tester, 'Tiêu đề *', 'Không đủ nước');
      await fill(tester, 'Nội dung *', 'Thiếu nước tại km 5');
      await fill(
        tester,
        'Link minh chứng (tối đa 5, không bắt buộc)',
        'javascript:alert(1)',
      );
      await tap(tester, 'Gửi báo cáo');
      expect(posts, 0);
      expect(
        find.text('Nhập link http:// hoặc https:// hợp lệ.'),
        findsOneWidget,
      );
      await fill(tester, 'Link minh chứng (tối đa 5, không bắt buộc)', '');
      await tap(tester, 'Gửi báo cáo');
      expect(posts, 1);
      await show(
        tester,
        EventReportsScreen(
          key: const ValueKey('denied'),
          eventId: 'e1',
          api: service(
            (_) => response({
              'canReport': false,
              'cannotReportReason': 'Chưa có đăng ký xác nhận',
              'items': [],
            }),
          ),
        ),
      );
      expect(find.text('Chưa có đăng ký xác nhận'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Gửi báo cáo'), findsNothing);
    },
  );

  testWidgets(
    'unreceived prize reports retain note on failure without invented evidence',
    (tester) async {
      var posts = 0;
      Json? updated;
      final api = service((r) {
        final body = jsonDecode(r.body) as Map;
        expect(body['note'], 'Chưa thấy tiền trong sao kê');
        expect(body['evidenceLinks'], isEmpty);
        if (++posts == 1) return response({'error': 'Máy chủ bận'}, 500);
        return response({'status': 'not_received'});
      });
      await show(
        tester,
        Scaffold(
          body: PrizeAwardPanel(
            registration: Registration({
              ...FakeRunnerRepository().reg.data,
              'prize': {
                'status': 'paid',
                'amount': 500000,
                'canReportNotReceived': true,
              },
            }),
            api: api,
            repository: FakeRunnerRepository(),
            onChanged: (next) => updated = next,
          ),
        ),
      );
      await tap(tester, 'Chưa nhận được tiền thưởng');
      await fill(
        tester,
        'Ghi chú (không bắt buộc)',
        'Chưa thấy tiền trong sao kê',
      );
      await tap(tester, 'Gửi báo cáo');
      expect(find.text('Máy chủ bận'), findsOneWidget);
      expect(updated, isNull);
      await tap(tester, 'Gửi báo cáo');
      // The detail refresh follows the successful response.
      expect(updated, isNotNull);
      expect(posts, 2);
    },
  );

  testWidgets(
    'all three complete legal documents are available inside mobile',
    (tester) async {
      // File trên 50 KB được đọc ở isolate riêng nên phải chờ ngoài đồng hồ giả của test.
      Future<String?> load() => tester.runAsync(
        () => rootBundle.loadString('assets/legal/runner_terms.json'),
      );
      final docs = jsonDecode((await load())!) as Map;
      for (final (key, count) in [
        ('terms', 16),
        ('ticket', 12),
        ('photos', 10),
      ]) {
        expect(docs[key]['sections'], hasLength(count));
        expect(
          docs[key]['updatedLabel'],
          key == 'terms' ? '31/12/2026' : '06/12/2026',
        );
        expect(
          docs[key]['sections'].every(
            (section) => (section['blocks'] as List).isNotEmpty,
          ),
          isTrue,
        );
      }
      await show(tester, const Scaffold(body: RunnerTermsLinks()));
      await tester.tap(find.text('Điều khoản mua vé & hoàn tiền'));
      await tester.pump();
      await load();
      await tester.pumpAndSettle();
      expect(
        find.text('Điều khoản mua vé và hoàn tiền — RaceDay'),
        findsOneWidget,
      );
      expect(find.text('Phiên bản 1.0 · Cập nhật 06/12/2026'), findsOneWidget);
      expect(find.text('1. Phạm vi và chấp thuận'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Điều khoản hình ảnh'), findsOneWidget);
    },
  );

  testWidgets('ticket QR opens fullscreen and exports a real PNG', (
    tester,
  ) async {
    final repo = FakeRunnerRepository()..status = 'confirmed';
    final picker = ImagePicker(), original = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = original);
    await show(
      tester,
      RegistrationDetailScreen(
        registrationId: 'r1',
        user: const UserEntity(
          username: 'runner',
          role: 'Runner',
          token: 'test',
        ),
        repository: repo,
      ),
    );
    await tester.scrollUntilVisible(
      find.text('QR toàn màn hình'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(tester, 'QR toàn màn hình');
    final fullQr = tester
        .widgetList<QrImageView>(find.byType(QrImageView))
        .last;
    expect(fullQr.backgroundColor, Colors.white);
    expect(
      tester.getSize(find.byType(QrImageView).last).width,
      greaterThan(260),
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, 'Lưu QR PNG');
    for (var frame = 0; frame < 30 && picker.bytes == null; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pumpAndSettle();
    expect(picker.name, 'raceday-qr-1001.png');
    expect(picker.bytes?.take(8).toList(), [137, 80, 78, 71, 13, 10, 26, 10]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
