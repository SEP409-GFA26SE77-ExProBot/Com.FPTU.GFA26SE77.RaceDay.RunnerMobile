import 'package:flutter/material.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/runner_models.dart';
import '../screens/payment_history_screen.dart';
import 'activity_widgets.dart';
import 'runner_widgets.dart';

class CancelledEventRefundPanel extends StatelessWidget {
  final Registration registration;
  final RunnerActivityApi api;
  const CancelledEventRefundPanel({
    super.key,
    required this.registration,
    required this.api,
  });

  @override
  Widget build(BuildContext context) => RunnerPanel(
    title: 'Giải đã bị BTC hủy',
    children: [
      infoLine('Lý do hủy', registration.eventCancellationReason),
      const Text(
        'Vé không còn hiệu lực. Tiền vé đã thanh toán được xử lý hoàn qua RaceDay.',
      ),
      ActivityResource<Json?>(
        load: () async => (await api.refunds())
            .where((r) => r['registrationId'] == registration.id)
            .firstOrNull,
        builder: (refund, reload) {
          final bank = refund?['bankAccount'] as Map?;
          final hasBank =
              (bank?['accountNumber'] as String?)?.isNotEmpty == true;
          final status = refund?['status'];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (refund == null)
                const Text(
                  'Chưa có yêu cầu hoàn tiền cho vé này. Vé chưa thanh toán hoặc miễn phí không có khoản hoàn; yêu cầu mới có thể đang được hệ thống xử lý.',
                )
              else ...[
                const Divider(),
                Text(
                  refund['refundPercent'] == 100
                      ? 'Hoàn 100% tiền vé'
                      : 'Yêu cầu hoàn tiền vé',
                ),
                infoLine('Số tiền hoàn', money(refund['amount'] as num?)),
                StatusPill(refundStatus(status)),
                if (hasBank) ...[
                  infoLine('Ngân hàng nhận hoàn', bank!['bankName'] as String?),
                  infoLine('Số tài khoản', bank['accountNumber'] as String?),
                  infoLine(
                    'Tên chủ tài khoản',
                    bank['accountHolderName'] as String?,
                  ),
                ],
                if (status == 'requested') ...[
                  Text(
                    hasBank
                        ? 'Đã có tài khoản nhận tiền. Chờ RaceDay duyệt yêu cầu hoàn.'
                        : 'Nhập tài khoản ngân hàng để RaceDay duyệt và chuyển khoản hoàn tiền.',
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final saved = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RefundScreen(
                            api: api,
                            paymentId: refund['paymentId'] as String,
                            existingRefund: refund,
                          ),
                        ),
                      );
                      if (context.mounted && saved == true) reload();
                    },
                    icon: const Icon(Icons.account_balance_outlined),
                    label: Text(
                      hasBank
                          ? 'Sửa tài khoản nhận hoàn'
                          : 'Nhập tài khoản nhận hoàn',
                    ),
                  ),
                ],
                if (status == 'approved' || status == 'processing')
                  const Text(
                    'Thông tin nhận tiền đã được chốt. RaceDay sẽ chuyển khoản và cập nhật biên nhận.',
                  ),
                if (status == 'refunded')
                  const Text('RaceDay đã chuyển khoản hoàn tiền cho vé này.'),
                if (status == 'rejected')
                  infoLine(
                    'Lý do từ chối hoàn tiền',
                    refund['rejectReason'] as String?,
                  ),
                for (final (field, label) in [
                  ('approvedAt', 'Duyệt lúc'),
                  ('transferredAt', 'Chuyển khoản lúc'),
                ])
                  if (refund[field] != null)
                    infoLine(
                      label,
                      localTime(DateTime.tryParse('${refund[field]}')),
                    ),
                if ((refund['receiptUrl'] as String?)?.isNotEmpty == true)
                  TextButton.icon(
                    onPressed: () =>
                        openExternal(context, refund['receiptUrl'] as String),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Xem biên nhận hoàn tiền'),
                  ),
              ],
              TextButton.icon(
                onPressed: reload,
                icon: const Icon(Icons.refresh),
                label: const Text('Cập nhật hoàn tiền'),
              ),
            ],
          );
        },
      ),
    ],
  );
}
