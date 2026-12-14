import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../domain/runner_models.dart';

class BibPreview extends StatelessWidget {
  final Registration registration;
  const BibPreview({super.key, required this.registration});

  @override
  Widget build(BuildContext context) {
    final customName = (registration.data['bibName'] as String? ?? '').trim();
    final name = (customName.isEmpty ? registration.fullName : customName)
        .replaceAll(RegExp(r'\s+'), ' ')
        .toUpperCase();
    return Semantics(
      label: 'BIB ${registration.bib} · $name',
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: AppColors.primaryDark,
              padding: const EdgeInsets.all(16),
              child: Text(
                registration.eventName.toUpperCase(),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  registration.bib ?? '—',
                  style: const TextStyle(
                    fontSize: 72,
                    fontWeight: FontWeight.w900,
                    color: Colors.black,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text(
                name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Colors.black,
                ),
              ),
            ),
            Container(
              color: AppColors.textPrimary,
              padding: const EdgeInsets.all(12),
              child: Text(
                registration.distanceLabel,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
