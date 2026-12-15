import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/runner_repository.dart';
import 'certificates_screen.dart';
import 'complaints_screen.dart';
import 'payment_history_screen.dart';
import 'photos_screen.dart';
import 'race_history_screen.dart';
import 'results_hub_screen.dart';
import 'registered_events_screen.dart';

class RunnerActivityScreen extends StatelessWidget {
  final UserEntity user;
  final RunnerRepository repository;
  final RunnerActivityApi? api;

  const RunnerActivityScreen({
    super.key,
    required this.user,
    required this.repository,
    this.api,
  });

  @override
  Widget build(BuildContext context) {
    final service = api ?? RunnerActivityApi(token: user.token);
    final theme = Theme.of(context);
    void open(Widget screen) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    }

    final shortcuts = [
      (
        title: 'Thành tích',
        description: 'Kết quả và thứ hạng',
        icon: Icons.emoji_events_outlined,
        background: AppColors.primaryLight,
        foreground: AppColors.primaryDark,
        screen: ResultsHubScreen(api: service),
      ),
      (
        title: 'Chứng nhận',
        description: 'Xem và lưu chứng nhận',
        icon: Icons.workspace_premium_outlined,
        background: const Color(0xFFEAF1FF),
        foreground: const Color(0xFF31589A),
        screen: CertificatesScreen(api: service, repository: repository),
      ),
      (
        title: 'Ảnh sự kiện',
        description: 'Tìm ảnh theo số BIB',
        icon: Icons.photo_library_outlined,
        background: const Color(0xFFF2ECFF),
        foreground: const Color(0xFF68479E),
        screen: PhotosScreen(api: service, repository: repository),
      ),
      (
        title: 'Thanh toán',
        description: 'Giao dịch và hoàn tiền',
        icon: Icons.receipt_long_outlined,
        background: const Color(0xFFE5F5EE),
        foreground: const Color(0xFF1B6A52),
        screen: PaymentHistoryScreen(
          api: service,
          repository: repository,
          user: user,
        ),
      ),
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 660),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const inset = 16.0;
            const gap = 12.0;
            final width = constraints.maxWidth - inset * 2;
            final twoColumns =
                width >= 280 &&
                MediaQuery.textScalerOf(context).scale(14) <= 18;
            final tileWidth = twoColumns ? (width - gap) / 2 : width;

            return ListView(
              padding: const EdgeInsets.all(inset),
              children: [
                Text(
                  'Hoạt động của tôi',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  margin: EdgeInsets.zero,
                  elevation: 0,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Ink(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [AppColors.textPrimary, Color(0xFF28405C)],
                        begin: Alignment.centerLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 20,
                      ),
                      titleAlignment: ListTileTitleAlignment.center,
                      leading: const CircleAvatar(
                        radius: 23,
                        backgroundColor: AppColors.primaryLight,
                        foregroundColor: AppColors.primaryDark,
                        child: Icon(Icons.history_rounded, size: 26),
                      ),
                      title: Text(
                        'Lịch sử giải chạy',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      subtitle: const Text(
                        'Các giải bạn đã tham gia',
                        style: TextStyle(color: Color(0xFFDCE5F2)),
                      ),
                      trailing: const Icon(
                        Icons.arrow_forward_rounded,
                        color: Colors.white,
                      ),
                      onTap: () => open(
                        RaceHistoryScreen(user: user, repository: repository),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Tiện ích',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final shortcut in shortcuts)
                      SizedBox(
                        width: tileWidth,
                        child: _ActivityShortcut(
                          title: shortcut.title,
                          description: shortcut.description,
                          icon: shortcut.icon,
                          background: shortcut.background,
                          foreground: shortcut.foreground,
                          onTap: () => open(shortcut.screen),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Card(
                  margin: EdgeInsets.zero,
                  elevation: 0,
                  color: AppColors.surface,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(Radius.circular(16)),
                    side: BorderSide(color: AppColors.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    leading: const CircleAvatar(
                      backgroundColor: AppColors.surfaceMuted,
                      foregroundColor: AppColors.textSecondary,
                      child: Icon(Icons.support_agent_outlined),
                    ),
                    title: const Text(
                      'Khiếu nại',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Gửi bằng chứng và theo dõi phản hồi',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textMuted,
                    ),
                    onTap: () => open(
                      ComplaintsScreen(api: service, repository: repository),
                    ),
                  ),
                ),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.event_available_outlined),
                    title: const Text('Giải đã đăng ký'),
                    subtitle: const Text(
                      'Tìm giải theo tên, địa điểm và trạng thái',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => open(
                      RegisteredEventsScreen(
                        user: user,
                        repository: repository,
                        api: service,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ActivityShortcut extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;

  const _ActivityShortcut({
    required this.title,
    required this.description,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    elevation: 0,
    color: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
      side: BorderSide(color: AppColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 132),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    CircleAvatar(
                      radius: 19,
                      backgroundColor: background,
                      foregroundColor: foreground,
                      child: Icon(icon, size: 21),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
