import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/prize_evidence.dart';
import '../widgets/runner_widgets.dart';

class _EvidenceFile {
  final String name;
  final Uint8List bytes;
  String? uploaded;
  bool replace = false;
  _EvidenceFile(this.name, this.bytes);
}

class PrizeEvidenceScreen extends StatefulWidget {
  final RunnerActivityApi api;
  final String registrationId;
  final bool dispute;
  const PrizeEvidenceScreen({
    super.key,
    required this.api,
    required this.registrationId,
    this.dispute = false,
  });

  @override
  State<PrizeEvidenceScreen> createState() => _PrizeEvidenceScreenState();
}

class _PrizeEvidenceScreenState extends State<PrizeEvidenceScreen> {
  final files = <_EvidenceFile>[];
  final note = TextEditingController();
  bool busy = false, refreshRequired = false;
  String? error;

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (files.length + picked.length > 5) {
        throw Exception(
          'Chỉ được chọn tối đa 5 ảnh. Chưa thêm ảnh nào trong lần chọn này.',
        );
      }
      final batch = <_EvidenceFile>[];
      for (final file in picked) {
        final size = await file.length();
        final problem = size == null
            ? null
            : prizeEvidenceFileError(file.name, size);
        if (problem != null) throw Exception('${file.name} — $problem');
        final bytes = await file.readAsBytes();
        final invalid = prizeEvidenceFileError(file.name, bytes.length);
        if (invalid != null) throw Exception('${file.name} — $invalid');
        batch.add(_EvidenceFile(file.name, bytes));
      }
      if (mounted) {
        setState(() {
          files.addAll(batch);
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = prizeEvidenceError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (busy ||
        refreshRequired ||
        files.any((file) => file.replace) ||
        (!widget.dispute && files.isEmpty) ||
        note.text.length > 500) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final links = <String>[];
      for (final file in files) {
        file.uploaded ??= await widget.api.uploadPrizeEvidence(
          widget.registrationId,
          widget.dispute ? 'prize-dispute' : 'prize-receipt',
          file.name,
          file.bytes,
        );
        if (!mounted) return;
        setState(() {});
        links.add(file.uploaded!);
      }
      final next = widget.dispute
          ? await widget.api.reportPrizeNotReceived(
              widget.registrationId,
              note.text,
              links,
            )
          : await widget.api.confirmPrizeReceived(widget.registrationId, links);
      if (mounted) Navigator.pop(context, next);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = prizeEvidenceError(e);
          refreshRequired = prizeEvidenceNeedsRefresh(e);
          if (prizeEvidenceNeedsReplacement(e)) {
            for (final file in files) {
              file.replace = true;
              file.uploaded = null;
            }
          }
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          widget.dispute
              ? 'Báo chưa nhận được tiền thưởng'
              : 'Xác nhận đã nhận tiền thưởng',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.dispute
                ? 'Báo cáo sẽ được gửi tới Manager RaceDay và BTC. Trong lúc chờ, bạn vẫn có thể sửa số tài khoản nếu nhập sai.'
                : 'Vui lòng đính kèm ảnh thông báo hoặc lịch sử giao dịch nhận tiền để xác nhận đã nhận thưởng.',
          ),
          const SizedBox(height: 16),
          if (widget.dispute)
            TextField(
              controller: note,
              enabled: !busy && !refreshRequired,
              maxLength: 500,
              maxLines: 3,
              decoration: AppTheme.formField('Ghi chú (không bắt buộc)'),
            ),
          Text(
            'Ảnh minh chứng ${widget.dispute ? '(tùy chọn)' : '(bắt buộc)'} · ${files.length}/5',
          ),
          const RunnerNotice(
            'Ảnh minh chứng được lưu riêng tư. Vui lòng che thông tin ngân hàng và dữ liệu cá nhân không cần thiết trước khi tải lên.',
          ),
          const Text('JPG, JPEG, PNG hoặc WEBP · Tối đa 5 MB mỗi ảnh.'),
          OutlinedButton.icon(
            onPressed: busy || refreshRequired || files.length >= 5
                ? null
                : pick,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Chọn ảnh minh chứng'),
          ),
          for (final file in files)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Image.memory(
                file.bytes,
                width: 56,
                height: 56,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.broken_image_outlined),
              ),
              title: Text(file.name),
              subtitle: Text(
                file.replace
                    ? 'Vui lòng thay ảnh.'
                    : file.uploaded != null
                    ? 'Đã tải lên'
                    : 'Đã chọn',
              ),
              trailing: IconButton(
                tooltip: 'Xóa ${file.name}',
                onPressed: busy || refreshRequired
                    ? null
                    : () => setState(() => files.remove(file)),
                icon: const Icon(Icons.delete_outline),
              ),
            ),
          if (error != null) RunnerNotice(error!),
          if (refreshRequired)
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Quay lại cập nhật vé'),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed:
                busy ||
                    refreshRequired ||
                    files.any((file) => file.replace) ||
                    (!widget.dispute && files.isEmpty)
                ? null
                : submit,
            child: Text(
              busy
                  ? 'Đang gửi…'
                  : widget.dispute
                  ? 'Gửi báo cáo'
                  : 'Xác nhận đã nhận tiền',
            ),
          ),
        ],
      ),
    ),
  );
}
