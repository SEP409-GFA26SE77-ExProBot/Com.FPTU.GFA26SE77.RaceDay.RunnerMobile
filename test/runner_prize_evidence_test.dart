import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:runner_mobile/core/errors/app_exceptions.dart';
import 'package:runner_mobile/core/network/api_client.dart';
import 'package:runner_mobile/features/runner/data/runner_activity_api.dart';
import 'package:runner_mobile/features/runner/domain/prize_evidence.dart';
import 'package:runner_mobile/features/runner/presentation/screens/prize_evidence_screen.dart';
import 'package:runner_mobile/features/runner/presentation/widgets/prize_evidence_gallery.dart';

const path =
    '/api/v1/event/prize-evidence/11111111-1111-1111-1111-111111111111';
final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l9sAAAAASUVORK5CYII=',
);
http.Response response(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final class MemoryFile extends PlatformFile {
  @override
  final String name;
  final Uint8List bytes;
  MemoryFile(this.name, this.bytes);
  @override
  Uri get uri => Uri.parse('memory:///$name');
  @override
  get xFile => throw UnimplementedError();
  @override
  int lengthSync() => bytes.length;
  @override
  Future<int> length() async => bytes.length;
  @override
  Future<Uint8List> readAsBytes() async => bytes;
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}

class Picker extends FilePickerPlatform {
  List<PlatformFile> files = [MemoryFile('receipt.png', png)];
  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => files;
}

Future<void> ensure(WidgetTester tester, String text) async {
  if (find.text(text).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.text(text),
      150,
      scrollable: find.byType(Scrollable).first,
    );
  }
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, String text) async {
  await ensure(tester, text);
  final target = find.text(text).last;
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  setUp(
    () => dotenv.loadFromString(envString: 'API_URL=https://api.example.test'),
  );

  test(
    'receipt requires private uploaded references and dispute permits no evidence',
    () async {
      var calls = 0;
      final api = RunnerActivityApi(
        token: 'runner',
        client: ApiClient(
          client: MockClient((r) async {
            calls++;
            return response({});
          }),
        ),
      );
      for (final links in <List<String>>[
        [],
        ['https://example.com/image.png'],
        ['$path?ticket=secret'],
        [path, path],
        List.filled(6, path),
      ]) {
        await expectLater(
          api.confirmPrizeReceived('r1', links),
          throwsArgumentError,
        );
      }
      expect(calls, 0);
      await api.reportPrizeNotReceived('r1', 'No transfer yet', []);
      expect(calls, 1);
      expect(prizeEvidenceFileError('test.pdf', 100), isNotNull);
      expect(prizeEvidenceFileError('test.webp', 5 * 1024 * 1024), isNull);
      expect(prizeEvidenceFileError('test.png', 0), isNotNull);
      expect(
        prizeEvidenceFileError('test.jpg', 5 * 1024 * 1024 + 1),
        isNotNull,
      );
    },
  );

  testWidgets(
    'receipt uploads target and purpose, retains upload after confirmation failure',
    (tester) async {
      final picker = Picker(), original = FilePickerPlatform.instance;
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = original);
      var uploads = 0, confirmations = 0;
      final api = RunnerActivityApi(
        token: 'runner',
        client: ApiClient(
          client: MockClient((r) async {
            expect(r.headers['authorization'], 'Bearer runner');
            if (r.url.path.endsWith('/uploads')) {
              uploads++;
              expect(r.url.queryParameters['purpose'], 'prize-receipt');
              expect(
                r.headers['content-type'],
                contains('multipart/form-data'),
              );
              final multipart = latin1.decode(r.bodyBytes);
              expect(multipart, contains('name="registrationId"'));
              expect(multipart, contains('r1'));
              expect(multipart, contains('image/png'));
              return response({'fileUrl': path});
            }
            expect(jsonDecode(r.body)['evidenceLinks'], [path]);
            confirmations++;
            return confirmations == 1
                ? response({'error': 'Máy chủ bận'}, 503)
                : response({'status': 'received'});
          }),
        ),
      );
      dynamic result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () async {
                  result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          PrizeEvidenceScreen(api: api, registrationId: 'r1'),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tap(tester, 'Open');
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Xác nhận đã nhận tiền'),
            )
            .onPressed,
        isNull,
      );
      await tap(tester, 'Chọn ảnh minh chứng');
      await tap(tester, 'Xác nhận đã nhận tiền');
      expect(find.text('Máy chủ bận'), findsOneWidget);
      expect(result, isNull);
      await tap(tester, 'Xác nhận đã nhận tiền');
      expect(result['status'], 'received');
      expect(uploads, 1);
      expect(confirmations, 2);
    },
  );

  testWidgets(
    'conflict preserves note and requires refreshing instead of resubmitting',
    (tester) async {
      var calls = 0;
      final api = RunnerActivityApi(
        token: 'runner',
        client: ApiClient(
          client: MockClient((r) async {
            calls++;
            return response({'code': 'CONCURRENT_PRIZE_UPDATE'}, 409);
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PrizeEvidenceScreen(
            api: api,
            registrationId: 'r1',
            dispute: true,
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'Check transfer');
      await tap(tester, 'Gửi báo cáo');
      expect(find.text('Check transfer'), findsOneWidget);
      expect(find.text('Quay lại cập nhật vé'), findsOneWidget);
      await ensure(tester, 'Gửi báo cáo');
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Gửi báo cáo'),
            )
            .onPressed,
        isNull,
      );
      expect(calls, 1);
    },
  );

  testWidgets('invalid selection adds no files and respects narrow layout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final picker = Picker()
      ..files = [
        MemoryFile('receipt.png', png),
        MemoryFile('invalid.pdf', png),
      ];
    final original = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = original);
    await tester.pumpWidget(
      MaterialApp(
        home: PrizeEvidenceScreen(
          api: RunnerActivityApi(token: 'runner'),
          registrationId: 'r1',
        ),
      ),
    );
    await tap(tester, 'Chọn ảnh minh chứng');
    expect(find.text('receipt.png'), findsNothing);
    await ensure(tester, 'Xác nhận đã nhận tiền');
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Xác nhận đã nhận tiền'),
          )
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'private evidence refreshes expired tickets and storage receives no bearer',
    (tester) async {
      var refreshes = 0;
      final requests = <http.Request>[];
      final api = RunnerActivityApi(
        token: 'runner',
        client: ApiClient(
          client: MockClient((r) async {
            requests.add(r);
            if (r.url.queryParameters['ticket'] == 'old') {
              return response({}, 403);
            }
            return http.Response.bytes(
              png,
              200,
              headers: {'content-type': 'image/png'},
            );
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PrizeEvidenceGallery(
              evidence: {
                'paymentEvidenceLinks': ['$path?ticket=old'],
              },
              api: api,
              refresh: () async => {
                'paymentEvidenceLinks': [
                  '$path?ticket=${++refreshes == 1 ? 'old' : 'new'}',
                ],
              },
            ),
          ),
        ),
      );
      await tap(tester, 'BTC chuyển khoản · Ảnh 1');
      expect(requests, hasLength(2));
      expect(requests.last.url.queryParameters['ticket'], 'new');
      expect(
        requests.every((r) => r.headers['authorization'] == 'Bearer runner'),
        isTrue,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PrizeEvidenceGallery(
              evidence: {
                'receiptEvidenceLinks': [
                  'https://storage.example/prize-evidence/id?signature=old',
                ],
              },
              api: api,
              refresh: () async => {
                'receiptEvidenceLinks': [
                  'https://storage.example/prize-evidence/id?signature=new',
                ],
              },
            ),
          ),
        ),
      );
      await tap(tester, 'VĐV nhận tiền · Ảnh 1');
      expect(requests.last.headers.containsKey('authorization'), isFalse);
      expect(requests.last.url.host, 'storage.example');
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'API retains evidence error codes for replacement and refresh decisions',
    () async {
      final api = RunnerActivityApi(
        token: 'runner',
        client: ApiClient(
          client: MockClient(
            (_) async =>
                response({'error': 'Invalid', 'code': 'INVALID_EVIDENCE'}, 400),
          ),
        ),
      );
      try {
        await api.confirmPrizeReceived('r1', [path]);
        fail('Expected API failure');
      } on AppException catch (e) {
        expect(prizeEvidenceNeedsReplacement(e), isTrue);
        expect(prizeEvidenceNeedsRefresh(e), isFalse);
      }
    },
  );
}
