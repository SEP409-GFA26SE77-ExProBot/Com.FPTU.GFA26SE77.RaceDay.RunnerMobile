import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/runner_models.dart';
import '../../domain/prize_evidence.dart';
import '../screens/prize_evidence_screen.dart';
import 'prize_evidence_gallery.dart';
import '../screens/complaints_screen.dart';
import 'activity_widgets.dart';
import 'runner_widgets.dart';
import '../../domain/runner_repository.dart';

class PrizeAwardPanel extends StatefulWidget {
  final Registration registration;
  final RunnerActivityApi api;
  final RunnerRepository repository;
  final ValueChanged<Json> onChanged;
  const PrizeAwardPanel({
    super.key,
    required this.registration,
    required this.api,
    required this.repository,
    required this.onChanged,
  });
  @override
  State<PrizeAwardPanel> createState() => _PrizeAwardPanelState();
}

class _PrizeAwardPanelState extends State<PrizeAwardPanel> {
  bool busy = false;
  String? error;

  Future<Json> refreshPrize() async {
    final latest = await widget.repository.registration(widget.registration.id);
    final prize = latest.data['prize'];
    if (mounted) {
      widget.onChanged(prize is Map ? Json.from(prize) : <String, dynamic>{});
    }
    return prize is Map ? Json.from(prize) : <String, dynamic>{};
  }

  Future<void> evidence({bool dispute = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    final next = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => PrizeEvidenceScreen(
          api: widget.api,
          registrationId: widget.registration.id,
          dispute: dispute,
        ),
      ),
    );
    if (!mounted) return;
    if (next != null) {
      widget.onChanged(next);
      activityMessage(
        context,
        dispute
            ? 'Đã gửi báo cáo. Theo dõi phản hồi tại mục Khiếu nại.'
            : 'Đã xác nhận nhận tiền thưởng.',
      );
    }
    try {
      await refreshPrize();
    } catch (e) {
      if (mounted) setState(() => error = prizeEvidenceError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prize = widget.registration.data['prize'] as Map?;
    if (prize == null || prize.isEmpty || prize['status'] == 'not_eligible') {
      return const SizedBox.shrink();
    }
    final account = prize['bankAccountNumber'] as String? ?? '';
    final masked = account.length > 4
        ? '•••• ${account.substring(account.length - 4)}'
        : account;
    return RunnerPanel(
      title: switch (prize['status']) {
        'notified' => 'Bạn trúng giải',
        'paid' => 'BTC đã chuyển tiền thưởng',
        'not_received' => 'Đã báo chưa nhận được tiền',
        'received' => 'Đã nhận thưởng',
        _ => 'Giải thưởng của bạn',
      },
      children: [
        infoLine('Hạng giải', prize['title'] as String?),
        if ((prize['amount'] as num? ?? 0) > 0)
          infoLine('Tiền thưởng', money(prize['amount'] as num)),
        infoLine('Hiện vật', prize['reward'] as String?),
        if ((prize['amount'] as num? ?? 0) == 0)
          const Text('Giải hiện vật được trao tại lễ bế mạc.'),
        if (account.isNotEmpty) ...[
          infoLine('Tài khoản nhận thưởng', '${prize['bankName']} · $masked'),
          infoLine('Chủ tài khoản', prize['bankAccountHolder'] as String?),
        ],
        if (prize['paidAtUtc'] != null)
          infoLine(
            'BTC báo chuyển lúc',
            localTime(DateTime.tryParse('${prize['paidAtUtc']}')),
          ),
        if (prize['receivedAtUtc'] != null)
          infoLine(
            'Xác nhận nhận lúc',
            localTime(DateTime.tryParse('${prize['receivedAtUtc']}')),
          ),
        if (prize['status'] == 'notified')
          Text(
            account.isEmpty
                ? 'Nhập tài khoản ngân hàng để BTC chuyển tiền thưởng.'
                : 'Đã gửi tài khoản. Đang chờ BTC chuyển tiền.',
          ),
        if (prize['status'] == 'paid')
          const Text(
            'Kiểm tra tài khoản ngân hàng rồi xác nhận đã nhận đủ tiền.',
          ),
        if (prize['canSubmitBankAccount'] == true)
          OutlinedButton.icon(
            onPressed: busy || error != null
                ? null
                : () async {
                    final next = await Navigator.push<Json>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _PrizeBankScreen(
                          api: widget.api,
                          registrationId: widget.registration.id,
                          prize: Json.from(prize),
                        ),
                      ),
                    );
                    if (next != null && mounted) widget.onChanged(next);
                    if (!mounted) return;
                    try {
                      await refreshPrize();
                    } catch (e) {
                      if (mounted) {
                        setState(() => error = prizeEvidenceError(e));
                      }
                    }
                  },
            icon: const Icon(Icons.account_balance_outlined),
            label: Text(
              account.isEmpty
                  ? 'Nhập TK nhận tiền'
                  : 'Sửa tài khoản nhận thưởng',
            ),
          ),
        if ((prize['amount'] as num? ?? 0) > 0 &&
            prize['status'] == 'paid' &&
            prize['canConfirmReceived'] == true)
          FilledButton(
            onPressed: busy || error != null ? null : () => evidence(),
            child: Text(busy ? 'Đang xác nhận…' : 'Đã nhận đủ tiền thưởng'),
          ),
        if ((prize['amount'] as num? ?? 0) > 0 &&
            prize['canReportNotReceived'] == true)
          OutlinedButton(
            onPressed: busy || error != null
                ? null
                : () => evidence(dispute: true),
            child: const Text('Chưa nhận được tiền thưởng'),
          ),
        if (prize['status'] == 'not_received') ...[
          const Text(
            'Manager và BTC đang kiểm tra. Bạn vẫn có thể sửa tài khoản nếu nhập sai.',
          ),
          TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ComplaintsScreen(
                  api: widget.api,
                  repository: widget.repository,
                ),
              ),
            ),
            child: const Text('Theo dõi phản hồi tại Khiếu nại'),
          ),
        ],
        if ((prize['amount'] as num? ?? 0) > 0)
          PrizeEvidenceGallery(
            evidence: Json.from(prize),
            api: widget.api,
            refresh: refreshPrize,
          ),
        if (error != null)
          RunnerNotice(
            error!,
            onRetry: () async {
              try {
                await refreshPrize();
                if (mounted) setState(() => error = null);
              } catch (e) {
                if (mounted) setState(() => error = prizeEvidenceError(e));
              }
            },
          ),
      ],
    );
  }
}

class _PrizeBankScreen extends StatefulWidget {
  final RunnerActivityApi api;
  final String registrationId;
  final Json prize;
  const _PrizeBankScreen({
    required this.api,
    required this.registrationId,
    required this.prize,
  });
  @override
  State<_PrizeBankScreen> createState() => _PrizeBankScreenState();
}

class _PrizeBankScreenState extends State<_PrizeBankScreen> {
  late final account = TextEditingController(
    text: widget.prize['bankAccountNumber'] as String? ?? '',
  );
  final form = GlobalKey<FormState>();
  String? bin, bankName, holder, error;
  bool verified = false, checking = false, saving = false;
  bool get validNumber => RegExp(r'^\d{6,19}$').hasMatch(account.text.trim());

  @override
  void dispose() {
    account.dispose();
    super.dispose();
  }

  void invalidate() {
    verified = false;
    holder = null;
    error = null;
  }

  Future<void> verify() async {
    if (checking || saving || bin == null || !form.currentState!.validate()) {
      return;
    }
    setState(() {
      checking = true;
      invalidate();
    });
    try {
      final result = await widget.api.verifyPrizeBank(
        bin!,
        account.text.trim(),
      );
      final owner = (result['accountHolderName'] as String? ?? '').trim();
      if (owner.isEmpty) {
        throw Exception(
          'Chưa xác minh được tên chủ tài khoản. Vui lòng thử lại.',
        );
      }
      if (mounted) {
        setState(() {
          holder = owner;
          verified = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> save() async {
    if (!verified || saving || checking || !validNumber || bankName == null) {
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final next = await widget.api.submitPrizeBank(widget.registrationId, {
        'bankName': bankName,
        'accountNumber': account.text.trim(),
        'accountHolder': holder,
      });
      if (mounted) {
        activityMessage(context, 'Đã gửi tài khoản nhận thưởng cho BTC.');
        Navigator.pop(context, next);
      }
    } catch (e) {
      if (mounted && prizeEvidenceNeedsRefresh(e)) {
        activityMessage(context, prizeEvidenceError(e));
        Navigator.pop(context);
        return;
      }
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Tài khoản nhận tiền thưởng')),
      body: ActivityResource<List<Json>>(
        load: widget.api.prizeBanks,
        builder: (banks, reload) => Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              RunnerPanel(
                title: 'Nhận ${money(widget.prize['amount'] as num?)}',
                children: [
                  const Text(
                    'Chọn ngân hàng, nhập số tài khoản rồi xác minh tên chủ tài khoản trước khi gửi cho BTC.',
                  ),
                  if (banks.isEmpty)
                    RunnerNotice(
                      'Chưa tải được danh sách ngân hàng.',
                      onRetry: reload,
                    ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: bin,
                    isExpanded: true,
                    decoration: AppTheme.formField('Ngân hàng *'),
                    items: banks
                        .map(
                          (bank) => DropdownMenuItem(
                            value: bank['bin'] as String,
                            child: Text(
                              '${bank['name']}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: checking || saving
                        ? null
                        : (value) => setState(() {
                            bin = value;
                            bankName =
                                banks.firstWhere(
                                      (bank) => bank['bin'] == value,
                                    )['name']
                                    as String;
                            invalidate();
                          }),
                    validator: (value) =>
                        value == null ? 'Chọn ngân hàng.' : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: account,
                    enabled: !checking && !saving,
                    maxLength: 19,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: AppTheme.formField('Số tài khoản *'),
                    onChanged: (_) => setState(invalidate),
                    validator: (_) =>
                        validNumber ? null : 'Số tài khoản gồm 6–19 chữ số.',
                  ),
                  OutlinedButton(
                    onPressed: checking || saving || bin == null
                        ? null
                        : verify,
                    child: Text(
                      checking ? 'Đang xác minh…' : 'Xác minh tài khoản',
                    ),
                  ),
                  if (holder != null)
                    infoLine('Chủ tài khoản đã xác minh', holder),
                  if (verified)
                    const Text('Kiểm tra lại tên chủ tài khoản trước khi gửi.'),
                  if (error != null) RunnerNotice(error!),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: verified && !checking && !saving ? save : null,
                    child: Text(saving ? 'Đang lưu…' : 'Gửi cho BTC'),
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
