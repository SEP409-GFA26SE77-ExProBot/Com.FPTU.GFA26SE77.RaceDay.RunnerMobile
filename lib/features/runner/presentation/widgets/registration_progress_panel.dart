import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/race_progress.dart';
import '../../domain/runner_models.dart';
import 'activity_widgets.dart';
import 'runner_widgets.dart';

class RegistrationProgressPanel extends StatefulWidget {
  final Registration registration;
  final RunnerActivityApi api;
  final ValueChanged<Json> onChanged;
  const RegistrationProgressPanel({
    super.key,
    required this.registration,
    required this.api,
    required this.onChanged,
  });

  @override
  State<RegistrationProgressPanel> createState() =>
      _RegistrationProgressPanelState();
}

class _RegistrationProgressPanelState extends State<RegistrationProgressPanel> {
  Registration get registration => widget.registration;
  RunnerActivityApi get api => widget.api;
  ValueChanged<Json> get onChanged => widget.onChanged;
  bool _refreshingSupport = false;
  String? _supportError;

  Future<void> _refreshKitSupport() async {
    if (_refreshingSupport) return;
    final id = registration.id;
    setState(() {
      _refreshingSupport = true;
      _supportError = null;
    });
    try {
      final latest = Json.from(
        await api.get('event/registrations/${Uri.encodeComponent(id)}'),
      );
      if (mounted && registration.id == id) {
        onChanged({
          if (latest.containsKey('kitSupport'))
            'kitSupport': latest['kitSupport'],
        });
      }
    } catch (e) {
      if (mounted && registration.id == id) {
        setState(() => _supportError = e.toString());
      }
    } finally {
      if (mounted) setState(() => _refreshingSupport = false);
    }
  }

  Widget _kitSupport(Json? support) {
    final resolved = support?['status'] == 'resolved';
    const outcomes = {
      'supplemented': 'Đã trao bổ sung kit/vật phẩm còn thiếu',
      'verified': 'Đã đối chiếu và xác nhận nhận đủ kit',
      'other': 'Đã xử lý tại quầy',
    };
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              'Hỗ trợ kit · ${resolved ? 'Đã xử lý' : 'Chờ xử lý'}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 8),
          if (resolved) ...[
            Text(outcomes[support?['outcome']] ?? 'Đã xử lý tại quầy'),
            if ((support?['resolutionNote'] as String?)?.trim().isNotEmpty ==
                true)
              Text(support!['resolutionNote'] as String),
            if (support?['resolvedAtUtc'] != null)
              Text(
                localTime(
                  DateTime.tryParse(support!['resolvedAtUtc'].toString()),
                ),
              ),
            if (support?['hasResolutionPhoto'] == true)
              OutlinedButton.icon(
                onPressed: () => _viewKitPhoto(context, resolution: true),
                icon: const Icon(Icons.photo_outlined),
                label: const Text('Xem ảnh trao bổ sung'),
              ),
          ] else ...[
            const Text(
              'Bạn vui lòng đến quầy phát kit để nhân sự kiểm tra và hỗ trợ.',
            ),
            OutlinedButton.icon(
              onPressed: _refreshingSupport ? null : _refreshKitSupport,
              icon: _refreshingSupport
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
              label: Text(
                _refreshingSupport ? 'Đang cập nhật…' : 'Cập nhật trạng thái',
              ),
            ),
          ],
          if (_supportError != null)
            Text(
              _supportError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    );
  }

  Future<void> report(BuildContext context) async {
    final sent = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ActivityReasonDialog(
        title: 'Báo chưa nhận kit — chỉ gửi một lần, trước khi xuất phát',
        minLength: 0,
        maxLength: 500,
        submit: (note) async {
          final result = await api.reportKitNotReceived(registration.id, note);
          if (context.mounted) {
            onChanged({
              'kitNotReceivedReportedAtUtc': result['reportedAtUtc'],
              'canReportKitNotReceived': false,
              'kitSupport': {
                'status': 'pending',
                'reportedAtUtc': result['reportedAtUtc'],
                'note': note.trim().isEmpty ? null : note.trim(),
                'hasResolutionPhoto': false,
              },
            });
          }
        },
      ),
    );
    if (sent == true && context.mounted) {
      activityMessage(
        context,
        'Đã gửi yêu cầu. Bạn vui lòng đến quầy phát kit để được hỗ trợ.',
      );
    }
  }

  Future<void> _viewKitPhoto(BuildContext context, {bool resolution = false}) {
    late final image = api.kitPhoto(registration.id, resolution: resolution);
    final title = resolution
        ? 'Ảnh xác nhận trao bổ sung kit'
        : 'Ảnh xác nhận nhận kit';
    return showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 450,
          height: MediaQuery.sizeOf(context).height * .5,
          child: FutureBuilder<Uint8List>(
            future: image,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Text('Không tải được ảnh. Hãy đóng rồi thử lại.');
              }
              if (snapshot.data case final bytes?) {
                return InteractiveViewer(
                  maxScale: 5,
                  child: Center(
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      semanticLabel: title,
                      errorBuilder: (_, _, _) =>
                          const Text('Không mở được ảnh.'),
                    ),
                  ),
                );
              }
              return const SizedBox(
                height: 100,
                child: Center(child: CircularProgressIndicator()),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = registration.data;
    final support = data['kitSupport'] is Map
        ? Json.from(data['kitSupport'] as Map)
        : null;
    final stopped = ['dns', 'dnf', 'dq'].contains(registration.raceStatus);
    final steps = raceProgress(registration);
    final current = steps.indexWhere((step) => !step.done);
    return RunnerPanel(
      title: 'Tiến trình ngày đua',
      children: [
        if (stopped) StatusPill(registration.statusLabel),
        if (registration.raceStatus != 'dns')
          for (final (index, step) in steps.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                step.done ? Icons.check_circle : Icons.radio_button_unchecked,
                color: step.done ? Colors.green.shade700 : null,
              ),
              title: Text(
                step.label,
                style: TextStyle(
                  fontWeight: index == current && !stopped
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
              subtitle: step.at == null
                  ? null
                  : Text(localTime(DateTime.tryParse(step.at!))),
            ),
        if (registration.kitCollectedAt != null)
          infoLine('Đã nhận kit', localTime(registration.kitCollectedAt)),
        if (data['hasKitPhoto'] == true)
          OutlinedButton.icon(
            onPressed: () => _viewKitPhoto(context),
            icon: const Icon(Icons.photo_outlined),
            label: const Text('Xem ảnh xác nhận'),
          ),
        if (!stopped && registration.status == 'confirmed') ...[
          if (registration.kitCollectedAt == null &&
              registration.checkedInAt != null)
            const Text('Đã check-in · chờ nhận kit'),
          if (canReportKitNotReceived(registration))
            OutlinedButton.icon(
              onPressed: () => report(context),
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Chưa nhận kit'),
            ),
        ],
        if (data['kitNotReceivedReportedAtUtc'] != null &&
            (!data.containsKey('kitSupport') || data['kitSupport'] != null))
          _kitSupport(support),
      ],
    );
  }
}
