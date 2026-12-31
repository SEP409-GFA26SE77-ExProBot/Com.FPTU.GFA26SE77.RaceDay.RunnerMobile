import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/errors/app_exceptions.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../data/registration_draft_store.dart';
import '../../data/registration_groups_api.dart';
import '../../domain/profile_completeness.dart';
import '../../domain/registration_group.dart';
import '../../domain/runner_models.dart';
import '../../domain/runner_repository.dart';
import '../widgets/runner_widgets.dart';
import '../widgets/pledge_widgets.dart';
import '../widgets/profile_incomplete_panel.dart';
import '../widgets/runner_terms_links.dart';
import 'payment_screen.dart';
import 'registration_form_screen.dart';

class GroupRegistrationScreen extends StatefulWidget {
  final RaceDetail race;
  final UserEntity user;
  final RunnerRepository repository;
  final RegistrationGroupsApi? api;
  const GroupRegistrationScreen({
    super.key,
    required this.race,
    required this.user,
    required this.repository,
    this.api,
  });
  @override
  State<GroupRegistrationScreen> createState() =>
      _GroupRegistrationScreenState();
}

class _GroupRegistrationScreenState extends State<GroupRegistrationScreen> {
  late final api =
      widget.api ?? RegistrationGroupsApi(token: widget.user.token);
  late final drafts = RegistrationDraftStore(
    widget.user.id ?? widget.user.username,
    'group_${widget.race.id}',
  );
  final scroll = ScrollController();
  final counts = <String, int>{};
  List<Json> members = [];
  RegistrationGroup? savedGroup;
  bool loading = true,
      ready = false,
      busy = false,
      includeSelf = true,
      selfRegistered = false;
  bool reviewing = false, liability = false, terms = false, uncertain = false;
  String? selfDistanceId, error;

  /// Hồ sơ của trưởng nhóm còn thiếu gì. Đơn đã tạo thì vẫn thanh toán tiếp được.
  List<String> missingProfile = [];
  bool get blocked => savedGroup == null && missingProfile.isNotEmpty;
  int get total => counts.values.fold(0, (a, b) => a + b);
  double get amount => widget.race.distances.fold(
    0,
    (a, d) => a + (counts[d.id] ?? 0) * d.estimatedPrice,
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  /// Câu báo nằm đầu trang, nút thanh toán ở cuối: cuộn lên để VĐV thấy.
  void _fail(String message) {
    setState(() => error = message);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final registrations = await widget.repository.registrations();
      missingProfile = missingProfileLabels(
        (await widget.repository.profile()).fields,
      );
      final draft = await drafts.read();
      selfRegistered = registrations.any(
        (r) =>
            r.eventId == widget.race.id &&
            !r.isProxy &&
            !['cancelled', 'rejected'].contains(r.status),
      );
      final pending = registrations
          .where(
            (r) =>
                r.eventId == widget.race.id &&
                r.groupId != null &&
                r.status == 'pending_payment',
          )
          .firstOrNull;
      final groupId = pending?.groupId ?? draft?['groupId'] as String?;
      if (groupId != null) {
        final group = await api.get(groupId);
        if (group.status != 'cancelled') savedGroup = group;
      }
      if (draft != null && savedGroup == null) {
        counts.addAll(
          Map<String, dynamic>.from(
            draft['counts'] as Map? ?? {},
          ).map((k, v) => MapEntry(k, (v as num).toInt())),
        );
        members = (draft['members'] as List? ?? [])
            .map((m) => Map<String, dynamic>.from(m as Map))
            .toList();
        includeSelf = draft['includeSelf'] == true;
        selfDistanceId = draft['selfDistanceId'] as String?;
        reviewing = members.isNotEmpty;
        uncertain = draft['uncertain'] == true;
      }
      if (selfRegistered) includeSelf = false;
      ready = true;
    } catch (e) {
      error = e.toString();
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _save() => drafts.save({
    'counts': counts,
    'members': members,
    'includeSelf': includeSelf,
    'selfDistanceId': selfDistanceId,
    'uncertain': uncertain,
    if (savedGroup != null) 'groupId': savedGroup!.id,
  });

  Future<void> _chooseMembers() async {
    if (total < 2 || total > 10) {
      setState(() => error = 'Nhóm cần từ 2 đến 10 người.');
      return;
    }
    final chosen = widget.race.distances
        .where((d) => (counts[d.id] ?? 0) > 0)
        .toList();
    final selfId = includeSelf ? selfDistanceId ?? chosen.first.id : null;
    final remaining = Map<String, int>.from(counts);
    final slots = <Json>[];
    if (selfId != null) {
      slots.add({'distanceId': selfId, 'isSelf': true});
      remaining[selfId] = (remaining[selfId] ?? 0) - 1;
    }
    for (final d in chosen) {
      for (var i = 0; i < (remaining[d.id] ?? 0); i++) {
        slots.add({'distanceId': d.id, 'isSelf': false});
      }
    }
    final previous = List<Json>.from(members);
    members = slots.map((slot) {
      final i = previous.indexWhere(
        (m) =>
            m['distanceId'] == slot['distanceId'] &&
            m['isSelf'] == slot['isSelf'],
      );
      return i < 0 ? slot : previous.removeAt(i);
    }).toList();
    setState(() {
      selfDistanceId = selfId;
      reviewing = true;
      error = null;
    });
    await _save();
  }

  Future<void> _edit(int index) async {
    final member = members[index];
    final distance = widget.race.distances.firstWhere(
      (d) => d.id == member['distanceId'],
    );
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await Navigator.push<Json>(
        context,
        MaterialPageRoute(
          builder: (_) => RegistrationFormScreen(
            race: widget.race,
            distance: distance,
            user: widget.user,
            repository: widget.repository,
            groupMember: member,
            memberNumber: index + 1,
            groupMembers: members,
            groupsApi: api,
          ),
        ),
      );
      if (data == null) return;
      final next = {...data, 'isSelf': member['isSelf'] == true};
      next.remove('paymentTermsAccepted');
      next.remove('liabilityAccepted');
      next.remove('bibName');
      // Keep the edited data when the server rejects a CCCD or the connection fails.
      members[index] = next;
      members[index].remove('_checked');
      await _save();
      // Số giấy tờ lấy từ hồ sơ của thành viên thì bước tra email đã kiểm.
      if (!lockedMemberFields(next).containsKey('idNumber')) {
        final id = normalizeGroupIdNumber(next['idNumber'] as String);
        if (members.indexed.any(
          (entry) =>
              entry.$1 != index &&
              normalizeGroupIdNumber(entry.$2['idNumber']?.toString() ?? '') ==
                  id,
        )) {
          throw Exception('CCCD của người ${index + 1} bị trùng trong nhóm.');
        }
        final message = await api.checkMember(widget.race.id, next);
        if (message != null) throw Exception('Người ${index + 1}: $message');
      }
      members[index]['_checked'] = true;
      await _save();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _pay() async {
    final group = savedGroup!;
    final outcome = await Navigator.push<PaymentOutcome>(
      context,
      MaterialPageRoute(
        builder: (_) => PaymentScreen(
          repository: widget.repository,
          registrationId: group.members.first.id,
          user: widget.user,
          groupsApi: api,
          groupId: group.id,
        ),
      ),
    );
    if (!mounted) return;
    if (outcome == PaymentOutcome.cancelled || outcome == PaymentOutcome.paid) {
      await drafts.clear();
      if (mounted) Navigator.pop(context);
    }
  }

  Future<void> _submit() async {
    if (busy) return;
    if (savedGroup != null) {
      await _pay();
      return;
    }
    final invalid = validateGroupMembers(members);
    if (invalid != null ||
        members.any((m) => m['_checked'] != true) ||
        !liability ||
        !terms) {
      _fail(
        invalid ??
            (members.any((m) => m['_checked'] != true)
                ? 'Vui lòng hoàn tất và kiểm tra thông tin từng người.'
                : 'Vui lòng chấp nhận điều khoản trách nhiệm và thanh toán.'),
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      // A lost create response must be reconciled before another group can be submitted.
      if (uncertain) {
        final pending = (await widget.repository.registrations())
            .where(
              (r) =>
                  r.eventId == widget.race.id &&
                  r.groupId != null &&
                  r.status == 'pending_payment',
            )
            .firstOrNull;
        if (pending == null) {
          throw Exception(
            'Chưa xác định được kết quả tạo nhóm. Hãy kiểm tra danh sách vé trước khi tạo đơn khác.',
          );
        }
        savedGroup = await api.get(pending.groupId!);
      } else {
        final fresh = await widget.repository.event(widget.race.id);
        if (!fresh.acceptsNow) throw Exception(fresh.registrationMessage);
        for (final d in fresh.distances) {
          if (d.capacity > 0 &&
              (counts[d.id] ?? 0) > d.capacity - d.registered) {
            throw Exception('Cự ly ${d.name} không còn đủ chỗ cho nhóm.');
          }
        }
        for (final m in members) {
          if (lockedMemberFields(m).containsKey('idNumber')) continue;
          final message = await api.checkMember(widget.race.id, m);
          if (message != null) throw Exception(message);
        }
        uncertain = true;
        await _save();
        try {
          savedGroup = await api.create(
            widget.race.id,
            members.map(groupMemberInput).toList(),
          );
        } catch (e) {
          // Validation responses are definitive; a network timeout may have committed.
          if (e is AppException &&
              e.statusCode != null &&
              e.statusCode! >= 400 &&
              e.statusCode! < 500) {
            uncertain = false;
          }
          await _save();
          rethrow;
        }
      }
      uncertain = false;
      await _save();
      if (mounted) await _pay();
    } catch (e) {
      // Hồ sơ trưởng nhóm vừa thành chưa đủ: nạp lại để hiện các mục còn thiếu.
      if (isProfileIncomplete(e) && mounted) await _load();
      if (mounted && !blocked) _fail(e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _memberName(int i) {
    final name =
        lockedMemberFields(members[i])['fullName'] ??
        members[i]['fullName']?.toString() ??
        '';
    return name.isEmpty ? 'Người ${i + 1}' : name;
  }

  @override
  Widget build(BuildContext context) {
    final chosen = widget.race.distances
        .where((d) => (counts[d.id] ?? 0) > 0)
        .toList();
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: AppColors.surfaceMuted,
        appBar: AppBar(title: const Text('Đăng ký nhóm')),
        bottomNavigationBar: loading || blocked
            ? null
            : RunnerActionBar(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${savedGroup == null ? "Tạm tính" : "Tổng thanh toán"}: ${money(savedGroup?.totalAmount ?? amount, savedGroup?.currency ?? "VND")}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      key: const Key('group-next'),
                      onPressed: busy || !ready
                          ? null
                          : savedGroup != null || reviewing
                          ? _submit
                          : _chooseMembers,
                      icon: Icon(
                        savedGroup != null || reviewing
                            ? Icons.qr_code_2
                            : Icons.arrow_forward,
                      ),
                      label: Text(
                        busy
                            ? 'Đang xử lý…'
                            : savedGroup != null
                            ? 'Xem đơn & thanh toán nhóm'
                            : reviewing
                            ? 'Thanh toán cả nhóm'
                            : 'Nhập thông tin $total người',
                      ),
                    ),
                  ],
                ),
              ),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 700),
                  child: ListView(
                    controller: scroll,
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (busy) const LinearProgressIndicator(),
                      if (error != null)
                        RunnerNotice(
                          error!,
                          onRetry: !reviewing && counts.isEmpty ? _load : null,
                        ),
                      RunnerPanel(
                        title: widget.race.name,
                        children: const [
                          Text(
                            'Đăng ký từ 2–10 người bằng email riêng, thanh toán một lần. Sau đó, ai đã có tài khoản RaceDay thấy vé ngay; người chưa có nhận link qua email để tạo tài khoản.',
                          ),
                        ],
                      ),
                      if (blocked)
                        ProfileIncompletePanel(
                          title: 'Hoàn thiện hồ sơ để đăng ký nhóm',
                          message:
                              'Trưởng nhóm cần có hồ sơ đầy đủ, kể cả khi không tham gia chạy. Hồ sơ của bạn còn thiếu:',
                          missing: missingProfile,
                          user: widget.user,
                          repository: widget.repository,
                          onReturn: _load,
                        )
                      else if (savedGroup != null)
                        RunnerPanel(
                          title: 'Đơn nhóm đã tạo',
                          children: [
                            Text(
                              '${savedGroup!.members.length} người · ${savedGroup!.status == "pending_payment" ? "Chờ thanh toán" : "Đã xử lý thanh toán"}',
                            ),
                            if (savedGroup!.heldUntil != null)
                              infoLine(
                                'Giữ chỗ đến',
                                localTime(savedGroup!.heldUntil),
                              ),
                            for (final m in savedGroup!.members)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(m.fullName),
                                subtitle: Text(
                                  '${m.distanceLabel} · ${m.statusLabel}',
                                ),
                              ),
                          ],
                        )
                      else if (!reviewing) ...[
                        RunnerPanel(
                          title: 'Chọn số người theo cự ly',
                          children: [
                            for (final d in widget.race.distances)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(d.name),
                                subtitle: Text(
                                  '${money(d.estimatedPrice, d.currency)} / người\n${d.capacity <= 0 ? "Không giới hạn" : "Còn ${d.capacity - d.registered} chỗ"}',
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Giảm ${d.name}',
                                      onPressed: (counts[d.id] ?? 0) <= 0
                                          ? null
                                          : () => setState(() {
                                              counts[d.id] = counts[d.id]! - 1;
                                              if (counts[d.id] == 0 &&
                                                  selfDistanceId == d.id) {
                                                selfDistanceId = null;
                                              }
                                            }),
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                      ),
                                    ),
                                    Text(
                                      '${counts[d.id] ?? 0}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Thêm ${d.name}',
                                      onPressed:
                                          total >= 10 ||
                                              (d.capacity > 0 &&
                                                  (counts[d.id] ?? 0) >=
                                                      d.capacity - d.registered)
                                          ? null
                                          : () => setState(
                                              () => counts[d.id] =
                                                  (counts[d.id] ?? 0) + 1,
                                            ),
                                      icon: const Icon(
                                        Icons.add_circle_outline,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        RunnerPanel(
                          title: 'Người đăng ký',
                          children: [
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Tôi cũng tham gia'),
                              subtitle: selfRegistered
                                  ? const Text(
                                      'Bạn đã có đăng ký trên giải. Nhóm chỉ gồm người được đăng ký hộ.',
                                    )
                                  : null,
                              value: includeSelf,
                              onChanged: selfRegistered
                                  ? null
                                  : (v) =>
                                        setState(() => includeSelf = v == true),
                            ),
                            if (includeSelf && chosen.isNotEmpty)
                              DropdownButtonFormField<String>(
                                key: ValueKey(
                                  'self-${selfDistanceId ?? chosen.first.id}',
                                ),
                                initialValue: selfDistanceId ?? chosen.first.id,
                                decoration: const InputDecoration(
                                  labelText: 'Cự ly của tôi',
                                ),
                                isExpanded: true,
                                items: chosen
                                    .map(
                                      (d) => DropdownMenuItem(
                                        value: d.id,
                                        child: Text(d.name),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) =>
                                    setState(() => selfDistanceId = v),
                              ),
                          ],
                        ),
                      ] else ...[
                        RunnerPanel(
                          title: 'Thông tin từng người',
                          children: [
                            for (var i = 0; i < members.length; i++)
                              ListTile(
                                key: Key('group-member-$i'),
                                contentPadding: EdgeInsets.zero,
                                leading: CircleAvatar(
                                  backgroundColor: AppColors.primaryLight,
                                  child: Text('${i + 1}'),
                                ),
                                title: Text(_memberName(i)),
                                subtitle: Text(
                                  '${widget.race.distances.firstWhere((d) => d.id == members[i]["distanceId"]).name} · ${members[i]["isSelf"] == true ? "Chính bạn" : "Đăng ký hộ"}',
                                ),
                                trailing: Icon(
                                  members[i]['_checked'] == true
                                      ? Icons.check_circle
                                      : Icons.edit_outlined,
                                  color: AppColors.primaryDark,
                                ),
                                onTap: busy ? null : () => _edit(i),
                              ),
                            TextButton(
                              onPressed: busy || uncertain
                                  ? null
                                  : () => setState(() => reviewing = false),
                              child: const Text('Đổi số người / cự ly'),
                            ),
                          ],
                        ),
                        RunnerPanel(
                          title: 'Xác nhận đăng ký nhóm',
                          children: [
                            const RunnerTermsLinks(),
                            PledgeCheckbox(
                              key: const Key('group-liability'),
                              value: liability,
                              pledge: groupPledge,
                              onChanged: busy
                                  ? null
                                  : (v) =>
                                        setState(() => liability = v == true),
                            ),
                            PledgeCheckbox(
                              key: const Key('group-terms'),
                              value: terms,
                              pledge: groupPaymentPledge,
                              onChanged: busy
                                  ? null
                                  : (v) => setState(() => terms = v == true),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
