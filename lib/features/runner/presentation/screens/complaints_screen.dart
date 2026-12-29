import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/complaint_categories.dart';
import '../../domain/runner_models.dart';
import '../../domain/runner_repository.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/runner_widgets.dart';

String complaintStatus(dynamic s) => switch (s.toString().toLowerCase()) {
  'accepted' => 'Đã chấp nhận',
  'rejected' => 'Đã từ chối',
  _ => 'Chờ xử lý',
};

class ComplaintsScreen extends StatefulWidget {
  final RunnerActivityApi api;
  final RunnerRepository repository;
  const ComplaintsScreen({
    super.key,
    required this.api,
    required this.repository,
  });
  @override
  State<ComplaintsScreen> createState() => _ComplaintsScreenState();
}

class _ComplaintsScreenState extends State<ComplaintsScreen> {
  int page = 1, revision = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(title: const Text('Khiếu nại của tôi')),
    bottomNavigationBar: RunnerActionBar(
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          style: AppTheme.primaryAction,
          icon: const Icon(Icons.add),
          label: const Text('Gửi khiếu nại'),
          onPressed: () async {
            final sent = await Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) => CreateComplaintScreen(
                  api: widget.api,
                  repository: widget.repository,
                ),
              ),
            );
            if (mounted && sent == true) {
              setState(() {
                page = 1;
                revision++;
              });
            }
          },
        ),
      ),
    ),
    body: ActivityResource<ActivityPage>(
      key: ValueKey('$page:$revision'),
      load: () => widget.api.complaints(page: page),
      builder: (data, reload) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextButton.icon(
            onPressed: reload,
            icon: const Icon(Icons.refresh),
            label: const Text('Tải lại'),
          ),
          if (data.items.isEmpty) const RunnerNotice('Bạn chưa có khiếu nại.'),
          ...data.items.map(
            (r) => RunnerListCard(
              title: r['title'] as String,
              icon: Icons.forum_outlined,
              subtitle: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${r['eventName']}'),
                  Text(complaintCategoryLabel(r['category'] as String?)),
                  const SizedBox(height: 6),
                  StatusPill(complaintStatus(r['status'])),
                ],
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ComplaintDetailScreen(
                    api: widget.api,
                    id: r['id'] as String,
                  ),
                ),
              ),
            ),
          ),
          ActivityPager(data: data, onPage: (v) => setState(() => page = v)),
        ],
      ),
    ),
  );
}

class ComplaintDetailScreen extends StatelessWidget {
  final RunnerActivityApi api;
  final String id;
  const ComplaintDetailScreen({super.key, required this.api, required this.id});
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(title: const Text('Chi tiết khiếu nại')),
    body: ActivityResource<Json>(
      load: () => api.complaint(id),
      builder: (r, reload) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextButton.icon(
            onPressed: reload,
            icon: const Icon(Icons.refresh),
            label: const Text('Cập nhật phản hồi'),
          ),
          RunnerPanel(
            title: r['title'] as String,
            children: [
              StatusPill(complaintStatus(r['status'])),
              infoLine('Giải', r['eventName'] as String?),
              infoLine('Cự ly', r['distanceName'] as String?),
              infoLine(
                'Danh mục',
                complaintCategoryLabel(r['category'] as String?),
              ),
              infoLine('Nội dung', r['content'] as String?),
              infoLine(
                'Ngày gửi',
                localTime(
                  DateTime.tryParse(r['createdAtUtc']?.toString() ?? ''),
                ),
              ),
              for (final (index, link)
                  in ((r['evidenceLinks'] as List?) ?? []).indexed)
                OutlinedButton.icon(
                  onPressed: () => openExternal(context, link as String),
                  icon: const Icon(Icons.attachment),
                  label: Text('Bằng chứng ${index + 1}'),
                ),
            ],
          ),
          for (final (title, key) in [
            ('Minh chứng BTC chuyển tiền', 'paymentEvidenceLinks'),
            ('Minh chứng VĐV báo chưa nhận tiền', 'disputeEvidenceLinks'),
          ])
            if ((r[key] as List? ?? []).isNotEmpty)
              RunnerPanel(
                title: title,
                children: [
                  for (final (index, link) in (r[key] as List).indexed)
                    OutlinedButton.icon(
                      onPressed: () => openExternal(context, link as String),
                      icon: const Icon(Icons.attachment),
                      label: Text('Bằng chứng ${index + 1}'),
                    ),
                ],
              ),
          RunnerPanel(
            title: 'Phản hồi từ BTC',
            children: [
              Text(r['responseContent'] as String? ?? 'Chưa có phản hồi.'),
            ],
          ),
        ],
      ),
    ),
  );
}

class CreateComplaintScreen extends StatefulWidget {
  final RunnerActivityApi api;
  final RunnerRepository repository;
  final Registration? initial;
  final String? initialEventId, initialDistanceId;
  const CreateComplaintScreen({
    super.key,
    required this.api,
    required this.repository,
    this.initial,
    this.initialEventId,
    this.initialDistanceId,
  });
  @override
  State<CreateComplaintScreen> createState() => _CreateComplaintScreenState();
}

class _CreateComplaintScreenState extends State<CreateComplaintScreen> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController(),
      content = TextEditingController(),
      evidence = TextEditingController();
  Registration? selected;
  String? category;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    title.dispose();
    content.dispose();
    evidence.dispose();
    super.dispose();
  }

  List<String> get links =>
      evidence.text.split(RegExp(r'\s+')).where((v) => v.isNotEmpty).toList();
  Future<List<Registration>> load() async {
    final rows = (await widget.repository.registrations())
        .where(
          (r) =>
              ['confirmed', 'finished'].contains(r.status.toLowerCase()) &&
              (widget.initialEventId == null ||
                  r.eventId == widget.initialEventId) &&
              (widget.initialDistanceId == null ||
                  r.distanceId == widget.initialDistanceId) &&
              (widget.initial == null || r.eventId == widget.initial!.eventId),
        )
        .toList();
    selected =
        rows.where((r) => r.id == selected?.id).firstOrNull ??
        rows.where((r) => r.id == widget.initial?.id).firstOrNull ??
        rows.firstOrNull;
    return rows;
  }

  Future<void> attach() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (links.length >= 5) {
        throw Exception('Chỉ được đính kèm tối đa 5 bằng chứng.');
      }
      final url = await uploadEvidence(widget.repository);
      if (!mounted || url == null) return;
      evidence.text = [...links, url].join('\n');
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send() async {
    if (busy || selected == null || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.createComplaint(
        selected!,
        title.text,
        content.text,
        links,
        category: category!,
      );
      if (mounted) {
        activityMessage(context, 'Đã gửi khiếu nại.');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(title: const Text('Gửi khiếu nại')),
    body: ActivityResource<List<Registration>>(
      load: load,
      builder: (rows, reload) {
        if (rows.isEmpty) {
          return const Center(
            child: RunnerNotice(
              'Chỉ có thể gửi khiếu nại cho cự ly bạn đã được xác nhận hoặc đã hoàn thành.',
            ),
          );
        }
        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Form(
                    key: form,
                    child: Column(
                      children: [
                        RunnerPanel(
                          title: 'Nội dung khiếu nại',
                          children: [
                            DropdownButtonFormField<String>(
                              initialValue: selected?.id,
                              isExpanded: true,
                              decoration: AppTheme.formField('Giải / cự ly'),
                              items: rows
                                  .map(
                                    (r) => DropdownMenuItem(
                                      value: r.id,
                                      child: Text(
                                        '${r.eventName} · ${r.distanceLabel}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: busy
                                  ? null
                                  : (v) => setState(
                                      () => selected = rows.firstWhere(
                                        (r) => r.id == v,
                                      ),
                                    ),
                            ),
                            const SizedBox(height: 16),
                            DropdownButtonFormField<String>(
                              key: const Key('complaint-category'),
                              initialValue: category,
                              isExpanded: true,
                              decoration: AppTheme.formField(
                                'Danh mục khiếu nại',
                              ),
                              items: complaintCategories.entries
                                  .map(
                                    (entry) => DropdownMenuItem(
                                      value: entry.key,
                                      child: Text(
                                        entry.value,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: busy
                                  ? null
                                  : (value) => setState(() => category = value),
                              validator: (value) => value == null
                                  ? 'Vui lòng chọn danh mục khiếu nại.'
                                  : null,
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Khiếu nại này gửi tới BTC. Vấn đề an toàn, lừa đảo hoặc thông tin sai gửi qua Báo cáo vi phạm giải; lỗi thanh toán gửi yêu cầu hoàn tiền trong Lịch sử thanh toán. Khiếu nại ảnh gửi tại chi tiết ảnh.',
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: title,
                              enabled: !busy,
                              maxLength: 200,
                              decoration: AppTheme.formField('Tiêu đề'),
                              validator: (v) => v!.trim().isEmpty
                                  ? 'Vui lòng nhập tiêu đề.'
                                  : null,
                            ),
                            TextFormField(
                              controller: content,
                              enabled: !busy,
                              maxLength: 2000,
                              minLines: 4,
                              maxLines: 8,
                              decoration: AppTheme.formField('Nội dung'),
                              validator: (v) => v!.trim().isEmpty
                                  ? 'Vui lòng nhập nội dung.'
                                  : null,
                            ),
                          ],
                        ),
                        RunnerPanel(
                          title: 'Bằng chứng',
                          children: [
                            TextFormField(
                              controller: evidence,
                              enabled: !busy,
                              minLines: 2,
                              maxLines: 6,
                              decoration: AppTheme.formField(
                                'Bằng chứng (1–5 liên kết)',
                                helperText:
                                    'Mỗi liên kết HTTP/HTTPS trên một dòng.',
                              ),
                              validator: (_) {
                                if (links.isEmpty || links.length > 5) {
                                  return 'Cần từ 1 đến 5 bằng chứng.';
                                }
                                return links.any((l) {
                                      final u = Uri.tryParse(l);
                                      return u == null ||
                                          ![
                                            'http',
                                            'https',
                                          ].contains(u.scheme) ||
                                          u.host.isEmpty;
                                    })
                                    ? 'Liên kết phải là HTTP/HTTPS hợp lệ.'
                                    : null;
                              },
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: busy ? null : attach,
                              icon: const Icon(Icons.attach_file),
                              label: const Text('Tải file bằng chứng'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            RunnerActionBar(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        error!,
                        style: const TextStyle(color: AppColors.error),
                      ),
                    ),
                  FilledButton(
                    style: AppTheme.primaryAction,
                    onPressed: busy ? null : send,
                    child: Text(busy ? 'Đang xử lý…' : 'Gửi khiếu nại'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
