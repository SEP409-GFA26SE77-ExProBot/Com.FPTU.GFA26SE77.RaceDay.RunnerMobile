import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/runner_repository.dart';
import '../screens/runner_profile_screen.dart';
import 'runner_widgets.dart';

/// Chỗ bị chặn vì hồ sơ chưa đủ: nêu các mục còn thiếu và mở màn Hồ sơ. Lưu đủ hồ sơ thì tự quay lại đây.
class ProfileIncompletePanel extends StatelessWidget {
  final String title, message;
  final List<String> missing;
  final UserEntity user;
  final RunnerRepository repository;
  final RunnerActivityApi? activityApi;
  final VoidCallback onReturn;

  const ProfileIncompletePanel({
    super.key,
    required this.title,
    required this.message,
    required this.user,
    required this.repository,
    required this.onReturn,
    this.missing = const [],
    this.activityApi,
  });

  Future<void> _complete(BuildContext context) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Hoàn thiện hồ sơ')),
          body: RunnerProfileScreen(
            user: user,
            repository: repository,
            activityApi: activityApi,
            returnWhenComplete: true,
          ),
        ),
      ),
    );
    if (context.mounted) onReturn();
  }

  @override
  Widget build(BuildContext context) => RunnerPanel(
    title: title,
    children: [
      Text(message),
      for (final item in missing)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '• $item',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      const SizedBox(height: 14),
      FilledButton(
        style: AppTheme.primaryAction,
        onPressed: () => _complete(context),
        child: const Text('Hoàn thiện hồ sơ'),
      ),
    ],
  );
}
