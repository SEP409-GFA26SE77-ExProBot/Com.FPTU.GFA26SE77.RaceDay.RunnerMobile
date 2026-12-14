import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/authentication/domain/entities/user_entity.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';
import 'package:runner_mobile/features/runner/domain/leaderboard_page.dart';
import 'package:runner_mobile/features/runner/domain/registered_events.dart';
import 'package:runner_mobile/features/runner/domain/runner_models.dart';
import 'package:runner_mobile/features/runner/presentation/runner_exports.dart';
import 'package:runner_mobile/features/runner/presentation/screens/certificates_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/photos_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/registered_events_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/results_hub_screen.dart';
import 'package:runner_mobile/features/runner/presentation/screens/results_screen.dart';
import 'support/fake_runner_repository.dart';

http.Response response(Object? data, [int status = 200]) => http.Response(
  jsonEncode(data),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
RunnerActivityApi api(FutureOr<http.Response> Function(http.Request) handler) =>
    RunnerActivityApi(
      token: 'token',
      client: ApiClient(client: MockClient((r) async => handler(r))),
    );
final jpeg = Uint8List.fromList([255, 216, 255, 224]);
http.Response image() =>
    http.Response.bytes(jpeg, 200, headers: {'content-type': 'image/jpeg'});
Future<void> show(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, String text) async {
  final finder = find.text(text).last;
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);

class _Save extends FilePickerPlatform {
  Uint8List? bytes;
  String? filename, mime;
  Uri? result = Uri.parse('content://saved/file');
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
    filename = fileName;
    this.bytes = bytes;
    mime = mimeType;
    return result;
  }
}

class _Sharing extends SharePlatform {
  ShareParams? params;
  @override
  Future<ShareResult> share(ShareParams params) async {
    this.params = params;
    return const ShareResult('', ShareResultStatus.dismissed);
  }
}

class _Registrations extends FakeRunnerRepository {
  final List<Registration> entries = [];
  @override
  Future<List<Registration>> registrations() async => entries;
}

void main() {
  setUp(() => dotenv.loadFromString(envString: 'API_URL=https://api.test'));

  test(
    'leaderboard supports arrays and envelopes without inventing totals',
    () {
      final row = {'rank': 1, 'bib': '0001'};
      expect(LeaderboardPage.fromResponse([row], 1, 1).hasMore, isTrue);
      expect(LeaderboardPage.fromResponse([row], 1, 1).total, isNull);
      expect(
        LeaderboardPage.fromResponse(
          {
            'data': {
              'items': [row],
              'totalPages': 2,
            },
          },
          1,
          50,
        ).hasMore,
        isTrue,
      );
      expect(
        LeaderboardPage.fromResponse(
          {
            'items': [row],
            'totalCount': 1,
          },
          1,
          50,
        ).hasMore,
        isFalse,
      );
      expect(
        LeaderboardPage.fromResponse(
          {'items': [], 'resultsPublished': false},
          1,
          50,
        ).published,
        isFalse,
      );
      expect(
        personalLeaderboard({
          'data': {
            'items': [row],
          },
        })?['bib'],
        '0001',
      );
      expect(personalLeaderboard([]), isNull);
      expect(
        () => LeaderboardPage.fromResponse({'bad': true}, 1, 50),
        throwsFormatException,
      );
    },
  );

  test(
    'personal ranking uses category parameters, fresh data and 404 as no result',
    () async {
      var calls = 0;
      final service = api((r) {
        expect(r.headers['Authorization'], 'Bearer token');
        expect(r.url.queryParameters, {
          'eventId': 'e1',
          'distanceId': 'd1',
          'gender': 'Female',
        });
        calls++;
        return calls == 1
            ? response([
                {'rank': 2, 'bib': '0001'},
              ])
            : response({'error': 'Absent'}, 404);
      });
      expect((await service.myLeaderboard('e1', 'd1', 'Female'))?['rank'], 2);
      expect(await service.myLeaderboard('e1', 'd1', 'Female'), isNull);
      expect(calls, 2);
    },
  );

  test(
    'registered events prefer own registration before proxy and then status',
    () {
      Registration row(String id, String status, bool proxy, {String? race}) =>
          Registration({
            ...FakeRunnerRepository().reg.data,
            'id': id,
            'status': status,
            'isProxy': proxy,
            'raceStatus': race,
          });
      final chosen = preferredEventRegistrations([
        row('proxy', 'confirmed', true),
        row('own', 'pending_payment', false),
        row('own-approved', 'pending_approval', false),
        row('own-cancelled', 'cancelled', false),
      ]);
      expect(chosen.single.id, 'own-approved');
      expect(
        matchesRegisteredEvent(
          row('dq', 'finished', false, race: 'dq'),
          'finished',
        ),
        isFalse,
      );
      expect(
        matchesRegisteredEvent(
          row('fin', 'finished', false, race: 'finished'),
          'finished',
        ),
        isTrue,
      );
    },
  );

  test(
    'ZIP preserves downloaded bytes and extension while reporting partial failure',
    () async {
      final progress = <int>[];
      final archive = await photoArchive(
        api(
          (r) => r.url.path.contains('/missing/') ? response({}, 404) : image(),
        ),
        ['p1', 'missing'],
        (done, _) => progress.add(done),
      );
      final decoded = ZipDecoder().decodeBytes(archive.bytes, verify: true);
      expect(decoded.length, 1);
      expect(decoded.first.name, endsWith('.jpg'));
      expect(decoded.first.content, jpeg);
      expect(archive.failed, 1);
      expect(progress, [1, 2]);
      await expectLater(
        photoArchive(api((_) => response({}, 404)), ['missing'], (_, _) {}),
        throwsException,
      );
    },
  );

  testWidgets(
    'photo search works without a personal BIB and filters cancelled/unpublished future events',
    (tester) async {
      String? searched;
      final repo = FakeRunnerRepository()..hasRegistration = false;
      final service = api((r) {
        if (r.url.path == '/api/v1/event') {
          return response([
            {
              'id': 'other',
              'name': 'Ảnh giải khác',
              'date': '2099-01-01',
              'status': 'approved',
            },
            {
              'id': 'future',
              'name': 'Chưa có ảnh',
              'date': '2099-01-01',
              'status': 'approved',
            },
            {
              'id': 'cancel',
              'name': 'Giải hủy',
              'date': '2020-01-01',
              'status': 'cancelled',
            },
          ]);
        }
        if (r.url.path.endsWith('/event-ids')) {
          return response(['other', 'cancel']);
        }
        searched = r.url.queryParameters['eventId'];
        expect(r.url.queryParameters['bib'], '0007');
        return response({'items': [], 'total': 0});
      });
      await show(tester, PhotosScreen(api: service, repository: repo));
      expect(searched, isNull);
      expect(find.text('Ảnh giải khác'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có ảnh'), findsNothing);
      expect(find.text('Giải hủy'), findsNothing);
      await tester.tap(find.text('Ảnh giải khác').last);
      await tester.pumpAndSettle();
      await tester.enterText(field('Số BIB'), '0007');
      await tap(tester, 'Tìm ảnh');
      expect(searched, 'other');
      expect(find.text('0 ảnh · BIB 0007'), findsOneWidget);
    },
  );

  testWidgets(
    'photo selection exports ZIP and changing page clears selected images',
    (tester) async {
      final original = FilePickerPlatform.instance, saver = _Save();
      final sharing = _Sharing();
      FilePickerPlatform.instance = saver;
      addTearDown(() => FilePickerPlatform.instance = original);
      final service = api((r) {
        if (r.url.path == '/api/v1/event' ||
            r.url.path.endsWith('/event-ids')) {
          return response([]);
        }
        if (r.url.path.endsWith('/download')) return image();
        return response({
          'items': [
            {'id': 'p1', 'tags': [], 'url': ''},
            {'id': 'p2', 'tags': [], 'url': ''},
          ],
          'total': 21,
        });
      });
      await show(
        tester,
        PhotosScreen(
          api: service,
          sharing: SharePlus.custom(sharing),
          repository: FakeRunnerRepository()..status = 'confirmed',
        ),
      );
      await tap(tester, 'Chọn tất cả trên trang (0)');
      await tap(tester, 'Chia sẻ ảnh đã chọn');
      expect(sharing.params!.files, hasLength(2));
      expect(await sharing.params!.files!.last.readAsBytes(), jpeg);
      await tap(tester, 'Tải 2 ảnh ZIP');
      expect(saver.mime, 'application/zip');
      expect(ZipDecoder().decodeBytes(saver.bytes!).length, 2);
      ScaffoldMessenger.of(
        tester.element(find.byType(PhotosScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Trang sau'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Trang sau'));
      await tester.pumpAndSettle();
      expect(find.text('Chọn tất cả trên trang (0)'), findsOneWidget);
      expect(find.text('Tải 2 ảnh ZIP'), findsNothing);
    },
  );

  testWidgets(
    'native image sharing receives image bytes and clipboard uses public photo link',
    (tester) async {
      final sharing = _Sharing();
      final clipboard = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            clipboard.add(call);
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await show(
        tester,
        PhotoDetailScreen(
          photoId: 'p1',
          sharing: SharePlus.custom(sharing),
          api: api(
            (r) => r.url.path.endsWith('/download')
                ? image()
                : response({'url': '', 'tags': []}),
          ),
        ),
      );
      await tap(tester, 'Chia sẻ ảnh');
      expect(await sharing.params!.files!.single.readAsBytes(), jpeg);
      expect(sharing.params!.fileNameOverrides, ['raceday-photo.jpg']);
      expect(sharing.params!.sharePositionOrigin!.width, greaterThan(0));
      await tap(tester, 'Sao chép link ảnh');
      expect(
        (clipboard.last.arguments as Map)['text'],
        'https://raceday.site/photos?photoId=p1',
      );
      expect(find.text('Đã chia sẻ ảnh.'), findsNothing);
    },
  );

  testWidgets(
    'leaderboard keeps personal rank visible and marks own row with timing',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service = api((r) {
        if (r.url.path.endsWith('/distances')) {
          return response([
            {'id': 'd1', 'type': '5K', 'distanceKm': 5},
          ]);
        }
        final row = {
          'rank': 3,
          'bib': '0001',
          'eventName': 'Giải chạy',
          'distanceName': '5K',
          'fullName': 'Nguyễn Văn A',
          'startAtUtc': '2026-12-14T01:00:02Z',
          'finishAtUtc': '2026-12-14T01:30:04Z',
          'totalTime': '00:30:02',
          'pace': '06:00',
        };
        return r.url.path.endsWith('/mine')
            ? response([row])
            : response({
                'items': [row],
                'totalCount': 1,
              });
      });
      await show(
        tester,
        LeaderboardScreen(api: service, eventId: 'e1', eventName: 'Giải chạy'),
      );
      expect(find.text('THỨ HẠNG CỦA BẠN'), findsOneWidget);
      expect(find.text('BẠN'), findsOneWidget);
      expect(find.text('Xuất phát'), findsOneWidget);
      expect(find.text('Về đích'), findsOneWidget);
      await tap(tester, 'Nữ');
      expect(find.text('THỨ HẠNG CỦA BẠN'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('public leaderboard still loads if personal ranking fails', (
    tester,
  ) async {
    await show(
      tester,
      LeaderboardScreen(
        eventId: 'e1',
        eventName: 'Giải',
        api: api((r) {
          if (r.url.path.endsWith('/distances')) {
            return response([
              {'id': 'd1', 'type': '5K', 'distanceKm': 5},
            ]);
          }
          if (r.url.path.endsWith('/mine')) {
            return response({'error': 'Lỗi cá nhân'}, 500);
          }
          return response({'items': [], 'totalCount': 0});
        }),
      ),
    );
    expect(find.text('Không tải được thứ hạng cá nhân.'), findsOneWidget);
    expect(find.text('Chưa có kết quả phù hợp.'), findsOneWidget);
  });

  testWidgets('results hub opens a selected public event', (tester) async {
    final paths = <String>[];
    final service = api((r) {
      paths.add(r.url.path);
      if (r.url.path == '/api/v1/event') {
        return response([
          {'id': 'e2', 'name': 'Giải công khai', 'date': '2026-12-14'},
        ]);
      }
      return response([]);
    });
    await show(tester, ResultsHubScreen(api: service));
    await tap(tester, 'Giải công khai');
    expect(paths, contains('/api/v1/event/distances'));
    expect(find.text('Giải chưa có cự ly.'), findsOneWidget);
  });

  testWidgets(
    'registered events group duplicates, paginate and search by location',
    (tester) async {
      final repo = _Registrations();
      for (var i = 0; i < 8; i++) {
        repo.entries.add(
          Registration({
            ...repo.reg.data,
            'id': 'r$i',
            'eventId': 'e$i',
            'eventName': 'Giải $i',
            'status': 'confirmed',
          }),
        );
      }
      repo.entries.add(
        Registration({
          ...repo.reg.data,
          'eventId': 'e0',
          'id': 'proxy',
          'isProxy': true,
        }),
      );
      await show(
        tester,
        RegisteredEventsScreen(
          user: const UserEntity(username: 'r', role: 'Runner', token: 't'),
          repository: repo,
          api: api(
            (_) => response([
              for (var i = 0; i < 8; i++)
                {
                  'id': 'e$i',
                  'name': 'Giải $i',
                  'date': '2026-12-14',
                  'location': i == 0 ? 'Đà Nẵng' : 'Hà Nội',
                },
            ]),
          ),
        ),
      );
      expect(find.text('8 / 8 giải'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byTooltip('Trang sau'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Trang sau'));
      await tester.pumpAndSettle();
      expect(find.text('Trang 2 / 2'), findsOneWidget);
      await tester.scrollUntilVisible(
        field('Tìm theo tên giải hoặc địa điểm'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        field('Tìm theo tên giải hoặc địa điểm'),
        'Đà Nẵng',
      );
      await tester.pumpAndSettle();
      expect(find.text('1 / 8 giải'), findsOneWidget);
      expect(find.text('Giải 0'), findsOneWidget);
    },
  );

  testWidgets(
    'certificate exports only artwork in a real PDF and respects save cancellation',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final saver = _Save(), original = FilePickerPlatform.instance;
      FilePickerPlatform.instance = saver;
      addTearDown(() => FilePickerPlatform.instance = original);
      final preview = Platform.environment['RUNNER_PDF_PREVIEW'];
      if (preview != null) {
        for (final family in ['Roboto', 'serif', 'MaterialIcons']) {
          final font = File(
            'E:/Code/Flutter/flutter/bin/cache/artifacts/material_fonts/${family == 'MaterialIcons' ? 'materialicons-regular.otf' : 'roboto-regular.ttf'}',
          ).readAsBytesSync();
          await (FontLoader(
            family,
          )..addFont(Future.value(ByteData.sublistView(font)))).load();
        }
      }
      await show(
        tester,
        CertificateScreen(
          registrationId: 'r1',
          api: api(
            (_) => response({
              'runnerName': 'Nguyễn Hoàng Minh Anh',
              'eventName': 'RaceDay Marathon',
              'distance': '21.1 km',
              'raceDate': '2026-12-14',
              'bib': '0001',
              'finishTime': '01:45:20',
              'pace': '05:00',
            }),
          ),
        ),
      );
      await tap(tester, 'Lưu chứng nhận PDF');
      for (var i = 0; i < 50 && saver.bytes == null; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(saver.mime, 'application/pdf');
      expect(ascii.decode(saver.bytes!.take(5).toList()), '%PDF-');
      if (preview != null) {
        File(preview).parent.createSync(recursive: true);
        File(preview).writeAsBytesSync(saver.bytes!);
      }
      saver.bytes = null;
      saver.result = null;
      ScaffoldMessenger.of(
        tester.element(find.byType(CertificateScreen)),
      ).clearSnackBars();
      await tester.pumpAndSettle();
      await tap(tester, 'Lưu chứng nhận PDF');
      for (var i = 0; i < 50 && saver.bytes == null; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.text('Đã lưu chứng nhận PDF.'), findsNothing);
    },
  );
}
