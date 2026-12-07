import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/domain/event_lifecycle.dart';
import '../../../runner/presentation/widgets/runner_widgets.dart';
import '../../domain/entities/event_entity.dart';

class EventCard extends StatelessWidget {
  final EventEntity event;
  final VoidCallback onTap;
  final String? statusLabel;

  const EventCard({
    super.key,
    required this.event,
    required this.onTap,
    this.statusLabel,
  });

  String _dateText() {
    final start = calendarDate(event.date);
    if (event.endDate == null || event.endDate == event.date) return start;
    return '$start – ${calendarDate(event.endDate)}';
  }

  @override
  Widget build(BuildContext context) {
    final status = statusLabel ?? event.statusDisplay;
    final registrationOpen = status == EventRegistrationState.open.label;
    final distances = event.distanceTypes.take(3).toList();
    final remaining = event.distanceTypes.length - distances.length;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 72,
                height: 76,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: RaceImage(event.bannerImage, height: 76),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      event.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _metadata(Icons.calendar_today_outlined, _dateText()),
                    const SizedBox(height: 3),
                    _metadata(Icons.location_on_outlined, event.location),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        _tag(
                          status,
                          registrationOpen
                              ? AppColors.successBg
                              : AppColors.surfaceMuted,
                          registrationOpen
                              ? const Color(0xFF166534)
                              : AppColors.textSecondary,
                        ),
                        for (final distance in distances)
                          _tag(
                            distance,
                            AppColors.surfaceMuted,
                            AppColors.textSecondary,
                          ),
                        if (remaining > 0)
                          _tag(
                            '+$remaining',
                            AppColors.surfaceMuted,
                            AppColors.textSecondary,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 3),
              const Padding(
                padding: EdgeInsets.only(top: 3),
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textMuted,
                  size: 19,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metadata(IconData icon, String text) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(icon, size: 14, color: AppColors.textMuted),
      ),
      const SizedBox(width: 5),
      Expanded(
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      ),
    ],
  );

  Widget _tag(String text, Color background, Color foreground) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Text(
        text,
        style: TextStyle(
          color: foreground,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}
