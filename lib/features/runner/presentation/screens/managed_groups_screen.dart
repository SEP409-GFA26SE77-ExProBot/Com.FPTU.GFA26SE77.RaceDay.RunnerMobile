import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../data/registration_groups_api.dart';
import '../../domain/registration_group.dart';
import '../../domain/runner_repository.dart';
import '../widgets/runner_widgets.dart';
import '../widgets/activity_widgets.dart';
import 'payment_screen.dart';

class ManagedGroupsScreen extends StatefulWidget {
  final UserEntity user;
  final RunnerRepository repository;
  final RegistrationGroupsApi? api;
  const ManagedGroupsScreen({
    super.key,
    required this.user,
    required this.repository,
    this.api,
  });
  @override
  State<ManagedGroupsScreen> createState() => _ManagedGroupsScreenState();
}

class _ManagedGroupsScreenState extends State<ManagedGroupsScreen>
    with WidgetsBindingObserver {
  late final api =
      widget.api ?? RegistrationGroupsApi(token: widget.user.token);
  List<RegistrationGroup>? groups;
  String? error, sending;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true) {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final rows = await api.managed();
      if (mounted) {
        setState(() {
          groups = rows;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> _resend(String groupId, String memberId) async {
    setState(() => sending = memberId);
    try {
      await api.resend(groupId, memberId);
      if (mounted) activityMessage(context, 'Đã yêu cầu gửi lại link nhận vé.');
    } catch (e) {
      if (mounted) activityMessage(context, e.toString());
    }
    if (mounted) setState(() => sending = null);
  }

  Future<void> _pay(RegistrationGroup group) async {
    setState(() => sending = group.id);
    try {
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PaymentScreen(
            user: widget.user,
            repository: widget.repository,
            groupsApi: api,
            registrationId: group.members.first.id,
            groupId: group.id,
          ),
        ),
      );
      await _load();
    } catch (e) {
      if (mounted) activityMessage(context, e.toString());
    }
    if (mounted) setState(() => sending = null);
  }

  Widget _tag(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .08),
      border: Border.all(color: color.withValues(alpha: .25)),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Nhóm tôi quản lý')),
    body: RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (error != null) RunnerNotice(error!, onRetry: _load),
          if (groups == null && error == null)
            const Center(child: CircularProgressIndicator()),
          if (groups?.isEmpty == true)
            const RunnerNotice('Bạn chưa có nhóm nhận vé qua email.'),
          for (final group in groups ?? <RegistrationGroup>[])
            RunnerPanel(
              title: group.eventName,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _tag(
                      'Nhận vé ${group.members.where((m) => m.claimedAt != null).length}/${group.memberCount}',
                      Colors.blue.shade800,
                    ),
                    _tag(
                      'Nhận kit ${group.members.where((m) => m.kitCollectedAt != null).length}/${group.memberCount}',
                      Colors.deepPurple.shade700,
                    ),
                    _tag(
                      'Check-in ${group.members.where((m) => m.checkedInAt != null).length}/${group.memberCount}',
                      Colors.green.shade800,
                    ),
                  ],
                ),
                if (group.status == 'pending_payment')
                  FilledButton(
                    onPressed: sending != null ? null : () => _pay(group),
                    child: const Text('Tiếp tục thanh toán'),
                  ),
                for (final member in group.members) ...[
                  const Divider(height: 28),
                  Text(
                    member.fullName,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '${member.distanceLabel} · ${member.bib?.isNotEmpty == true ? 'BIB ${member.bib}' : 'Chưa có BIB'}',
                  ),
                  Text(
                    member.email,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _tag(
                        member.statusLabel,
                        member.status == 'pending_approval'
                            ? Colors.blue.shade800
                            : AppColors.textSecondary,
                      ),
                      if (member.ticketSuspended)
                        _tag('Vé tạm khóa', AppColors.error),
                      _tag(
                        member.claimedAt != null
                            ? 'Đã nhận vé'
                            : 'Chưa nhận vé',
                        member.claimedAt != null
                            ? Colors.blue.shade800
                            : AppColors.primaryDark,
                      ),
                      _tag(
                        member.kitCollectedAt != null
                            ? 'Đã nhận kit'
                            : 'Chưa nhận kit',
                        member.kitCollectedAt != null
                            ? Colors.deepPurple.shade700
                            : AppColors.textSecondary,
                      ),
                      _tag(
                        member.checkedInAt != null
                            ? 'Đã check-in'
                            : 'Chưa check-in',
                        member.checkedInAt != null
                            ? Colors.green.shade800
                            : AppColors.primaryDark,
                      ),
                    ],
                  ),
                  if ([
                        'pending_approval',
                        'confirmed',
                      ].contains(member.status) &&
                      member.claimedAt == null &&
                      !member.ticketSuspended)
                    OutlinedButton.icon(
                      onPressed: sending != null
                          ? null
                          : () => _resend(group.id, member.id),
                      icon: const Icon(Icons.mail_outline),
                      label: Text(
                        sending == member.id ? 'Đang gửi…' : 'Gửi lại link',
                      ),
                    ),
                ],
              ],
            ),
        ],
      ),
    ),
  );
}
