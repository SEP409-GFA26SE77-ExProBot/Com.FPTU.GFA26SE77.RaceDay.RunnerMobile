import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../data/runner_activity_api.dart';
import '../../../core/errors/app_exceptions.dart';
import 'widgets/activity_widgets.dart';

Future<Uint8List> certificatePdf(Uint8List image) async {
  final document = pw.Document();
  document.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(20),
      build: (_) => pw.Center(
        child: pw.Image(pw.MemoryImage(image), fit: pw.BoxFit.contain),
      ),
    ),
  );
  return document.save();
}

Future<bool> saveRunnerFile(
  Uint8List bytes,
  String filename,
  String mimeType,
) async =>
    await FilePicker.saveFile(
      fileName: filename,
      bytes: bytes,
      mimeType: mimeType,
    ) !=
    null;

Future<({Uint8List bytes, int downloaded, int failed})> photoArchive(
  RunnerActivityApi api,
  List<String> ids,
  void Function(int done, int total) progress,
) async {
  final archive = Archive();
  var failed = 0;
  for (final (index, id) in ids.indexed) {
    try {
      final bytes = await api.downloadPhoto(id);
      final safeId = id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      archive.addFile(
        ArchiveFile(
          'raceday-${index + 1}-$safeId.${imageExtension(bytes)}',
          bytes.length,
          bytes,
        ),
      );
    } on AuthException {
      rethrow;
    } catch (_) {
      failed++;
    }
    progress(index + 1, ids.length);
  }
  if (archive.isEmpty) {
    throw Exception('Không tải được ảnh đã chọn. Vui lòng thử lại.');
  }
  return (
    bytes: Uint8List.fromList(ZipEncoder().encode(archive, level: 0)),
    downloaded: archive.length,
    failed: failed,
  );
}
