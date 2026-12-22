import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../domain/runner_models.dart';
import '../../domain/runner_repository.dart';
import '../../domain/ticket_entries.dart';
import '../widgets/runner_widgets.dart';
import '../widgets/group_ticket_card.dart';
import 'registration_detail_screen.dart';
import 'managed_groups_screen.dart';
import 'ticket_claim_screen.dart';

class RegistrationListScreen extends StatefulWidget {
  final UserEntity user;
  final RunnerRepository repository;
  const RegistrationListScreen({
    super.key,
    required this.user,
    required this.repository,
  });
  @override
  State<RegistrationListScreen> createState() => _RegistrationListScreenState();
}

class _RegistrationListScreenState extends State<RegistrationListScreen>
    with WidgetsBindingObserver {
  List<Registration> registrations = [];
  String? error;
  String status = 'all';
  bool loading = true;
  bool _refreshing = false, _hasLoaded = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true) {
      _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    if (_refreshing) return;
    _refreshing = true;
    setState(() {
      loading = !_hasLoaded;
      error = null;
    });
    try {
      registrations = await widget.repository.registrations();
      _hasLoaded = true;
    } catch (e) {
      error = _hasLoaded
          ? 'Chưa cập nhật được danh sách vé. Đang hiển thị thông tin gần nhất; vui lòng kiểm tra kết nối và thử lại.'
          : e.toString();
    } finally {
      _refreshing = false;
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _open(Registration r) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RegistrationDetailScreen(
          registrationId: r.id,
          user: widget.user,
          repository: widget.repository,
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null && !_hasLoaded) {
      return Center(child: RunnerNotice(error!, onRetry: _load));
    }
    final entries = buildTicketEntries(registrations, status: status);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 660),
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              if (error != null) RunnerNotice(error!, onRetry: _load),
              Text(
                'Vé của tôi',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ManagedGroupsScreen(
                            user: widget.user,
                            repository: widget.repository,
                          ),
                        ),
                      );
                      if (mounted) _load();
                    },
                    icon: const Icon(Icons.groups_outlined),
                    label: const Text('Nhóm tôi quản lý'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => TicketClaimScreen(user: widget.user),
                      ),
                    ),
                    icon: const Icon(Icons.mark_email_read_outlined),
                    label: const Text('Nhận vé từ email'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: status,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Trạng thái',
                  prefixIcon: const Icon(Icons.filter_list_rounded),
                  filled: true,
                  fillColor: AppColors.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                ),
                items: [
                  for (final value in const [
                    'all',
                    'pending_payment',
                    'pending_approval',
                    'confirmed',
                    'rejected',
                    'cancelled',
                    'running',
                    'finished',
                    'dnf',
                    'dns',
                    'dq',
                  ])
                    DropdownMenuItem(
                      value: value,
                      child: Text(
                        value == 'all'
                            ? 'Tất cả đăng ký'
                            : registrationStatusLabel(value),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => status = value!),
              ),
              const SizedBox(height: 12),
              if (entries.isEmpty)
                const RunnerNotice(
                  'Chưa có đăng ký phù hợp. Khám phá giải để bắt đầu hành trình của bạn.',
                )
              else ...[
                Text(
                  '${entries.fold<int>(0, (n, e) => n + e.matches.length)} đăng ký · ${entries.where((e) => e.members.length > 1).length} nhóm',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                for (final entry in entries)
                  if (entry.members.length > 1)
                    GroupTicketCard(
                      key: ValueKey('${entry.key}:$status'),
                      entry: entry,
                      filtered: status != 'all',
                      onOpen: _open,
                    )
                  else
                    _RegistrationCard(
                      registration: entry.members.single,
                      onTap: () => _open(entry.members.single),
                    ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RegistrationCard extends StatelessWidget {
  final Registration registration;
  final VoidCallback onTap;

  const _RegistrationCard({required this.registration, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = registration;
    final theme = Theme.of(context);
    final confirmed = r.status == 'confirmed';
    final checkedAt = r.checkedInAt;
    final (background, foreground) = switch (r.displayStatus) {
      'confirmed' ||
      'finished' => (AppColors.successBg, const Color(0xFF166534)),
      'pending_payment' ||
      'pending_approval' => (const Color(0xFFFFF7E3), const Color(0xFF8A4B10)),
      'running' => (const Color(0xFFEAF1FF), const Color(0xFF31589A)),
      'rejected' || 'dq' => (AppColors.errorBg, AppColors.error),
      _ => (AppColors.surfaceMuted, AppColors.textSecondary),
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        side: BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.eventName,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (r.isProxy) ...[
                  const SizedBox(height: 6),
                  StatusPill('Đăng ký hộ · ${r.fullName}'),
                ],
                if (r.distanceLabel.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    r.distanceLabel,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ],
                const SizedBox(height: 9),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: background,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Text(
                          r.statusLabel,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: foreground,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (confirmed)
                      Text(
                        checkedAt == null ? 'Chưa check-in' : 'Đã check-in',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: checkedAt == null
                              ? AppColors.textSecondary
                              : const Color(0xFF166534),
                        ),
                      ),
                    if (confirmed && checkedAt != null)
                      Text(
                        localTime(checkedAt),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                  ],
                ),
                const Divider(height: 20, color: AppColors.border),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        money(r.price, r.currency),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        confirmed ? 'Xem vé' : 'Xem chi tiết',
                        textAlign: TextAlign.end,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: AppColors.primaryDark,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: AppColors.primaryDark,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
