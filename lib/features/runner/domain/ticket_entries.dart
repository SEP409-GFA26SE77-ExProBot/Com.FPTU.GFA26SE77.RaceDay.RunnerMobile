import 'runner_models.dart';

typedef TicketEntry = ({
  String key,
  List<Registration> members,
  List<Registration> matches,
});

List<TicketEntry> buildTicketEntries(
  List<Registration> registrations, {
  String status = 'all',
}) {
  final groups = <String, List<Registration>>{};
  for (final r in registrations) {
    if (r.groupId?.isNotEmpty == true) {
      groups.putIfAbsent(r.groupId!, () => []).add(r);
    }
  }
  final added = <String>{};
  final entries = <TicketEntry>[];
  for (final r in registrations) {
    if (status != 'all' && r.displayStatus != status) continue;
    final members = groups[r.groupId] ?? [r];
    if (members.length < 2) {
      entries.add((key: 'ticket:${r.id}', members: [r], matches: [r]));
    } else if (added.add(r.groupId!)) {
      entries.add((
        key: 'group:${r.groupId}',
        members: members,
        matches: members
            .where((m) => status == 'all' || m.displayStatus == status)
            .toList(),
      ));
    }
  }
  return entries;
}

double? groupTicketTotal(List<Registration> members) {
  var total = 0.0;
  for (final r in members) {
    final price = r.price?.isFinite == true
        ? r.price
        : r.data['distancePrice'] as num?;
    if (price == null ||
        !price.isFinite ||
        r.currency != members.first.currency) {
      return null;
    }
    total += price;
  }
  return total;
}

String? ticketActionNeeded(Registration r) {
  if (r.eventCancelled) return null;
  if (r.status == 'rejected') return 'Hồ sơ bị từ chối';
  if (r.canActivateTicket) return 'Bấm «Tôi muốn check-in» để hiện QR';
  final prize = r.data['prize'] as Map?;
  if (prize?['status'] == 'notified' &&
      prize?['canSubmitBankAccount'] == true &&
      (prize?['bankAccountNumber'] as String? ?? '').isEmpty) {
    return 'Cần nhập tài khoản nhận thưởng';
  }
  if (prize?['status'] == 'paid' && prize?['canConfirmReceived'] == true) {
    return 'Cần xác nhận tiền thưởng';
  }
  return null;
}

String _searchText(String value) {
  var text = value.toLowerCase().replaceAll(RegExp(r'[\u0300-\u036f]'), '');
  for (final entry in const {
    'a': 'àáảãạăằắẳẵặâầấẩẫậ',
    'e': 'èéẻẽẹêềếểễệ',
    'i': 'ìíỉĩị',
    'o': 'òóỏõọôồốổỗộơờớởỡợ',
    'u': 'ùúủũụưừứửữự',
    'y': 'ỳýỷỹỵ',
    'd': 'đ',
  }.entries) {
    text = text.replaceAll(RegExp('[${entry.value}]'), entry.key);
  }
  return text;
}

List<Registration> searchTicketMembers(
  List<Registration> members,
  String query,
) {
  final term = _searchText(query.trim());
  return members
      .where(
        (r) =>
            _searchText(r.fullName).contains(term) ||
            _searchText(r.bib ?? '').contains(term),
      )
      .toList();
}
