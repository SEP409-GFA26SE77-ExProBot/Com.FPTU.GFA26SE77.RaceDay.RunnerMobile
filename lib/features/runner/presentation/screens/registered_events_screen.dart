import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/registered_events.dart';
import '../../domain/runner_models.dart';
import '../../domain/runner_repository.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/runner_widgets.dart';
import 'event_detail_screen.dart';
import 'registration_detail_screen.dart';

typedef _RegisteredEvent = ({
  Registration registration,
  Json event,
  bool unavailable,
});

class RegisteredEventsScreen extends StatefulWidget {
  final UserEntity user;
  final RunnerRepository repository;
  final RunnerActivityApi api;
  const RegisteredEventsScreen({
    super.key,
    required this.user,
    required this.repository,
    required this.api,
  });
  @override
  State<RegisteredEventsScreen> createState() => _RegisteredEventsScreenState();
}

class _RegisteredEventsScreenState extends State<RegisteredEventsScreen> {
  final query = TextEditingController();
  String status = 'all';
  int page = 1;
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<List<_RegisteredEvent>> load() async {
    final registrations = preferredEventRegistrations(
      await widget.repository.registrations(),
    );
    if (registrations.isEmpty) return [];
    List<Json> catalog;
    try {
      catalog = await widget.api.events();
    } catch (_) {
      catalog = [];
    }
    final events = {for (final event in catalog) event['id']: event};
    final rows = await Future.wait(
      registrations.map((registration) async {
        final cached = events[registration.eventId];
        if (cached != null) {
          return (
            registration: registration,
            event: cached,
            unavailable: false,
          );
        }
        try {
          final event = await widget.repository.event(registration.eventId);
          return (
            registration: registration,
            event: <String, dynamic>{
              'id': event.id,
              'name': event.name,
              'location': event.location,
              'date': event.date,
              'bannerImage': event.banner,
            },
            unavailable: false,
          );
        } catch (_) {
          return (
            registration: registration,
            event: <String, dynamic>{
              'id': registration.eventId,
              'name': registration.eventName,
            },
            unavailable: true,
          );
        }
      }),
    );
    return rows..sort(
      (a, b) =>
          '${b.event['date'] ?? ''}'.compareTo('${a.event['date'] ?? ''}'),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Giải đã đăng ký')),
    body: ActivityResource<List<_RegisteredEvent>>(
      load: load,
      builder: (rows, reload) {
        final q = query.text.trim().toLowerCase();
        final filtered = rows
            .where(
              (row) =>
                  matchesRegisteredEvent(row.registration, status) &&
                  (q.isEmpty ||
                      '${row.event['name']} ${row.event['location'] ?? ''}'
                          .toLowerCase()
                          .contains(q)),
            )
            .toList();
        final totalPages = (filtered.length / 6).ceil().clamp(1, 1000000);
        final currentPage = page.clamp(1, totalPages);
        final visible = filtered.skip((currentPage - 1) * 6).take(6);
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: query,
              decoration: AppTheme.formField('Tìm theo tên giải hoặc địa điểm'),
              onChanged: (_) => setState(() => page = 1),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey(status),
              initialValue: status,
              isExpanded: true,
              decoration: AppTheme.formField('Trạng thái đăng ký'),
              items: [
                for (final entry in {
                  'all': 'Tất cả',
                  'pending_payment': 'Chờ thanh toán',
                  'pending_approval': 'Chờ duyệt',
                  'confirmed': 'Đã đăng ký',
                  'finished': 'Đã hoàn thành',
                  'rejected': 'Bị từ chối',
                  'cancelled': 'Đã hủy',
                }.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (value) => setState(() {
                status = value!;
                page = 1;
              }),
            ),
            TextButton.icon(
              onPressed: reload,
              icon: const Icon(Icons.refresh),
              label: const Text('Cập nhật danh sách'),
            ),
            Text('${filtered.length} / ${rows.length} giải'),
            if (filtered.isEmpty) ...[
              RunnerNotice(
                rows.isEmpty
                    ? 'Bạn chưa đăng ký giải nào.'
                    : 'Không có giải phù hợp với bộ lọc.',
              ),
              if (rows.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    query.clear();
                    status = 'all';
                    page = 1;
                  }),
                  child: const Text('Xóa bộ lọc'),
                ),
            ],
            for (final row in visible)
              RunnerPanel(
                title:
                    row.event['name'] as String? ?? row.registration.eventName,
                children: [
                  if ((row.event['bannerImage'] as String?)?.isNotEmpty == true)
                    SizedBox(
                      height: 160,
                      width: double.infinity,
                      child: ActivityImage(
                        row.event['bannerImage'] as String?,
                        fit: BoxFit.cover,
                      ),
                    ),
                  if ((row.registration.raceDate ?? row.event['date']) != null)
                    infoLine(
                      'Ngày tổ chức',
                      calendarDate(
                        row.registration.raceDate ??
                            row.event['date'] as String?,
                      ),
                    ),
                  infoLine('Địa điểm', row.event['location'] as String?),
                  StatusPill(row.registration.statusLabel),
                  if (row.registration.isProxy) const Text('Đăng ký hộ'),
                  if (row.unavailable)
                    const Text(
                      'Thông tin giải hiện không khả dụng. Bạn vẫn có thể xem vé.',
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RegistrationDetailScreen(
                                registrationId: row.registration.id,
                                user: widget.user,
                                repository: widget.repository,
                              ),
                            ),
                          );
                          if (context.mounted) reload();
                        },
                        child: const Text('Xem đăng ký / Vé'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => EventDetailScreen(
                              eventId: row.registration.eventId,
                              user: widget.user,
                              repository: widget.repository,
                            ),
                          ),
                        ),
                        child: const Text('Chi tiết giải'),
                      ),
                    ],
                  ),
                ],
              ),
            if (totalPages > 1)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Trang trước',
                    onPressed: currentPage > 1
                        ? () => setState(() => page = currentPage - 1)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text('Trang $currentPage / $totalPages'),
                  IconButton(
                    tooltip: 'Trang sau',
                    onPressed: currentPage < totalPages
                        ? () => setState(() => page = currentPage + 1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
          ],
        );
      },
    ),
  );
}
