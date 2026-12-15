import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../domain/runner_models.dart';
import '../../domain/ticket_entries.dart';
import 'runner_widgets.dart';

class GroupTicketCard extends StatefulWidget {
  final TicketEntry entry;
  final bool filtered;
  final ValueChanged<Registration> onOpen;
  const GroupTicketCard({
    super.key,
    required this.entry,
    required this.filtered,
    required this.onOpen,
  });
  @override
  State<GroupTicketCard> createState() => _GroupTicketCardState();
}

class _GroupTicketCardState extends State<GroupTicketCard> {
  final query = TextEditingController();
  late bool expanded = widget.filtered || widget.entry.matches.length <= 3;
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final members = widget.entry.members;
    final matches = widget.entry.matches;
    final lead = members.first;
    final cancelled = members.any((r) => r.eventCancelled);
    final unpaid = members
        .where((r) => r.status == 'pending_payment')
        .firstOrNull;
    final actions = matches.where((r) => ticketActionNeeded(r) != null).length;
    final ordered = [
      ...matches.where((r) => !r.isProxy),
      ...matches.where((r) => r.isProxy && ticketActionNeeded(r) != null),
      ...matches.where((r) => r.isProxy && ticketActionNeeded(r) == null),
    ];
    final shown = searchTicketMembers(ordered, query.text);
    final statuses = <String, int>{};
    final distances = <String, int>{};
    for (final r in members) {
      statuses.update(r.statusLabel, (n) => n + 1, ifAbsent: () => 1);
      final distance = r.distanceLabel.isEmpty
          ? 'Chưa có cự ly'
          : r.distanceLabel;
      distances.update(distance, (n) => n + 1, ifAbsent: () => 1);
    }
    return RunnerPanel(
      title: lead.eventName,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            StatusPill('Nhóm · ${members.length} người'),
            for (final s in statuses.entries) StatusPill('${s.value} ${s.key}'),
          ],
        ),
        const SizedBox(height: 10),
        Text(distances.entries.map((d) => '${d.key} × ${d.value}').join(' · ')),
        infoLine(
          'Tổng cả nhóm',
          money(groupTicketTotal(members), lead.currency),
        ),
        if (cancelled)
          const Text(
            'Giải đã bị BTC hủy. Mở vé từng thành viên để theo dõi hoàn tiền.',
          ),
        if (actions > 0)
          Text(
            '$actions thành viên cần xử lý',
            style: const TextStyle(
              color: AppColors.primaryDark,
              fontWeight: FontWeight.w700,
            ),
          ),
        if (!cancelled && unpaid != null)
          OutlinedButton.icon(
            onPressed: () => widget.onOpen(unpaid),
            icon: const Icon(Icons.payment_outlined),
            label: const Text('Thanh toán chung cả nhóm'),
          ),
        TextButton.icon(
          onPressed: () => setState(() => expanded = !expanded),
          icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
          label: Text(
            expanded ? 'Ẩn thành viên' : 'Xem thành viên (${matches.length})',
          ),
        ),
        if (expanded) ...[
          if (widget.filtered)
            Text('${matches.length}/${members.length} người khớp trạng thái'),
          TextField(
            controller: query,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Tìm thành viên theo tên hoặc BIB',
              prefixIcon: Icon(Icons.search),
            ),
          ),
          if (shown.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Không có thành viên phù hợp.'),
            ),
          for (final r in shown) ...[
            const Divider(),
            ListTile(
              key: ValueKey('group-member:${r.id}'),
              contentPadding: EdgeInsets.zero,
              onTap: () => widget.onOpen(r),
              title: Text(
                r.fullName,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              trailing: const Icon(Icons.chevron_right),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.isProxy ? 'Đăng ký hộ' : 'Vé của bạn'),
                  Text(
                    '${r.distanceLabel} · ${r.bib?.isNotEmpty == true ? "BIB ${r.bib}" : "Chưa có BIB"}',
                  ),
                  Text(r.statusLabel),
                  if (r.checkedInAt != null)
                    Text('Đã check-in · ${localTime(r.checkedInAt)}'),
                  if (r.status == 'rejected' &&
                      !r.eventCancelled &&
                      r.rejectionReason != null)
                    Text('Lý do: ${r.rejectionReason}'),
                  if (ticketActionNeeded(r) case final action?)
                    Text(
                      action,
                      style: const TextStyle(
                        color: AppColors.primaryDark,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  Text(
                    r.eventCancelled
                        ? 'Xem vé / Hoàn tiền'
                        : r.hasTicket
                        ? 'Xem vé'
                        : 'Xem chi tiết',
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }
}
