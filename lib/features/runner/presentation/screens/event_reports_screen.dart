import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/runner_models.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/runner_widgets.dart';

const eventReportCategories = {
  'safety': 'An toàn, y tế không bảo đảm',
  'fraud': 'Lừa đảo, thu tiền sai',
  'misinformation': 'Thông tin giải sai sự thật',
  'organization': 'Tổ chức không đúng cam kết',
  'other': 'Khác',
};

class EventReportsScreen extends StatelessWidget {
  final RunnerActivityApi api;
  final String eventId;
  const EventReportsScreen({
    super.key,
    required this.api,
    required this.eventId,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Báo cáo vi phạm giải')),
    body: ActivityResource<Json>(
      load: () => api.eventReports(eventId),
      builder: (data, reload) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const RunnerNotice(
            'Báo cáo được gửi riêng tới Manager RaceDay. Ban tổ chức không xem được báo cáo này.',
          ),
          if (data['canReport'] == true)
            FilledButton.icon(
              onPressed: () async {
                final sent = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        _CreateEventReportScreen(api: api, eventId: eventId),
                  ),
                );
                if (sent == true && context.mounted) {
                  activityMessage(context, 'Đã gửi báo cáo tới RaceDay.');
                  reload();
                }
              },
              icon: const Icon(Icons.flag_outlined),
              label: const Text('Gửi báo cáo'),
            )
          else
            RunnerNotice(
              data['cannotReportReason'] as String? ??
                  'Bạn chưa đủ điều kiện gửi báo cáo cho giải này.',
            ),
          TextButton.icon(
            onPressed: reload,
            icon: const Icon(Icons.refresh),
            label: const Text('Cập nhật kết quả xử lý'),
          ),
          if ((data['items'] as List? ?? []).isEmpty)
            const RunnerNotice('Bạn chưa gửi báo cáo cho giải này.'),
          for (final report in (data['items'] as List? ?? []).cast<Map>())
            RunnerPanel(
              title: '${report['title']}',
              children: [
                StatusPill(switch (report['status']) {
                  'resolved' => 'Đã xử lý',
                  'dismissed' => 'Không vi phạm',
                  _ => 'Đang chờ xử lý',
                }),
                infoLine(
                  'Loại vi phạm',
                  eventReportCategories[report['category']] ??
                      '${report['category']}',
                ),
                infoLine('Nội dung', report['content'] as String?),
                infoLine('RaceDay phản hồi', report['managerNote'] as String?),
                for (final (index, link)
                    in (report['evidenceLinks'] as List? ?? []).indexed)
                  TextButton.icon(
                    onPressed: () => openExternal(context, link as String),
                    icon: const Icon(Icons.attachment),
                    label: Text('Minh chứng ${index + 1}'),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}

class _CreateEventReportScreen extends StatefulWidget {
  final RunnerActivityApi api;
  final String eventId;
  const _CreateEventReportScreen({required this.api, required this.eventId});
  @override
  State<_CreateEventReportScreen> createState() =>
      _CreateEventReportScreenState();
}

class _CreateEventReportScreenState extends State<_CreateEventReportScreen> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController(),
      content = TextEditingController(),
      evidence = TextEditingController();
  String category = 'safety';
  bool busy = false;
  String? error;
  List<String> get links => evidence.text
      .split(RegExp(r'\s+'))
      .where((value) => value.isNotEmpty)
      .toList();

  @override
  void dispose() {
    title.dispose();
    content.dispose();
    evidence.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.createEventReport(widget.eventId, {
        'category': category,
        'title': title.text.trim(),
        'content': content.text.trim(),
        'evidenceLinks': links,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Gửi báo cáo vi phạm')),
      body: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const RunnerNotice(
              'Mô tả sự việc và cung cấp minh chứng nếu có. Chỉ Manager RaceDay đọc báo cáo này.',
            ),
            DropdownButtonFormField<String>(
              initialValue: category,
              isExpanded: true,
              decoration: AppTheme.formField('Loại vi phạm'),
              items: eventReportCategories.entries
                  .map(
                    (e) => DropdownMenuItem(
                      value: e.key,
                      child: Text(e.value, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: busy
                  ? null
                  : (value) => setState(() => category = value!),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: title,
              enabled: !busy,
              maxLength: 200,
              decoration: AppTheme.formField('Tiêu đề *'),
              validator: (value) =>
                  value!.trim().isEmpty ? 'Nhập tiêu đề.' : null,
            ),
            TextFormField(
              controller: content,
              enabled: !busy,
              maxLength: 2000,
              maxLines: 6,
              decoration: AppTheme.formField('Nội dung *'),
              validator: (value) =>
                  value!.trim().isEmpty ? 'Mô tả vấn đề bạn gặp.' : null,
            ),
            TextFormField(
              controller: evidence,
              enabled: !busy,
              maxLines: 3,
              decoration: AppTheme.formField(
                'Link minh chứng (tối đa 5, không bắt buộc)',
              ),
              validator: (_) {
                if (links.length > 5) return 'Tối đa 5 link minh chứng.';
                if (links.any((link) {
                  final uri = Uri.tryParse(link);
                  return uri == null ||
                      !['https', 'http'].contains(uri.scheme) ||
                      uri.host.isEmpty;
                })) {
                  return 'Nhập link http:// hoặc https:// hợp lệ.';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            if (error != null) RunnerNotice(error!),
            FilledButton(
              onPressed: busy ? null : send,
              child: Text(busy ? 'Đang gửi…' : 'Gửi báo cáo'),
            ),
          ],
        ),
      ),
    ),
  );
}
