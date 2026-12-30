import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/errors/app_exceptions.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/prize_evidence.dart';
import '../../domain/runner_models.dart';
import 'activity_widgets.dart';
import 'runner_widgets.dart';

class PrizeEvidenceGallery extends StatelessWidget {
  final Json evidence;
  final RunnerActivityApi api;
  final Future<Json> Function() refresh;
  const PrizeEvidenceGallery({
    super.key,
    required this.evidence,
    required this.api,
    required this.refresh,
  });

  Future<Uint8List> read(String link) {
    final uri = Uri.tryParse(link);
    if (uri == null || uri.userInfo.isNotEmpty) {
      throw AppException('Liên kết minh chứng không hợp lệ.');
    }
    // Only API evidence paths receive the session token. Storage URLs are anonymous.
    if (!uri.hasScheme &&
        !uri.hasAuthority &&
        isPrizeUploadPath(uri.path) &&
        uri.queryParameters.length == 1 &&
        uri.queryParametersAll['ticket']?.length == 1 &&
        uri.fragment.isEmpty &&
        uri.queryParameters['ticket']?.isNotEmpty == true) {
      return api.client.imageBytes(
        Uri.parse(ApiEndpoints.baseUrl).resolveUri(uri).toString(),
        token: api.token,
      );
    }
    if (uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.path.contains('/prize-evidence/') &&
        uri.fragment.isEmpty) {
      return api.client.imageBytes(uri.toString(), token: '');
    }
    throw AppException('Liên kết minh chứng không hợp lệ.');
  }

  Future<Uint8List> load(String group, String original) async {
    // Reload the owner resource to obtain current short-lived image links.
    final latest = await refresh();
    final path = Uri.tryParse(original)?.path;
    String? findLink(Json data) => (data[group] as List? ?? [])
        .whereType<String>()
        .where((link) => Uri.tryParse(link)?.path == path)
        .firstOrNull;
    final link = findLink(latest);
    if (link == null) {
      throw AppException('Minh chứng đã thay đổi. Vui lòng tải lại.');
    }
    try {
      return await read(link);
    } on AppException catch (e) {
      if (e.statusCode != 403) rethrow;
      final renewed = findLink(await refresh());
      if (renewed == null || renewed == link) rethrow;
      return read(renewed);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final group in prizeEvidenceGroups.entries)
        for (final (index, link)
            in (evidence[group.key] as List? ?? []).whereType<String>().indexed)
          TextButton.icon(
            icon: const Icon(Icons.photo_outlined),
            label: Text('${group.value} · Ảnh ${index + 1}'),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => Dialog.fullscreen(
                child: Scaffold(
                  appBar: AppBar(title: Text('Minh chứng · ${group.value}')),
                  body: ActivityResource<Uint8List>(
                    load: () => load(group.key, link),
                    builder: (bytes, reload) => Column(
                      children: [
                        Expanded(
                          child: InteractiveViewer(
                            maxScale: 5,
                            child: Center(
                              child: Image.memory(
                                bytes,
                                semanticLabel:
                                    '${group.value} · Ảnh ${index + 1}',
                                errorBuilder: (_, _, _) => RunnerNotice(
                                  'Không thể xem ảnh.',
                                  onRetry: reload,
                                ),
                              ),
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: reload,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Tải lại ảnh'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
    ],
  );
}
