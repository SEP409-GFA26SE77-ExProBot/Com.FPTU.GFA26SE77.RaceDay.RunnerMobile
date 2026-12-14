import 'package:flutter/material.dart';
import '../screens/runner_terms_screen.dart';

class RunnerTermsLinks extends StatelessWidget {
  const RunnerTermsLinks({super.key});

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final (document, label) in [
        ('terms', 'Điều khoản sử dụng'),
        ('ticket', 'Điều khoản mua vé & hoàn tiền'),
        ('photos', 'Điều khoản hình ảnh'),
      ])
        TextButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => RunnerTermsScreen(document: document),
            ),
          ),
          icon: const Icon(Icons.description_outlined, size: 18),
          label: Text(label),
        ),
    ],
  );
}
