import '../../../core/errors/app_exceptions.dart';
import 'runner_models.dart';

const _fieldLabels = {
  'fullName': 'Họ tên',
  'phone': 'Số điện thoại',
  'dateOfBirth': 'Ngày sinh',
  'gender': 'Giới tính',
  'idNumber': 'Số CCCD hoặc hộ chiếu',
  'identityPhoto': 'Ảnh CCCD hoặc hộ chiếu',
};

/// Các mục hồ sơ còn thiếu để đăng ký giải và lấy mã QR check-in.
List<String> missingProfileLabels(Json profile) => [
  for (final field in profile['missingProfileFields'] as List? ?? const [])
    _fieldLabels[field] ?? '$field',
];

/// Máy chủ từ chối vì hồ sơ chưa đủ; câu báo của máy chủ nêu các mục còn thiếu.
bool isProfileIncomplete(Object error) =>
    error is AppException && error.code == 'PROFILE_INCOMPLETE';
