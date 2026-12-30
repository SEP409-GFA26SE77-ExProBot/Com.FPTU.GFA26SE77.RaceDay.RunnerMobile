import '../../../core/errors/app_exceptions.dart';

const prizeEvidenceGroups = {
  'paymentEvidenceLinks': 'BTC chuyển khoản',
  'receiptEvidenceLinks': 'VĐV nhận tiền',
  'disputeEvidenceLinks': 'Khiếu nại',
};

final _uploadPath = RegExp(
  r'^/api/v1/event/prize-evidence/[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$',
  caseSensitive: false,
);

bool isPrizeUploadPath(String value) => _uploadPath.hasMatch(value);

String? prizeEvidenceFileError(String name, int size) {
  if (size == 0) return 'Tệp ảnh trống.';
  if (size > 5 * 1024 * 1024) return 'Dung lượng mỗi ảnh tối đa 5 MB.';
  if (!RegExp(r'\.(jpe?g|png|webp)$', caseSensitive: false).hasMatch(name)) {
    return 'Chỉ hỗ trợ ảnh JPG, JPEG, PNG hoặc WEBP.';
  }
  return null;
}

void validatePrizeEvidence(List<String> links, {bool dispute = false}) {
  if ((!dispute && links.isEmpty) ||
      links.length > 5 ||
      links.toSet().length != links.length ||
      !links.every(isPrizeUploadPath)) {
    throw ArgumentError(
      'Chọn ${dispute ? 'tối đa' : 'từ 1 đến'} 5 ảnh minh chứng hợp lệ.',
    );
  }
}

bool prizeEvidenceNeedsRefresh(Object error) =>
    error is AppException &&
    ([404, 409].contains(error.statusCode) ||
        error.code == 'INVALID_PRIZE_STATUS');

bool prizeEvidenceNeedsReplacement(Object error) =>
    error is AppException &&
    ['INVALID_EVIDENCE', 'EVIDENCE_ACCESS_DENIED'].contains(error.code);

String prizeEvidenceError(Object error) {
  const messages = {
    'EVIDENCE_STORAGE_UNAVAILABLE':
        'Kho lưu trữ ảnh tạm thời không khả dụng. Vui lòng thử lại.',
    'RECEIPT_EVIDENCE_REQUIRED': 'Vui lòng đính kèm ảnh nhận tiền.',
    'INVALID_EVIDENCE':
        'Ảnh minh chứng không hợp lệ hoặc đã được sử dụng. Vui lòng chọn ảnh giao dịch mới.',
    'EVIDENCE_ACCESS_DENIED':
        'Bạn không có quyền sử dụng ảnh minh chứng này. Vui lòng chọn lại ảnh.',
    'INVALID_PRIZE_STATUS':
        'Trạng thái giải thưởng đã thay đổi. Vui lòng cập nhật lại vé.',
    'CONCURRENT_PRIZE_UPDATE':
        'Dữ liệu vừa được cập nhật. Vui lòng kiểm tra lại.',
  };
  if (error is AppException && messages.containsKey(error.code)) {
    return messages[error.code]!;
  }
  final message = error.toString();
  return RegExp(
        r'https?:|ticket=|x-amz-',
        caseSensitive: false,
      ).hasMatch(message)
      ? 'Không thể gửi minh chứng. Vui lòng thử lại.'
      : message;
}
