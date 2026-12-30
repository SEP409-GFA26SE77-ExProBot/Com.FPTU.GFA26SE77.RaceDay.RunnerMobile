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
    if (id.isEmpty) return 'Vui lòng hoàn tất thông tin người ${i + 1}.';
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
    if (!ids.add(id)) return 'CCCD của người ${i + 1} bị trùng trong nhóm.';
  }
  return null;
}
