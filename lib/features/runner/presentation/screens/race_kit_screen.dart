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
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (shirt == null && bib == null)
              const RunnerNotice(
                'BTC chưa công bố mẫu áo, bảng size và mẫu BIB cho giải này.',
              ),
            if (shirt != null)
              RunnerPanel(
                title: 'Mẫu áo · ${shirt['name'] ?? ''}',
                children: [
                  if (shirt['description'] != null)
                    Text('${shirt['description']}'),
                  _photo(context, shirt['imageUrl'] as String?, 'Mặt trước'),
                  _photo(context, shirt['backImageUrl'] as String?, 'Mặt sau'),
                  const SizedBox(height: 12),
                  const Text(
                    'Bảng size áo (cm)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if ((shirt['availableSizes'] as List? ?? []).isEmpty)
                    const Text('BTC chưa cập nhật bảng size áo.')
                  else
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: [
                          for (final label in [
                            'Size',
                            'Ngang ngực',
                            'Dài áo',
                            'Dài tay',
                          ])
                            DataColumn(label: Text(label)),
                        ],
                        rows: [
                          for (final row in shirt['availableSizes'] as List)
                            DataRow(
                              cells: [
                                for (final key in [
                                  'size',
                                  'chestWidth',
                                  'shirtLength',
                                  'sleeveLength',
                                ])
                                  DataCell(Text('${row[key] ?? '—'}')),
                              ],
                            ),
                        ],
                      ),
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
