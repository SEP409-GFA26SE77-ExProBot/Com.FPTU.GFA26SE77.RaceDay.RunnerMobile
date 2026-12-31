import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../domain/runner_repository.dart';
import '../../data/registration_groups_api.dart';
import '../controllers/payment_controller.dart';
import '../widgets/runner_widgets.dart';
import 'registration_detail_screen.dart';
import 'managed_groups_screen.dart';

enum PaymentOutcome { paid, cancelled }

class PaymentScreen extends StatefulWidget {
  final RunnerRepository repository;
  final String registrationId;
  final UserEntity user;
  final RegistrationGroupsApi? groupsApi;
  final String? groupId;
  const PaymentScreen({
    super.key,
    required this.repository,
    required this.registrationId,
    required this.user,
    this.groupsApi,
    this.groupId,
  });
  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen>
    with WidgetsBindingObserver {
  late final PaymentController controller;
  Timer? _poll, _success;
  bool _active = true;
  @override
  void initState() {
    super.initState();
    controller = PaymentController(
      repository: widget.repository,
      registrationId: widget.registrationId,
      userId: widget.user.id ?? widget.user.username,
      groupId: widget.groupId,
      groupsApi:
          widget.groupsApi ?? RegistrationGroupsApi(token: widget.user.token),
    )..addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
    controller.refresh(prepareCheckout: true);
    _poll = Timer.periodic(const Duration(milliseconds: 3500), (_) {
      if (_active && ModalRoute.of(context)?.isCurrent == true) {
        controller.poll();
      }
    });
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (!controller.busy &&
        controller.verified &&
        controller.group == null &&
        controller.settled &&
        _success == null &&
        Navigator.canPop(context)) {
      _success = Timer(const Duration(milliseconds: 600), () {
        if (mounted) Navigator.pop(context, PaymentOutcome.paid);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) controller.refresh();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _success?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    controller.removeListener(_changed);
    controller.dispose();
    super.dispose();
  }

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hủy thanh toán?'),
        content: Text(
          controller.group == null
              ? 'Hủy đơn chưa thanh toán và xóa form để đăng ký lại. Nếu vừa chuyển tiền, hãy kiểm tra thanh toán trước.'
              : 'Hủy toàn bộ nhóm và nhả chỗ cho tất cả thành viên. Nếu vừa chuyển tiền, hãy kiểm tra thanh toán trước.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Hủy đơn'),
          ),
        ],
      ),
    );
    if (ok == true && await controller.cancel() && mounted) {
      Navigator.pop(context, PaymentOutcome.cancelled);
    }
  }

  Widget _transfer(String label, String? value, {String? copyValue}) {
    if (value == null || value.isEmpty) return const SizedBox.shrink();
    return Row(
      children: [
        Expanded(child: infoLine(label, value)),
        IconButton(
          tooltip: 'Sao chép $label',
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: copyValue ?? value));
            if (mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text('Đã sao chép $label')));
            }
          },
          icon: const Icon(Icons.copy, size: 20),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = controller.registration;
    final p = controller.payment;
    final pending =
        controller.orderPending && p != null && p.status == 'pending';
    final canCancel =
        controller.verified && controller.orderPending && p?.paid != true;
    final mock = controller.isMock && pending;
    final primaryButton = FilledButton.styleFrom(
      backgroundColor: AppColors.primaryDark,
      minimumSize: const Size(0, 48),
    );

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: const Text('Thanh toán VietQR')),
      bottomNavigationBar: r == null
          ? null
          : RunnerActionBar(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (controller.orderPending ||
                      (controller.group != null &&
                          !controller.settled &&
                          p?.paid == true))
                    FilledButton.icon(
                      style: primaryButton,
                      onPressed: controller.busy
                          ? null
                          : () => controller.refresh(prepareCheckout: true),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Kiểm tra thanh toán'),
                    )
                  else
                    FilledButton(
                      style: primaryButton,
                      onPressed: () => Navigator.pop(
                        context,
                        r.status == 'cancelled'
                            ? PaymentOutcome.cancelled
                            : PaymentOutcome.paid,
                      ),
                      child: Text(
                        controller.group == null
                            ? 'Về chi tiết đăng ký'
                            : 'Về danh sách vé',
                      ),
                    ),
                  if (!controller.orderPending)
                    TextButton(
                      onPressed: controller.busy
                          ? null
                          : () => controller.refresh(prepareCheckout: true),
                      child: const Text('Kiểm tra thanh toán'),
                    ),
                  if (canCancel)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.textSecondary,
                      ),
                      onPressed: controller.busy ? null : _cancel,
                      child: const Text('Hủy thanh toán'),
                    ),
                ],
              ),
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (controller.busy) const LinearProgressIndicator(),
              if (controller.error != null)
                RunnerNotice(
                  controller.error!,
                  onRetry: () => controller.refresh(),
                ),
              if (r != null) ...[
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.textPrimary,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.eventName,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        if (controller.group != null)
                          Text(
                            '${controller.group!.members.length} người · Một giao dịch cho cả nhóm',
                            style: const TextStyle(color: Color(0xFFDCE5F2)),
                          ),
                        if (controller.group == null &&
                            r.distanceLabel.isNotEmpty)
                          Text(
                            r.distanceLabel,
                            style: const TextStyle(color: Color(0xFFDCE5F2)),
                          ),
                        const SizedBox(height: 12),
                        const Text(
                          'Tổng thanh toán',
                          style: TextStyle(color: Color(0xFFDCE5F2)),
                        ),
                        Text(
                          money(
                            p?.amount ??
                                controller.group?.totalAmount ??
                                r.price,
                            p?.currency ?? r.currency,
                          ),
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        const SizedBox(height: 10),
                        StatusPill(
                          r.eventCancelled
                              ? 'Giải đã bị BTC hủy'
                              : controller.group == null
                              ? r.statusLabel
                              : controller.orderPending
                              ? 'Chờ thanh toán cả nhóm'
                              : controller.group!.status == 'cancelled'
                              ? 'Đã hủy nhóm'
                              : controller.settled
                              ? 'Đã xử lý thanh toán nhóm'
                              : 'Đang cập nhật vé',
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (controller.group != null) ...[
                  if (controller.group!.heldUntil != null)
                    infoLine(
                      'Giữ chỗ đến',
                      localTime(controller.group!.heldUntil),
                    ),
                  RunnerPanel(
                    title: 'Vé của từng thành viên',
                    children: [
                      for (final member in controller.group!.members)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(member.fullName),
                          subtitle: Text(
                            '${member.distanceLabel} · ${member.isProxy ? "Đăng ký hộ" : "Chính bạn"}\n${member.statusLabel}${member.bib == null ? "" : " · BIB ${member.bib}"}',
                          ),
                          trailing: member.requiresTicketClaim
                              ? null
                              : const Icon(Icons.chevron_right),
                          onTap:
                              member.status == 'pending_payment' ||
                                  member.requiresTicketClaim
                              ? null
                              : () async {
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => RegistrationDetailScreen(
                                        registrationId: member.id,
                                        user: widget.user,
                                        repository: widget.repository,
                                      ),
                                    ),
                                  );
                                  if (mounted) controller.refresh();
                                },
                        ),
                      if (controller.group!.members.any(
                        (m) => m.requiresTicketClaim,
                      )) ...[
                        const RunnerNotice(
                          'Ai đã có tài khoản RaceDay thấy vé ngay trong «Đăng ký của tôi». Người chưa có nhận link qua email để tạo tài khoản và nhận vé.',
                        ),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ManagedGroupsScreen(
                                user: widget.user,
                                repository: widget.repository,
                                api: widget.groupsApi,
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.groups_outlined),
                          label: const Text('Nhóm tôi quản lý'),
                        ),
                      ],
                    ],
                  ),
                ],
                if (controller.needsReconciliation)
                  const RunnerNotice(
                    'Đã nhận thanh toán, đăng ký đang cần xử lý. Vui lòng liên hệ Ban tổ chức và cung cấp mã đăng ký.',
                  ),
                if (r.eventCancelled && !r.requiresTicketClaim) ...[
                  const RunnerNotice(
                    'Giải đã bị BTC hủy. Xem chi tiết vé để theo dõi hoàn tiền.',
                  ),
                  OutlinedButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RegistrationDetailScreen(
                          registrationId: r.id,
                          user: widget.user,
                          repository: widget.repository,
                        ),
                      ),
                    ),
                    child: const Text('Xem hoàn tiền'),
                  ),
                ],
                if (!r.eventCancelled && r.status == 'pending_approval')
                  const RunnerNotice(
                    'Đã thanh toán — chờ BTC duyệt hồ sơ. Sau khi được duyệt, bạn có BIB và nút «Tôi muốn check-in» để hiện QR.',
                  ),
                if (!r.eventCancelled &&
                    r.status == 'confirmed' &&
                    !r.requiresTicketClaim)
                  const RunnerNotice(
                    'Vé đã có BIB. Khi đến quầy, mở chi tiết đăng ký và bấm «Tôi muốn check-in» để hiện QR.',
                  ),
                if (!r.eventCancelled &&
                    r.status == 'cancelled' &&
                    !controller.needsReconciliation)
                  const RunnerNotice('Đăng ký đã được hủy.'),
                if (mock) ...[
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Chế độ thử nghiệm — không chuyển tiền thật',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const Key('mock-pay'),
                    onPressed: controller.canPay
                        ? controller.testPayment
                        : null,
                    icon: const Icon(Icons.science_outlined),
                    label: const Text('Test thanh toán thành công'),
                  ),
                  const SizedBox(height: 10),
                ],
                if (pending && p.qrCode?.isNotEmpty == true)
                  RunnerPanel(
                    title: mock
                        ? 'Mã VietQR thử nghiệm'
                        : 'Quét mã để thanh toán',
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: QrImageView(
                              key: const Key('payment-qr'),
                              data: p.qrCode!,
                              backgroundColor: Colors.white,
                              padding: const EdgeInsets.all(12),
                            ),
                          ),
                        ),
                      ),
                      if (!mock)
                        const Text(
                          'Quét VietQR trong ứng dụng ngân hàng hoặc chuyển khoản theo thông tin bên dưới.',
                        ),
                      const Divider(color: AppColors.border),
                      _transfer('Chủ tài khoản', p.accountName),
                      _transfer('Số tài khoản', p.accountNumber),
                      _transfer('Mã ngân hàng (BIN)', p.bin),
                      _transfer(
                        'Số tiền (VND)',
                        money(p.amount, p.currency),
                        copyValue: p.amount.toStringAsFixed(0),
                      ),
                      _transfer('Nội dung chuyển khoản', p.transferDescription),
                    ],
                  ),
                if (pending &&
                    p.qrCode?.isNotEmpty != true &&
                    p.checkoutUrl != null)
                  FilledButton.icon(
                    style: primaryButton,
                    onPressed: controller.canPay
                        ? () => openExternal(context, p.checkoutUrl!)
                        : null,
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Mở PayOS'),
                  ),
                if (pending)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Đang chờ thanh toán · Tự động kiểm tra mỗi 3,5 giây.',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                  ),
                RunnerPanel(
                  title: 'Thông tin đơn',
                  children: [
                    infoLine('Runner', r.fullName),
                    infoLine('Mã đăng ký', r.id),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
