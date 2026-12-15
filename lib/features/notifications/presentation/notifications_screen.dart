import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../runner/presentation/widgets/runner_widgets.dart';
import '../data/notifications_api.dart';
import '../data/push_notifications.dart';
import '../domain/runner_notification.dart';

class NotificationsScreen extends StatefulWidget {
  final NotificationsApi api;
  final void Function(Map<String, dynamic>) onOpen;
  const NotificationsScreen({
    super.key,
    required this.api,
    required this.onOpen,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen>
    with WidgetsBindingObserver {
  NotificationPage? data;
  String? error;
  int page = 1;
  bool onlyUnread = false, loading = false, mutating = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PushNotifications.instance.addListener(_updated);
    _load();
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        _load();
      }
    });
  }

  void _updated() {
    if (mounted) {
      setState(() {});
      _load();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushNotifications.instance.removeListener(_updated);
    timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (loading || !mounted) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.api.list(page: page, onlyUnread: onlyUnread);
      if (mounted) setState(() => data = result);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _markAll() async {
    if (mutating) return;
    setState(() => mutating = true);
    try {
      await widget.api.markAllRead();
      page = 1;
      await _load();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => mutating = false);
    }
  }

  Future<void> _open(RunnerNotification item) async {
    if (mutating) return;
    setState(() => mutating = true);
    try {
      if (!item.isRead) await widget.api.markRead(item.id);
      if (!mounted) return;
      unawaited(_load());
      widget.onOpen(item.destination);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => mutating = false);
    }
  }

  IconData _icon(String category) => switch (category) {
    'ticket_confirmed' ||
    'payment_received' => Icons.confirmation_number_outlined,
    'registration_rejected' => Icons.error_outline,
    'results_published' => Icons.emoji_events_outlined,
    'race_started' || 'race_start_60m' => Icons.flag_outlined,
    'kit_pickup' || 'race_day_minus_1' => Icons.event_outlined,
    _ => Icons.notifications_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final push = PushNotifications.instance;
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: const Text('Thông báo')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            RunnerPanel(
              title: 'Thông báo trên thiết bị',
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      backgroundColor: AppColors.primaryLight,
                      foregroundColor: AppColors.primaryDark,
                      child: Icon(
                        push.enabled
                            ? Icons.notifications_active_outlined
                            : Icons.notifications_outlined,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        push.enabled
                            ? 'Đã bật thông báo trên thiết bị này.'
                            : push.error ??
                                  'Bật thông báo để nhận cập nhật về vé và giải chạy.',
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
                if (!push.enabled && push.initialized)
                  TextButton.icon(
                    onPressed: () => push.enable(),
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: const Text('Bật thông báo'),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final unread in [false, true])
                  ChoiceChip(
                    label: Text(
                      unread
                          ? 'Chưa đọc (${data?.unreadCount ?? 0})'
                          : 'Tất cả',
                    ),
                    selected: onlyUnread == unread,
                    showCheckmark: false,
                    backgroundColor: AppColors.surface,
                    selectedColor: AppColors.primaryLight,
                    side: BorderSide(
                      color: onlyUnread == unread
                          ? AppColors.primaryDark
                          : AppColors.border,
                    ),
                    labelStyle: TextStyle(
                      color: onlyUnread == unread
                          ? AppColors.primaryDark
                          : AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: loading || mutating
                        ? null
                        : (_) {
                            setState(() {
                              onlyUnread = unread;
                              page = 1;
                            });
                            _load();
                          },
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: loading || mutating || (data?.unreadCount ?? 0) == 0
                    ? null
                    : _markAll,
                icon: const Icon(Icons.done_all_rounded, size: 18),
                label: const Text('Đánh dấu tất cả đã đọc'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primaryDark,
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (loading) const LinearProgressIndicator(),
            if (error != null) RunnerNotice(error!, onRetry: _load),
            if (!loading && error == null && (data?.items.isEmpty ?? true))
              RunnerNotice(
                onlyUnread
                    ? 'Không có thông báo chưa đọc.'
                    : 'Bạn chưa có thông báo.',
              ),
            for (final item in data?.items ?? <RunnerNotification>[])
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                elevation: 0,
                color: AppColors.surface,
                shape: AppTheme.surfaceShape,
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  leading: CircleAvatar(
                    backgroundColor: item.isRead
                        ? AppColors.surfaceMuted
                        : AppColors.primaryLight,
                    foregroundColor: item.isRead
                        ? AppColors.textMuted
                        : AppColors.primaryDark,
                    child: Icon(_icon(item.category), size: 20),
                  ),
                  title: Text(
                    item.title,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: item.isRead
                          ? FontWeight.w500
                          : FontWeight.w800,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 6),
                      Text(
                        item.body,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          height: 1.5,
                        ),
                      ),
                      if (item.createdAt case final at?) ...[
                        const SizedBox(height: 8),
                        Text(
                          DateFormat('HH:mm · dd/MM/yyyy').format(at.toLocal()),
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                  trailing: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!item.isRead)
                        const Icon(
                          Icons.circle,
                          size: 8,
                          color: AppColors.primaryDark,
                        ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.textMuted,
                      ),
                    ],
                  ),
                  onTap: mutating ? null : () => _open(item),
                ),
              ),
            const SizedBox(height: 12),
            if (page > 1 || data?.hasMore == true)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: loading || page == 1
                        ? null
                        : () {
                            page--;
                            _load();
                          },
                    child: const Text('Trang trước'),
                  ),
                  Text('Trang $page'),
                  TextButton(
                    onPressed: loading || data?.hasMore != true
                        ? null
                        : () {
                            page++;
                            _load();
                          },
                    child: const Text('Trang sau'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
