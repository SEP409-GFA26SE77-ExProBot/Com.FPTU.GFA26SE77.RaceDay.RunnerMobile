import 'registration_form_values.dart';
import 'runner_models.dart';

final _citizenId = RegExp(r'^\d{12}$');
final _passport = RegExp(r'^[A-Z0-9]{6,12}$', caseSensitive: false);

/// Câu báo khi số giấy tờ sai dạng; null khi đúng hoặc để trống. Chưa biết loại giấy tờ thì hộ chiếu
/// phải có chữ cái, vì dãy 9 số không phân biệt được với CMND.
String? identityNumberProblem(String idNumber, [String? documentType]) {
  final id = idNumber.trim();
  if (id.isEmpty) return null;
  final citizen = _citizenId.hasMatch(id);
  final passport = !citizen && _passport.hasMatch(id);
  if (documentType == 'cccd') {
    return citizen ? null : 'Số CCCD phải gồm 12 chữ số.';
  }
  if (documentType == 'passport') {
    return passport ? null : 'Số hộ chiếu gồm 6–12 chữ và số (VD: B1234567).';
  }
  return citizen || (passport && id.contains(RegExp('[A-Za-z]')))
      ? null
      : 'Số CCCD phải gồm 12 chữ số, hộ chiếu gồm 6–12 chữ và số (VD: B1234567). Không nhận CMND.';
}

/// Tên ảnh trong hồ sơ, ví dụ «CCCD của người giám hộ».
String identityDocumentLabel(Json profile) =>
    (profile['identityDocumentType'] == 'passport' ? 'hộ chiếu' : 'CCCD') +
    (profile['isGuardianDocument'] == true ? ' của người giám hộ' : '');

/// Dưới 14 tuổi chưa có giấy tờ thì dùng giấy tờ của người giám hộ.
bool canUseGuardianDocument(DateTime? dateOfBirth, {DateTime? today}) {
  if (dateOfBirth == null) return false;
  final now = today ?? DateTime.now();
  return DateTime(
    dateOfBirth.year + 14,
    dateOfBirth.month,
    dateOfBirth.day,
  ).isAfter(DateTime(now.year, now.month, now.day));
}

/// So thông tin đọc từ CCCD với form hồ sơ. Ô trống thì điền, ô khác thì sửa, ô giống thì giữ cách viết
/// của VĐV. `corrected` là các ô đã có giá trị và bị sửa.
({Map<String, String> values, Set<String> corrected}) applyCardFields(
  Map<String, String> form,
  Json card,
) {
  final fromCard = {
    'fullName': card['fullName']?.toString().trim() ?? '',
    'idNumber': card['idNumber']?.toString().trim() ?? '',
    'dateOfBirth': registrationBirthDate(card['dateOfBirth']),
    'gender': registrationGender(card['gender'], fromProfile: true) ?? '',
  };
  String plain(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  final values = <String, String>{};
  final corrected = <String>{};
  for (final MapEntry(key: field, value: next) in fromCard.entries) {
    final current = form[field] ?? '';
    if (next.isEmpty || plain(current) == plain(next)) continue;
    values[field] = next;
    if (current.trim().isNotEmpty) corrected.add(field);
  }
  return (values: values, corrected: corrected);
}
