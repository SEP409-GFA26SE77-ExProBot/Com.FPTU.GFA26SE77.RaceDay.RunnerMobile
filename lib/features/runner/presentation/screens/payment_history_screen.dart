import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/runner_models.dart';
import '../../domain/runner_repository.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/runner_widgets.dart';
import 'registration_detail_screen.dart';

String paymentStatus(dynamic value) => switch (value) {
  'pending' => 'Chờ thanh toán',
  'paid' => 'Đã thanh toán',
  'failed' => 'Thất bại',
  'cancelled' => 'Đã hủy',
  'expired' => 'Hết hạn',
  'refunded' => 'Đã hoàn tiền',
  _ => value.toString(),
};
String refundStatus(dynamic value) => switch (value) {
  'requested' => 'Chờ duyệt',
  'approved' => 'Đã duyệt — chờ chuyển khoản',
  'processing' => 'Đang xử lý',
  'refunded' => 'Đã hoàn tiền',
  'rejected' => 'Đã từ chối',
  _ => value.toString(),
};

class PaymentHistoryScreen extends StatefulWidget {
  final RunnerActivityApi api;
  final RunnerRepository repository;
  final UserEntity user;
  final String? paymentId;
  const PaymentHistoryScreen({
    super.key,
    required this.api,
    required this.repository,
    required this.user,
    this.paymentId,
  });
  @override
  State<PaymentHistoryScreen> createState() => _PaymentHistoryScreenState();
}

class _PaymentHistoryScreenState extends State<PaymentHistoryScreen> {
  int revision = 0;
  Future<(List<Json>, List<Json>)> load() async {
    final data = await Future.wait([
      widget.api.payments(),
      widget.api.refunds(),
    ]);
    final payments = data[0]
      ..sort(
        (a, b) => (b['createdAt'] ?? b['createdAtUtc'] ?? '')
            .toString()
            .compareTo((a['createdAt'] ?? a['createdAtUtc'] ?? '').toString()),
      );
    return (
      payments
          .where((p) => widget.paymentId == null || p['id'] == widget.paymentId)
          .toList(),
      data[1],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(title: const Text('Thanh toán và hoàn tiền')),
    body: ActivityResource<(List<Json>, List<Json>)>(
      key: ValueKey(revision),
      load: load,
      builder: (data, reload) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextButton.icon(
            onPressed: reload,
            icon: const Icon(Icons.refresh),
            label: const Text('Cập nhật giao dịch'),
          ),
          if (data.$1.isEmpty)
            RunnerNotice(
              widget.paymentId == null
                  ? 'Bạn chưa có giao dịch.'
                  : 'Không tìm thấy giao dịch được liên kết trong tài khoản của bạn.',
            ),
          ...data.$1.map((p) {
            final refund = data.$2
                .where((r) => r['paymentId'] == p['id'])
                .firstOrNull;
            final bank = refund?['bankAccount'] as Map?;
            final registrationId = p['registrationId'] as String?;
            final isGroup = p['purpose'] == 'registration_group';
            return RunnerPanel(
              title: money(
                p['amount'] as num?,
                p['currency'] as String? ?? 'VND',
              ),
              children: [
                StatusPill(paymentStatus(p['status'])),
                if (isGroup) infoLine('Loại giao dịch', 'Thanh toán cả nhóm'),
                infoLine('Giải', p['eventName'] as String?),
                infoLine('Cự ly', p['distanceName'] as String?),
                infoLine(
                  'Ngày tạo',
                  localTime(
                    DateTime.tryParse(
                      (p['createdAt'] ?? p['createdAtUtc'])?.toString() ?? '',
                    ),
                  ),
                ),
                infoLine('Mã giao dịch', p['id'] as String?),
                if (refund != null) ...[
                  const Divider(),
                  Text('Yêu cầu hoàn: ${refundStatus(refund['status'])}'),
                  infoLine('Lý do', refund['reason'] as String?),
                  infoLine('Số tiền đề nghị', money(refund['amount'] as num?)),
                  infoLine('Phản hồi', refund['rejectReason'] as String?),
                  if (bank != null) ...[
                    infoLine(
                      'Ngân hàng nhận hoàn',
                      bank['bankName'] as String?,
                    ),
                    infoLine('Số tài khoản', bank['accountNumber'] as String?),
                    infoLine(
                      'Tên chủ tài khoản',
                      bank['accountHolderName'] as String?,
                    ),
                  ],
                  if (refund['approvedAt'] != null)
                    infoLine(
                      'Duyệt lúc',
                      localTime(
                        DateTime.tryParse(refund['approvedAt'].toString()),
                      ),
                    ),
                  if (refund['transferredAt'] != null)
                    infoLine(
                      'Chuyển khoản lúc',
                      localTime(
                        DateTime.tryParse(refund['transferredAt'].toString()),
                      ),
                    ),
                  if (refund['status'] == 'requested')
                    OutlinedButton(
                      onPressed: () async {
                        final saved = await Navigator.push<bool>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => RefundScreen(
                              api: widget.api,
                              paymentId: p['id'] as String,
                              existingRefund: refund,
                              isGroup: isGroup,
                            ),
                          ),
                        );
                        if (mounted && saved == true) {
                          setState(() => revision++);
                        }
                      },
                      child: Text(
                        bank == null
                            ? 'Bổ sung tài khoản nhận hoàn'
                            : 'Sửa tài khoản nhận hoàn',
                      ),
                    ),
                  if (refund['status'] == 'approved')
                    const Text(
                      'Thông tin nhận tiền đã được chốt. Manager sẽ chuyển khoản và cập nhật biên nhận.',
                    ),
                  if ((refund['receiptUrl'] as String?)?.isNotEmpty == true)
                    TextButton.icon(
                      onPressed: () =>
                          openExternal(context, refund['receiptUrl'] as String),
                      icon: const Icon(Icons.receipt_long),
                      label: const Text('Xem biên nhận hoàn tiền'),
                    ),
                ],
                if (registrationId != null)
                  TextButton(
                    onPressed: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RegistrationDetailScreen(
                            registrationId: registrationId,
                            user: widget.user,
                            repository: widget.repository,
                          ),
                        ),
                      );
                      if (mounted) setState(() => revision++);
                    },
                    child: Text(
                      p['status'] == 'pending'
                          ? 'Tiếp tục / kiểm tra thanh toán'
                          : 'Xem đăng ký',
                    ),
                  ),
                if (p['status'] == 'paid' &&
                    (registrationId != null || isGroup) &&
                    (refund == null || refund['status'] == 'rejected'))
                  OutlinedButton(
                    onPressed: () async {
                      final sent = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RefundScreen(
                            api: widget.api,
                            paymentId: p['id'] as String,
                            repository: widget.repository,
                            isGroup: isGroup,
                          ),
                        ),
                      );
                      if (mounted && sent == true) setState(() => revision++);
                    },
                    child: Text(
                      isGroup
                          ? 'Yêu cầu hoàn cả nhóm'
                          : 'Yêu cầu hoàn do lỗi hệ thống',
                    ),
                  ),
              ],
            );
          }),
        ],
      ),
    ),
  );
}

class RefundScreen extends StatefulWidget {
  final RunnerActivityApi api;
  final String paymentId;
  final RunnerRepository? repository;
  final Json? existingRefund;
  final bool isGroup;
  const RefundScreen({
    super.key,
    required this.api,
    required this.paymentId,
    this.repository,
    this.existingRefund,
    this.isGroup = false,
  });
  @override
  State<RefundScreen> createState() => _RefundScreenState();
}

class _RefundScreenState extends State<RefundScreen> {
  final reason = TextEditingController(), evidence = TextEditingController();
  final bankName = TextEditingController();
  final accountNumber = TextEditingController();
  final accountHolderName = TextEditingController();
  bool get editingBank => widget.existingRefund != null;
  final form = GlobalKey<FormState>();
  bool busy = false;
  bool checking = false, loadingBanks = true;
  List<Json> banks = [];
  String? bankBin, verificationToken, bankError;
  bool get bankReady => verificationToken != null;

  Future<void> loadBanks() async {
    setState(() {
      loadingBanks = true;
      bankError = null;
    });
    try {
      final items = await widget.api.refundBanks();
      if (!mounted) return;
      setState(() {
        banks = items;
        if (!items.any((b) => b['bin'] == bankBin)) bankBin = null;
        if (items.isEmpty) bankError = 'Chưa có ngân hàng hỗ trợ.';
      });
    } catch (e) {
      if (mounted) setState(() => bankError = e.toString());
    } finally {
      if (mounted) setState(() => loadingBanks = false);
    }
  }

  void invalidateBank() {
    verificationToken = null;
    accountHolderName.clear();
    bankError = null;
  }

  Future<void> verifyBank() async {
    if (busy || checking || bankBin == null) return;
    setState(() {
      checking = true;
      invalidateBank();
    });
    try {
      final verified = await widget.api.verifyRefundBank(
        bankBin!,
        accountNumber.text,
      );
      if (!mounted) return;
      setState(() {
        bankName.text = verified['bankName'] as String;
        accountNumber.text = verified['accountNumber'] as String;
        accountHolderName.text = verified['accountHolderName'] as String;
        verificationToken = verified['verificationToken'] as String;
      });
    } catch (e) {
      if (mounted) setState(() => bankError = e.toString());
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  String? error;
  @override
  void initState() {
    super.initState();
    final bank = widget.existingRefund?['bankAccount'] as Map?;
    bankName.text = bank?['bankName'] as String? ?? '';
    accountNumber.text = bank?['accountNumber'] as String? ?? '';
    accountHolderName.text = bank?['accountHolderName'] as String? ?? '';
    bankBin = bank?['bin'] as String?;
    loadBanks();
  }

  @override
  void dispose() {
    reason.dispose();
    evidence.dispose();
    bankName.dispose();
    accountNumber.dispose();
    accountHolderName.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (busy || checking || !bankReady || !form.currentState!.validate()) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (editingBank) {
        await widget.api.saveRefundBankAccount(
          widget.existingRefund!['id'] as String,
          bin: bankBin!,
          verificationToken: verificationToken!,
          bankName: bankName.text,
          accountNumber: accountNumber.text,
          accountHolderName: accountHolderName.text,
        );
      } else {
        final links = evidence.text.trim();
        final text =
            reason.text.trim() + (links.isEmpty ? '' : '\n\nĐính kèm:\n$links');
        if (text.length > 1000) {
          throw Exception('Tổng nội dung và liên kết tối đa 1000 ký tự.');
        }
        await widget.api.requestRefund(
          widget.paymentId,
          text,
          bin: bankBin!,
          verificationToken: verificationToken!,
          bankName: bankName.text,
          accountNumber: accountNumber.text,
          accountHolderName: accountHolderName.text,
        );
      }
      if (mounted) {
        activityMessage(
          context,
          editingBank
              ? 'Đã lưu tài khoản nhận hoàn.'
              : 'Đã gửi yêu cầu. Chờ xác minh và duyệt.',
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> attach() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final links = evidence.text
          .split(RegExp(r'\s+'))
          .where((v) => v.isNotEmpty)
          .toList();
      if (links.length >= 3) throw Exception('Tối đa 3 bằng chứng.');
      final url = await uploadEvidence(widget.repository!);
      if (mounted && url != null) evidence.text = [...links, url].join('\n');
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(
      title: Text(
        editingBank
            ? 'Tài khoản nhận hoàn'
            : widget.isGroup
            ? 'Yêu cầu hoàn cả nhóm'
            : 'Yêu cầu hoàn tiền',
      ),
    ),
    body: ActivityResource<Json>(
      load: () => editingBank
          ? Future.value(widget.existingRefund!)
          : widget.api.refundQuote(widget.paymentId),
      builder: (quote, reload) => Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (!editingBank)
                  RunnerPanel(
                    title: 'Chính sách hoàn tiền',
                    children: [
                      Wrap(
                        spacing: 24,
                        children: [
                          infoLine(
                            'Đã thanh toán',
                            money(quote['paidAmount'] as num?),
                          ),
                          infoLine(
                            'Số tiền đề nghị',
                            money(
                              (quote['refundAmount'] ?? quote['amount'])
                                  as num?,
                            ),
                          ),
                        ],
                      ),
                      const Divider(),
                      Text(
                        quote['policyNote'] as String? ??
                            'Chỉ xem xét hoàn do lỗi hệ thống sau khi xác minh. Không hoàn vì lý do cá nhân.',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Manager duyệt yêu cầu rồi chuyển khoản riêng. Chỉ hiển thị đã hoàn tiền sau khi có xác nhận chuyển khoản kèm biên nhận. Vé/BIB sẽ bị hủy khi được duyệt.',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                      if (widget.isGroup)
                        const Text(
                          'Yêu cầu áp dụng cho toàn bộ nhóm. Khi được duyệt, tất cả vé/BIB của nhóm bị hủy và tiền hoàn về tài khoản do người mua giùm cung cấp.',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                    ],
                  ),
                Form(
                  key: form,
                  child: RunnerPanel(
                    title: editingBank
                        ? 'Tài khoản nhận hoàn tiền'
                        : 'Thông tin yêu cầu',
                    children: [
                      if (loadingBanks) const LinearProgressIndicator(),
                      DropdownButtonFormField<String>(
                        key: ValueKey(bankBin),
                        initialValue: banks.any((b) => b['bin'] == bankBin)
                            ? bankBin
                            : null,
                        isExpanded: true,
                        decoration: AppTheme.formField('Ngân hàng'),
                        items: banks
                            .map(
                              (b) => DropdownMenuItem<String>(
                                value: b['bin'] as String,
                                child: Text(
                                  b['name'] as String,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: busy || checking || loadingBanks
                            ? null
                            : (value) {
                                setState(() {
                                  bankBin = value;
                                  bankName.text =
                                      banks.firstWhere(
                                            (b) => b['bin'] == value,
                                          )['name']
                                          as String;
                                  invalidateBank();
                                });
                              },
                        validator: (v) =>
                            v == null ? 'Chọn ngân hàng nhận tiền.' : null,
                      ),
                      if (bankError != null) ...[
                        Text(
                          bankError!,
                          style: const TextStyle(color: AppColors.error),
                        ),
                        if (banks.isEmpty)
                          TextButton(
                            onPressed: loadingBanks || busy ? null : loadBanks,
                            child: const Text('Tải lại ngân hàng'),
                          ),
                      ],
                      TextFormField(
                        controller: accountNumber,
                        enabled: !busy && !checking,
                        maxLength: 19,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(invalidateBank),
                        decoration: AppTheme.formField('Số tài khoản'),
                        validator: (v) =>
                            !RegExp(r'^[0-9]{6,19}$').hasMatch((v ?? '').trim())
                            ? 'Số tài khoản gồm 6 đến 19 chữ số.'
                            : null,
                      ),
                      OutlinedButton(
                        onPressed:
                            busy ||
                                checking ||
                                loadingBanks ||
                                bankBin == null ||
                                !RegExp(
                                  r'^[0-9]{6,19}$',
                                ).hasMatch(accountNumber.text.trim())
                            ? null
                            : verifyBank,
                        child: Text(
                          checking ? 'Đang kiểm tra…' : 'Kiểm tra tài khoản',
                        ),
                      ),
                      TextFormField(
                        controller: accountHolderName,
                        readOnly: true,
                        decoration: AppTheme.formField('Tên chủ tài khoản'),
                      ),
                      Text(
                        bankReady
                            ? 'Đã xác minh tài khoản nhận hoàn tiền.'
                            : 'Kiểm tra tài khoản để tự điền tên chủ tài khoản trước khi gửi.',
                      ),
                      const Text(
                        'Thông tin nhận hoàn không thể sửa sau khi yêu cầu được duyệt.',
                      ),
                      if (!editingBank) ...[
                        TextFormField(
                          controller: reason,
                          enabled: !busy,
                          maxLength: 1000,
                          minLines: 4,
                          maxLines: 8,
                          decoration: AppTheme.formField('Mô tả lỗi hệ thống'),
                          validator: (v) => v!.trim().length < 20
                              ? 'Mô tả ít nhất 20 ký tự.'
                              : null,
                        ),
                        TextFormField(
                          controller: evidence,
                          enabled: !busy,
                          maxLength: 700,
                          minLines: 2,
                          maxLines: 5,
                          decoration: AppTheme.formField(
                            'Liên kết bằng chứng (không bắt buộc)',
                          ),
                          validator: (v) {
                            final links = v!
                                .split(RegExp(r'\s+'))
                                .where((l) => l.isNotEmpty);
                            return links.any((l) {
                                  final uri = Uri.tryParse(l);
                                  return uri == null ||
                                      !['http', 'https'].contains(uri.scheme) ||
                                      uri.host.isEmpty;
                                })
                                ? 'Nhập liên kết HTTP/HTTPS hợp lệ.'
                                : null;
                          },
                        ),
                        if (widget.repository != null)
                          OutlinedButton.icon(
                            onPressed: busy ? null : attach,
                            icon: const Icon(Icons.attach_file),
                            label: const Text('Tải file bằng chứng'),
                          ),
                      ],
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
                  onPressed: busy || checking || !bankReady ? null : send,
                  child: Text(
                    busy
                        ? 'Đang lưu…'
                        : editingBank
                        ? 'Lưu tài khoản nhận hoàn'
                        : 'Gửi yêu cầu xác minh',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
