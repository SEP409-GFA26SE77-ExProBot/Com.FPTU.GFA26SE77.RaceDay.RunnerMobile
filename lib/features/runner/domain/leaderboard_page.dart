import 'runner_models.dart';

class LeaderboardPage {
  final List<Json> items;
  final int page;
  final int? total;
  final bool hasMore, published;
  final DateTime fetchedAt;
  LeaderboardPage(
    this.items,
    this.page,
    this.total,
    this.hasMore,
    this.published,
  ) : fetchedAt = DateTime.now();

  factory LeaderboardPage.fromResponse(dynamic response, int page, int size) {
    final envelope = response is Map ? response : const {};
    final body = envelope['data'] is Map ? envelope['data'] as Map : envelope;
    final raw = response is List
        ? response
        : body['items'] ?? body['data'] ?? (response == null ? [] : null);
    if (raw is! List) {
      throw const FormatException('Dữ liệu bảng xếp hạng không hợp lệ.');
    }
    final items = raw.map((row) => Json.from(row as Map)).toList();
    final total = (body['totalCount'] ?? envelope['totalCount']) as int?;
    final pages = (body['totalPages'] ?? envelope['totalPages']) as int?;
    final next =
        body['hasNextPage'] ?? body['hasMore'] ?? envelope['hasNextPage'];
    return LeaderboardPage(
      items,
      page,
      total,
      items.isNotEmpty &&
          (next is bool
              ? next
              : pages != null
              ? page < pages
              : total != null
              ? page * size < total
              : items.length >= size),
      body['resultsPublished'] != false,
    );
  }
}

Json? personalLeaderboard(dynamic response) {
  if (response == null || response == '') return null;
  if (response is List) {
    return response.isEmpty ? null : personalLeaderboard(response.first);
  }
  if (response is Map) {
    if (response.containsKey('data')) {
      return personalLeaderboard(response['data']);
    }
    if (response.containsKey('items')) {
      return personalLeaderboard(response['items']);
    }
    if (response.containsKey('rank')) return Json.from(response);
  }
  throw const FormatException('Dữ liệu thứ hạng cá nhân không hợp lệ.');
}
