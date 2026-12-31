import 'dart:math';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../shared/widgets/brand_logo.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../../authentication/presentation/controller/auth_controller.dart';
import '../../../authentication/presentation/screens/login_screen.dart';
import '../../../runner/data/runner_repository_impl.dart';
import '../../../runner/data/payment_callbacks.dart';
import '../../../runner/data/ticket_claim_api.dart';
import '../../../runner/presentation/screens/ticket_claim_screen.dart';
import '../../../runner/presentation/screens/registration_detail_screen.dart';
import '../../../runner/domain/runner_repository.dart';
import '../../../runner/presentation/screens/event_detail_screen.dart';
import '../../../runner/presentation/screens/registration_list_screen.dart';
import '../../../runner/presentation/screens/runner_profile_screen.dart';
import '../../../runner/presentation/screens/runner_activity_screen.dart';
import '../../../runner/presentation/screens/photos_screen.dart';
import '../../../runner/presentation/screens/results_hub_screen.dart';
import '../../../runner/presentation/widgets/runner_widgets.dart';
import '../controller/home_controller.dart';
import '../models/home_filter_selection.dart';
import '../widgets/event_card.dart';
import '../widgets/event_filter_sheet.dart';
import '../widgets/event_pagination_bar.dart';
import '../widgets/home_search_toolbar.dart';
import '../../../notifications/data/notifications_api.dart';
import '../../../notifications/data/push_notifications.dart';
import '../../../notifications/domain/runner_notification.dart';
import '../../../notifications/presentation/notifications_screen.dart';
import '../../../runner/data/runner_activity_api.dart';
import '../../../notifications/presentation/runner_notification_destination.dart';

class HomeScreen extends StatefulWidget {
  final UserEntity? user;
  final HomeController? controller;
  final RunnerRepository? repository;
  final RunnerActivityApi? activityApi;
  const HomeScreen({
    super.key,
    this.user,
    this.controller,
    this.repository,
    this.activityApi,
  });
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late final HomeController controller;
  late final RunnerRepository repository;
  final ScrollController _scrollController = ScrollController();
  int tab = 0;
  int unreadNotifications = 0;
  bool _loadingNotifications = false;
  Timer? _notificationTimer;
  late final NotificationsApi notifications;

  @override
  void initState() {
    super.initState();
    TicketClaimLinks.pending.addListener(_openPendingClaim);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openPendingClaim());
    WidgetsBinding.instance.addObserver(this);
    controller =
        widget.controller ?? HomeController(token: widget.user?.token ?? '');
    repository =
        widget.repository ??
        RunnerRepositoryImpl(token: widget.user?.token ?? '');
    controller.addListener(_changed);
    controller.fetchEvents();
    PaymentCallbacks.pendingReturn.addListener(_paymentReturn);
    WidgetsBinding.instance.addPostFrameCallback((_) => _paymentReturn());
    notifications = NotificationsApi(token: widget.user?.token ?? '');
    PushNotifications.instance.addListener(_pushUpdated);
    PushNotifications.instance.pendingOpen.addListener(_notificationOpened);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.user == null) return;
      unawaited(PushNotifications.instance.activate(widget.user!));
      _refreshNotifications();
      _notificationOpened();
    });
    _notificationTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _refreshNotifications();
      }
    });
  }

  void _pushUpdated() => _refreshNotifications();

  Future<void> _refreshNotifications() async {
    if (_loadingNotifications || !mounted || widget.user == null) return;
    _loadingNotifications = true;
    try {
      final page = await notifications.list();
      if (mounted) setState(() => unreadNotifications = page.unreadCount);
    } catch (_) {
      // Keep navigation available if the notification inbox cannot be refreshed.
    } finally {
      _loadingNotifications = false;
    }
  }

  void _notificationOpened() {
    final data = PushNotifications.instance.pendingOpen.value;
    if (data == null || !mounted || widget.user == null) return;
    PushNotifications.instance.pendingOpen.value = null;
    _openNotification(data);
  }

  Future<void> _openNotifications() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            NotificationsScreen(api: notifications, onOpen: _openNotification),
      ),
    );
    if (mounted) _refreshNotifications();
  }

  Future<void> _openNotification(Map<String, dynamic> data) async {
    if (!mounted || widget.user == null) return;
    final target = NotificationTarget.fromData(data);
    if (target.route == NotificationRoute.inbox) {
      if (ModalRoute.of(context)?.isCurrent == true) await _openNotifications();
    } else if (target.route == NotificationRoute.registrations) {
      Navigator.popUntil(context, (route) => route.isFirst);
      setState(() => tab = 1);
      controller.setActive(false);
    } else {
      final screen = runnerNotificationDestination(
        target,
        user: widget.user!,
        repository: repository,
        api:
            widget.activityApi ??
            RunnerActivityApi(token: widget.user?.token ?? ''),
      );
      if (screen != null) {
        controller.setActive(false);
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => screen),
        );
        if (mounted) {
          controller.setActive(
            tab == 0 && (ModalRoute.of(context)?.isCurrent ?? false),
          );
        }
      }
    }
    if (mounted) _refreshNotifications();
  }

  void _paymentReturn() {
    if (!mounted || widget.user == null) return;
    final id = PaymentCallbacks.pendingReturn.value;
    if (id == null) return;
    PaymentCallbacks.pendingReturn.value = null;
    // An open checkout refreshes against WebAPI when the app resumes.
    if (ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RegistrationDetailScreen(
          registrationId: id,
          user: widget.user!,
          repository: repository,
        ),
      ),
    );
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _login() async {
    controller.setActive(false);
    final user = await Navigator.push<UserEntity>(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen(returnUser: true)),
    );
    if (!mounted) return;
    if (user != null) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HomeScreen(user: user)),
      );
    } else {
      controller.setActive(tab == 0);
    }
  }

  Widget _publicActivity() {
    final api = widget.activityApi ?? RunnerActivityApi(token: '');
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        RunnerListCard(
          title: 'Ảnh sự kiện',
          icon: Icons.photo_library_outlined,
          subtitle: const Text('Tìm ảnh theo BIB, tải và chia sẻ ảnh'),
          onTap: () =>
              _openPublic(PhotosScreen(api: api, repository: repository)),
        ),
        RunnerListCard(
          title: 'Kết quả giải chạy',
          icon: Icons.emoji_events_outlined,
          subtitle: const Text('Xem bảng xếp hạng đã công bố'),
          onTap: () => _openPublic(ResultsHubScreen(api: api)),
        ),
        OutlinedButton(
          onPressed: _login,
          child: const Text('Đăng nhập để xem hoạt động cá nhân'),
        ),
      ],
    );
  }

  Future<void> _openPublic(Widget screen) async {
    controller.setActive(false);
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    await _restoreGuestSession();
    if (mounted) controller.setActive(tab == 0);
  }

  Future<void> _restoreGuestSession() async {
    if (widget.user != null) return;
    final auth = AuthController();
    final user = await auth.checkSavedSession();
    auth.dispose();
    if (mounted && user != null) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HomeScreen(user: user)),
      );
    }
  }

  void _openPendingClaim() {
    final link = TicketClaimLinks.pending.value;
    if (!mounted || link == null) return;
    TicketClaimLinks.pending.value = null;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TicketClaimScreen(user: widget.user, link: link),
      ),
    );
  }

  @override
  void dispose() {
    TicketClaimLinks.pending.removeListener(_openPendingClaim);
    WidgetsBinding.instance.removeObserver(this);
    PaymentCallbacks.pendingReturn.removeListener(_paymentReturn);
    controller.removeListener(_changed);
    _notificationTimer?.cancel();
    PushNotifications.instance.removeListener(_pushUpdated);
    PushNotifications.instance.pendingOpen.removeListener(_notificationOpened);
    _scrollController.dispose();
    controller.dispose();
    super.dispose();
  }

  Future<void> _logout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Đăng xuất?'),
        content: const Text('Các đăng ký của bạn được lưu trên hệ thống.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Ở lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    final auth = AuthController();
    await auth.logout();
    auth.dispose();
    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.user != null) {
      _refreshNotifications();
      unawaited(PushNotifications.instance.enable());
    }
    final visible =
        state == AppLifecycleState.resumed &&
        tab == 0 &&
        (ModalRoute.of(context)?.isCurrent ?? false);
    controller.setActive(visible);
    if (visible) controller.fetchEvents();
  }

  Future<void> _open(String id) async {
    controller.setActive(false);
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EventDetailScreen(
          eventId: id,
          user: widget.user,
          repository: repository,
        ),
      ),
    );
    if (!mounted) return;
    await _restoreGuestSession();
    if (!mounted) return;
    controller.setActive(tab == 0);
    await controller.fetchEvents();
  }

  Widget _buildFilterChipsBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (controller.selectedDistance !=
                HomeFilterSelection.defaultDistance)
              _buildFilterChip(
                label: controller.selectedDistance,
                onDeleted: () =>
                    controller.clearFilter(HomeFilterField.distance),
              ),
            if (controller.selectedLocation !=
                HomeFilterSelection.defaultLocation)
              _buildFilterChip(
                label: controller.selectedLocation,
                onDeleted: () =>
                    controller.clearFilter(HomeFilterField.location),
              ),
            if (controller.selectedTime != HomeFilterSelection.defaultTime)
              _buildFilterChip(
                label: controller.selectedTime,
                onDeleted: () => controller.clearFilter(HomeFilterField.time),
              ),
            if (controller.selectedStatus != HomeFilterSelection.defaultStatus)
              _buildFilterChip(
                label: controller.selectedStatus,
                onDeleted: () => controller.clearFilter(HomeFilterField.status),
              ),
            TextButton(
              onPressed: controller.clearFilters,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('Xóa bộ lọc'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required VoidCallback onDeleted,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Chip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        deleteIcon: const Icon(Icons.close, size: 14),
        onDeleted: onDeleted,
        visualDensity: VisualDensity.compact,
        backgroundColor: AppColors.primaryLight,
        side: const BorderSide(color: AppColors.primary),
        labelStyle: const TextStyle(
          color: AppColors.primaryDark,
          fontWeight: FontWeight.w600,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4),
      ),
    );
  }

  Widget _buildSummaryRow() {
    final total = controller.totalFiltered;
    final summaryText = total == 0
        ? '0 giải phù hợp'
        : '${(controller.currentPage - 1) * HomeController.pageSize + 1}–${min(controller.currentPage * HomeController.pageSize, total)} / $total giải phù hợp';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          Text(
            summaryText,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          const Spacer(),
          if (controller.isResolvingLifecycle &&
              controller.selectedStatus != HomeFilterSelection.defaultStatus)
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 6),
                Text(
                  'Đang kiểm tra trạng thái…',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: BrandLogo(iconSize: 18, fontSize: 20),
        ),
        actions: [
          if (widget.user == null)
            TextButton(onPressed: _login, child: const Text('Đăng nhập')),
          if (widget.user != null)
            IconButton(
              tooltip: 'Thông báo',
              onPressed: _openNotifications,
              icon: Badge(
                isLabelVisible: unreadNotifications > 0,
                label: Text(
                  unreadNotifications > 99 ? '99+' : '$unreadNotifications',
                ),
                child: const Icon(Icons.notifications_outlined),
              ),
            ),
          if (widget.user != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 120),
              child: Text(
                widget.user!.fullName ?? widget.user!.username,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (widget.user != null)
            IconButton(
              onPressed: _logout,
              tooltip: 'Đăng xuất',
              icon: const Icon(Icons.logout),
            ),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: NavigationBar(
          height: 68,
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          indicatorColor: AppColors.primaryLight,
          selectedIndex: tab,
          onDestinationSelected: (i) {
            if (widget.user == null && (i == 1 || i == 3)) {
              _login();
              return;
            }
            setState(() => tab = i);
            controller.setActive(i == 0);
            if (i == 0) controller.fetchEvents();
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.explore_outlined),
              selectedIcon: Icon(Icons.explore, color: AppColors.primaryDark),
              label: 'Khám phá',
            ),
            NavigationDestination(
              icon: Icon(Icons.confirmation_number_outlined),
              selectedIcon: Icon(
                Icons.confirmation_number,
                color: AppColors.primaryDark,
              ),
              label: 'Đăng ký của tôi',
            ),
            NavigationDestination(
              icon: Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(
                Icons.grid_view_rounded,
                color: AppColors.primaryDark,
              ),
              label: 'Hoạt động',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person, color: AppColors.primaryDark),
              label: 'Hồ sơ',
            ),
          ],
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: tab == 1
              ? RegistrationListScreen(
                  user: widget.user!,
                  repository: repository,
                )
              : tab == 2 && widget.user == null
              ? _publicActivity()
              : tab == 2
              ? RunnerActivityScreen(user: widget.user!, repository: repository)
              : tab == 3
              ? RunnerProfileScreen(user: widget.user!, repository: repository)
              : controller.isInitialLoading
              ? const Center(child: CircularProgressIndicator())
              : controller.error != null && controller.allEvents.isEmpty
              ? Center(
                  child: RunnerNotice(
                    controller.error!,
                    onRetry: controller.fetchEvents,
                  ),
                )
              : Column(
                  children: [
                    // Refresh warning notice if refresh failed while retaining old data
                    if (controller.refreshError != null)
                      Container(
                        color: AppColors.errorBg,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: AppColors.error,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Không thể cập nhật danh sách',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.error,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: controller.fetchEvents,
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text('Thử lại'),
                            ),
                          ],
                        ),
                      ),

                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      padding: const EdgeInsets.fromLTRB(14, 15, 14, 14),
                      decoration: BoxDecoration(
                        color: AppColors.textPrimary,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Khám phá giải chạy',
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                          const SizedBox(height: 12),
                          HomeSearchToolbar(
                            initialQuery: controller.searchQuery,
                            onSearchChanged: controller.setSearchQuery,
                            onSearchCleared: () =>
                                controller.setSearchQuery(''),
                            activeFilterCount: controller.activeFilterCount,
                            onOpenFilter: () =>
                                EventFilterSheet.show(context, controller),
                          ),
                        ],
                      ),
                    ),

                    // 2. Applied Filter Chips
                    if (controller.hasActiveFilters) _buildFilterChipsBar(),

                    // 3. Result Summary Row
                    _buildSummaryRow(),

                    // 4. Expanded Scrollable Event List with RefreshIndicator
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: controller.fetchEvents,
                        child: controller.filteredEvents.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 60),
                                    child: RunnerNotice(
                                      controller.allEvents.isEmpty
                                          ? 'Hiện chưa có giải chạy được công bố.'
                                          : 'Không tìm thấy giải phù hợp.',
                                      onRetry: controller.allEvents.isEmpty
                                          ? controller.fetchEvents
                                          : controller.resetFilters,
                                    ),
                                  ),
                                ],
                              )
                            : ListView.separated(
                                controller: _scrollController,
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  12,
                                ),
                                itemCount: controller.pagedEvents.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (ctx, i) {
                                  final ev = controller.pagedEvents[i];
                                  return EventCard(
                                    key: ValueKey(ev.id),
                                    event: ev,
                                    statusLabel: controller.statusFor(ev),
                                    onTap: () => _open(ev.id),
                                  );
                                },
                              ),
                      ),
                    ),

                    // 5. Fixed Pagination Bar
                    if (controller.pageCount > 1)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                        child: EventPaginationBar(
                          currentPage: controller.currentPage,
                          pageCount: controller.pageCount,
                          onPageChanged: (page) {
                            controller.setPage(page);
                            if (_scrollController.hasClients) {
                              _scrollController.animateTo(
                                0,
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeOut,
                              );
                            }
                          },
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}
