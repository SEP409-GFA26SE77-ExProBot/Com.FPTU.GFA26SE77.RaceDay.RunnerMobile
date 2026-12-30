import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../domain/registration_form_rules.dart';

/// Một câu cam kết / xác nhận của VĐV: câu dẫn in đậm và từng điều được xác nhận.
class PledgeText extends StatelessWidget {
  final String lead;
  final List<String> items;
  const PledgeText(this.lead, this.items, {super.key});

  @override
  Widget build(BuildContext context) => DefaultTextStyle.merge(
    style: const TextStyle(
      color: AppColors.textSecondary,
      fontSize: 14,
      height: 1.45,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(lead, style: const TextStyle(fontWeight: FontWeight.w800)),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ExcludeSemantics(child: Text('•  ')),
                Expanded(child: Text(item)),
              ],
            ),
          ),
      ],
    ),
  );
}

class _PledgeBox extends StatelessWidget {
  final Widget child;
  final bool strong;
  const _PledgeBox({
    required this.child,
    this.strong = false,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Material(
      color: strong ? AppColors.errorBg : AppColors.surfaceMuted,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: strong ? AppColors.error : AppColors.border,
          width: strong ? 2 : 1,
        ),
      ),
      child: child,
    ),
  );
}

/// Ô tích xác nhận, chỉ tô lỗi khi chưa chấp nhận.
class PledgeCheckbox extends StatelessWidget {
  final bool value, invalid;
  final ValueChanged<bool?>? onChanged;
  final PledgeText pledge;
  const PledgeCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    required this.pledge,
    this.invalid = false,
  });

  @override
  Widget build(BuildContext context) => _PledgeBox(
    strong: invalid,
    child: CheckboxListTile(
      contentPadding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
      value: value,
      activeColor: AppColors.error,
      controlAffinity: ListTileControlAffinity.leading,
      onChanged: onChanged,
      title: pledge,
    ),
  );
}

PledgeText healthCommitPledge({bool isProxy = false}) {
  final who = isProxy ? 'Người này' : 'Tôi';
  return PledgeText('Tôi cam kết và chịu trách nhiệm về các nội dung sau: *', [
    if (isProxy) 'Người này đã đồng ý cho tôi đăng ký và khai báo thay.',
    'Toàn bộ thông tin cá nhân, sức khỏe và liên hệ khẩn cấp đã khai báo là đầy đủ, đúng sự thật.',
    '$who không mắc bệnh lý nào trong danh sách khai báo và đủ sức khỏe để thi đấu cự ly đã chọn.',
    '$who đã hiểu các rủi ro khi chạy bộ như chấn thương, kiệt sức, tai nạn và tự nguyện tham gia.',
    'Nếu che giấu hoặc khai báo sai, tôi tự chịu toàn bộ trách nhiệm về tai nạn, chi phí và thiệt hại phát sinh. $who có thể bị dừng thi đấu và không được hoàn tiền.',
  ]);
}

const _refundRule =
    'Vé chỉ được hoàn tiền khi hệ thống thu tiền sai hoặc giải bị BTC hủy. Mọi lý do khác đều không được hoàn.';

const paymentPledge = PledgeText('Tôi xác nhận trước khi thanh toán: *', [
  'Đã đọc và chấp nhận quy định của giải.',
  'Đã kiểm tra đúng giải, cự ly, số tiền và thông tin người tham gia.',
  _refundRule,
]);

const groupPaymentPledge =
    PledgeText('Tôi xác nhận trước khi thanh toán cho cả nhóm: *', [
      'Đã đọc và chấp nhận quy định của giải.',
      'Đã kiểm tra đúng giải, cự ly, số tiền và thông tin người tham gia.',
      'Đơn nhóm thanh toán một lần và không đổi người sau khi đã thanh toán.',
      _refundRule,
    ]);

/// Báo từ chối ngay khi tích bất kỳ bệnh lý nào (BE cũng chặn khi gửi đơn).
class MedicalRefusalNotice extends StatelessWidget {
  final List<String> codes;
  final bool inGroup;
  const MedicalRefusalNotice(this.codes, {super.key, this.inGroup = false});

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: _PledgeBox(
      strong: true,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: PledgeText('Không đủ điều kiện đăng ký', [
          'Đã khai báo: ${codes.where((c) => c != 'none').map((c) => medicalOptions[c] ?? c).join(', ')}.',
          'Vì an toàn, giải không nhận VĐV có bệnh lý hoặc tình trạng sức khỏe này.',
          if (inGroup)
            'Để đăng ký cho những người còn lại, quay lại và bấm «Đổi số người / cự ly» để bỏ người này.',
        ]),
      ),
    ),
  );
}
