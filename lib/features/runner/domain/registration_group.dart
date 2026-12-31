import 'registration_form_rules.dart';
import 'registration_form_values.dart';
import 'runner_models.dart';

class RegistrationGroup {
  final Json data;
  RegistrationGroup(this.data);
  String get id => data['id'] as String;
  String get eventId => data['eventId'] as String;
  String get eventName => data['eventName'] as String? ?? 'Giải chạy';
  String get status => data['status'] as String;
  double get totalAmount => (data['totalAmount'] as num).toDouble();
  int get memberCount =>
      (data['memberCount'] as num?)?.toInt() ?? members.length;
  String get currency => data['currency'] as String? ?? 'VND';
  DateTime? get heldUntil =>
      DateTime.tryParse(data['slotHeldUntilUtc']?.toString() ?? '');
  List<Registration> get members => (data['members'] as List)
      .map((m) => Registration(Map<String, dynamic>.from(m as Map)))
      .toList();
}

String normalizeGroupIdNumber(String value) =>
    value.replaceAll(RegExp(r'[\s.\-]'), '').toUpperCase();

String _emailKey(Object? email) => email?.toString().trim().toLowerCase() ?? '';

/// Số thứ tự của người khác trong nhóm đang dùng [email]; null khi không trùng.
int? duplicateEmailNumber(List<Json> members, int number, String email) {
  for (final (i, member) in members.indexed) {
    if (i != number - 1 && _emailKey(member['email']) == _emailKey(email)) {
      return i + 1;
    }
  }
  return null;
}

/// Kết quả tra email nhận vé của người được đăng ký hộ.
class MemberLookup {
  /// Email không dùng được: câu báo dưới ô email.
  final String? error;
  final bool hasAccount;

  /// Ô lấy từ hồ sơ của thành viên, bị khóa. Giá trị để hiện, máy chủ đã che.
  final Map<String, String> locked;

  const MemberLookup._({
    this.error,
    this.hasAccount = false,
    this.locked = const {},
  });

  /// [selfNumber]: số thứ tự của trưởng nhóm khi người này cũng tham gia.
  factory MemberLookup.fromJson(Json data, {int? selfNumber}) {
    switch (data['status']) {
      case 'no_account':
        return const MemberLookup._();
      case 'found':
        final missing = data['missingFields'] as List? ?? const [];
        final shown = {
          'fullName': data['fullName'],
          'phone': data['phone'],
          'gender': genderLabels[registrationGender(data['gender'])],
          'dateOfBirth': data['dateOfBirth'],
          'idNumber': data['idNumber'],
        };
        return MemberLookup._(
          hasAccount: true,
          locked: {
            for (final MapEntry(key: field, :value) in shown.entries)
              if (value != null && '$value' != '' && !missing.contains(field))
                field: '$value',
          },
        );
      case 'already_registered':
        return const MemberLookup._(
          error: 'Người này đã có suất đăng ký trên giải.',
        );
      case 'self':
        return MemberLookup._(
          error: selfNumber == null
              ? 'Đây là email của bạn. Hãy chọn «Tôi cũng tham gia» để đăng ký cho mình.'
              : 'Email trùng với người $selfNumber trong nhóm.',
        );
      default:
        return const MemberLookup._(
          error: 'Không dùng được email này để nhận vé.',
        );
    }
  }
}

/// Ô lấy từ hồ sơ của một người trong nhóm đã lưu nháp.
Map<String, String> lockedMemberFields(Json member) =>
    Map<String, String>.from(member['_locked'] as Map? ?? const {});

/// Nội dung gửi khi tạo đơn: bỏ các khóa chỉ dùng trong app (bắt đầu bằng `_`) và lời cam kết đã xác nhận.
Json groupMemberInput(Json member) => Json.from(member)
  ..removeWhere((key, _) => key.startsWith('_') || key == 'liabilityAccepted');

String? validateGroupMembers(List<Json> members) {
  if (members.length < 2 || members.length > 10) {
    return 'Nhóm cần từ 2 đến 10 người.';
  }
  if (members.where((m) => m['isSelf'] == true).length > 1) {
    return 'Chỉ một người trong nhóm được đánh dấu là chính bạn.';
  }
  final ids = <String>{};
  final emails = <String>{};
  for (var i = 0; i < members.length; i++) {
    final id = normalizeGroupIdNumber(members[i]['idNumber']?.toString() ?? '');
    if (id.isEmpty && !lockedMemberFields(members[i]).containsKey('idNumber')) {
      return 'Vui lòng hoàn tất thông tin người ${i + 1}.';
    }
    if (members[i]['liabilityAccepted'] != true) {
      return 'Vui lòng xác nhận cam kết cho người ${i + 1}.';
    }
    if (hasMedicalCondition(
      registrationMedicalCodes(members[i]['medicalCodes']),
    )) {
      return 'Người ${i + 1}: $medicalRefusedMessage';
    }
    final email = members[i]['email']?.toString().trim().toLowerCase() ?? '';
    if (email.isEmpty) return 'Vui lòng nhập email riêng cho từng VĐV.';
    if (!emails.add(email)) return 'Mỗi VĐV cần một email riêng trong nhóm.';
    // Số lấy từ hồ sơ của thành viên không về tới app: máy chủ kiểm trùng.
    if (id.isNotEmpty && !ids.add(id)) {
      return 'CCCD của người ${i + 1} bị trùng trong nhóm.';
    }
  }
  return null;
}
