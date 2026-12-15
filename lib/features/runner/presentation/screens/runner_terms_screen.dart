import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../domain/runner_models.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/runner_terms_links.dart';
import '../widgets/runner_widgets.dart';

/// Bundled from the three UserWeb /terms pages; source and version are in the asset.
class RunnerTermsScreen extends StatelessWidget {
  final String document;
  const RunnerTermsScreen({super.key, this.document = 'terms'});

  Future<Json> load() async => Json.from(
    jsonDecode(
          await rootBundle.loadString('assets/legal/runner_terms.json'),
        )[document]
        as Map,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Điều khoản RaceDay')),
    body: ActivityResource<Json>(
      load: load,
      builder: (doc, reload) => SelectionArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              doc['title'] as String,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              'Phiên bản ${doc['version']} · Cập nhật ${doc['updatedLabel']}',
            ),
            const SizedBox(height: 8),
            const Text('Dự thảo phục vụ đồ án tốt nghiệp.'),
            const RunnerTermsLinks(),
            for (final section in (doc['sections'] as List).cast<Map>())
              RunnerPanel(
                title: section['title'] as String,
                children: [
                  for (final block in (section['blocks'] as List).cast<Map>())
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        '${block['bullet'] == true ? '• ' : ''}${block['text']}',
                        style: const TextStyle(height: 1.6),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}
