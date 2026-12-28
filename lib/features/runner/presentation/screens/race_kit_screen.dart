import 'package:flutter/material.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/runner_models.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/runner_widgets.dart';

class RaceKitScreen extends StatelessWidget {
  final String eventId;
  final RunnerActivityApi api;
  const RaceKitScreen({super.key, required this.eventId, required this.api});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Áo và BIB')),
    body: ActivityResource<Json>(
      load: () => api.apparel(eventId),
      builder: (data, reload) {
        final shirt = data['shirt'] as Map?;
        final bib = data['bib'] as Map?;
        final sizes = data['shirtSizes'] as List? ?? const [];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (shirt == null && bib == null && sizes.isEmpty)
              const RunnerNotice(
                'BTC chưa công bố mẫu áo, bảng size và mẫu BIB cho giải này.',
              ),
            if (shirt != null)
              RunnerPanel(
                title: 'Mẫu áo · ${shirt['name'] ?? ''}',
                children: [
                  if (shirt['description'] != null)
                    Text('${shirt['description']}'),
                  _photo(
                    context,
                    shirt['imageUrl'] as String?,
                    'Mặt trước và mặt sau',
                  ),
                  if ('${shirt['sizeChartImageUrl'] ?? ''}'.trim().isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text('BTC chưa cập nhật bảng size áo.'),
                    )
                  else
                    _photo(
                      context,
                      shirt['sizeChartImageUrl'] as String?,
                      'Bảng size áo',
                    ),
                ],
              ),
            if (sizes.isNotEmpty)
              RunnerPanel(
                title: 'Các size có thể chọn',
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final size in sizes) Chip(label: Text('$size')),
                    ],
                  ),
                ],
              ),
            if (bib != null)
              RunnerPanel(
                title: 'Mẫu BIB · ${bib['name'] ?? ''}',
                children: [
                  if (bib['description'] != null) Text('${bib['description']}'),
                  _photo(context, bib['imageUrl'] as String?, 'Thiết kế BIB'),
                ],
              ),
            TextButton.icon(
              onPressed: reload,
              icon: const Icon(Icons.refresh),
              label: const Text('Tải lại'),
            ),
          ],
        );
      },
    ),
  );

  Widget _photo(BuildContext context, String? url, String label) {
    if (url == null || url.trim().isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text(label),
        Semantics(
          button: true,
          label: 'Phóng to $label',
          child: InkWell(
            onTap: () => showDialog<void>(
              context: context,
              builder: (context) => Dialog.fullscreen(
                child: Scaffold(
                  appBar: AppBar(title: Text(label)),
                  body: InteractiveViewer(
                    maxScale: 5,
                    child: Center(child: ActivityImage(url)),
                  ),
                ),
              ),
            ),
            child: SizedBox(height: 240, child: ActivityImage(url)),
          ),
        ),
      ],
    );
  }
}
