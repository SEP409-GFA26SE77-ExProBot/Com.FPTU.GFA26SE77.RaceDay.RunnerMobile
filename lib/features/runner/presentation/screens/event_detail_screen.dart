import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/domain/event_lifecycle.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../../authentication/presentation/screens/login_screen.dart';
import '../../data/runner_repository_impl.dart';
import '../../domain/runner_models.dart';
import '../../domain/runner_repository.dart';
import '../widgets/runner_widgets.dart';
import '../widgets/event_runner_info.dart';
import '../widgets/runner_terms_links.dart';
import 'event_reports_screen.dart';
import 'registration_form_screen.dart';
import 'group_registration_screen.dart';
import 'payment_screen.dart';
import 'registration_detail_screen.dart';
import 'results_screen.dart';
import 'course_screen.dart';
import '../../data/runner_activity_api.dart';

class EventDetailScreen extends StatefulWidget {
  final String eventId;
  final UserEntity? user;
  final RunnerRepository repository;
  final DateTime Function()? clock;
  const EventDetailScreen({
    super.key,
    required this.eventId,
    this.user,
    required this.repository,
    this.clock,
  });
  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen>
    with WidgetsBindingObserver {
  Timer? _boundaryTimer;
  int _loadGeneration = 0;
  bool _active = true;
  DateTime _now() => widget.clock?.call() ?? DateTime.now();
  RaceDetail? race;
  Registration? existing;
  String? selectedId, error;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    _boundaryTimer?.cancel();
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final detail = await widget.repository.event(widget.eventId);
      final registrations = widget.user == null
          ? <Registration>[]
          : await widget.repository.registrations();
      if (!mounted || generation != _loadGeneration) return;
      race = detail;
      existing = registrations
          .where(
            (r) =>
                r.eventId == widget.eventId &&
                !r.isProxy &&
                r.status != 'cancelled',
          )
          .firstOrNull;
      selectedId =
          detail.distances
              .where((d) => d.id == selectedId && d.hasSlot)
              .firstOrNull
              ?.id ??
          detail.distances.where((d) => d.hasSlot).firstOrNull?.id;
    } catch (e) {
      if (mounted && generation == _loadGeneration) error = e.toString();
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => loading = false);
        _scheduleBoundary();
      }
    }
  }

  void _scheduleBoundary() {
    _boundaryTimer?.cancel();
    if (!mounted || !_active || race == null) return;
    final now = _now();
    final next = nextLifecycleChange([race!.lifecycle], now);
    _boundaryTimer = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleBoundary();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active =
        state == AppLifecycleState.resumed &&
        (ModalRoute.of(context)?.isCurrent ?? false);
    if (_active) {
      _load();
    } else {
      _boundaryTimer?.cancel();
    }
  }

  @override
  void dispose() {
    _loadGeneration++;
    _boundaryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _action() async {
    if (widget.user == null) {
      await _login();
      return;
    }
    final r = race!;
    if (existing == null && !r.acceptsAt(_now())) {
      setState(() {});
      _scheduleBoundary();
      return;
    }
    _active = false;
    _boundaryTimer?.cancel();
    if (existing != null && existing!.status != 'pending_payment') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RegistrationDetailScreen(
            registrationId: existing!.id,
            user: widget.user!,
            repository: widget.repository,
          ),
        ),
      );
    } else if (existing?.groupId != null) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PaymentScreen(
            repository: widget.repository,
            registrationId: existing!.id,
            user: widget.user!,
          ),
        ),
      );
    } else {
      final distance = r.distances.where((d) => d.id == selectedId).firstOrNull;
      final created = await Navigator.push<Registration>(
        context,
        MaterialPageRoute(
          builder: (_) => RegistrationFormScreen(
            race: r,
            distance: distance,
            resumeRegistration: existing,
            user: widget.user!,
            repository: widget.repository,
          ),
        ),
      );
      if (created != null && mounted) {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => RegistrationDetailScreen(
              registrationId: created.id,
              user: widget.user!,
              repository: widget.repository,
            ),
          ),
        );
      }
    }
    if (mounted) {
      _active = true;
      await _load();
    }
  }

  Future<void> _login() async {
    _active = false;
    _boundaryTimer?.cancel();
    final user = await Navigator.push<UserEntity>(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen(returnUser: true)),
    );
    if (!mounted) return;
    if (user != null) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => EventDetailScreen(
            eventId: widget.eventId,
            user: user,
            repository: RunnerRepositoryImpl(token: user.token),
          ),
        ),
      );
    } else {
      _active = true;
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = race;
    final lifecycle = r?.lifecycle.stateAt(_now());
    final registrationOpen = lifecycle == EventRegistrationState.open;
    final distanceId =
        existing?.distanceId ?? (registrationOpen ? selectedId : null);
    final distance = r?.distances
        .where((item) => item.id == distanceId)
        .firstOrNull;
    final price = existing == null ? distance?.estimatedPrice : existing!.price;
    final enabled =
        !loading &&
        error == null &&
        r != null &&
        (existing != null || (registrationOpen && distance != null));

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: const Text('Chi tiết giải')),
      bottomNavigationBar: RunnerActionBar(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (enabled && price != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        existing == null ? 'Giá tham khảo' : 'Giá đã chốt',
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        money(
                          price,
                          existing?.currency ?? distance?.currency ?? 'VND',
                        ),
                        textAlign: TextAlign.end,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryDark,
                minimumSize: const Size(0, 46),
              ),
              onPressed: enabled ? _action : null,
              child: Text(
                widget.user == null
                    ? 'Đăng nhập để đăng ký'
                    : existing == null
                    ? 'Đăng ký cự ly đã chọn'
                    : existing!.status == 'confirmed'
                    ? 'Xem vé của tôi'
                    : 'Xem đăng ký của tôi',
                textAlign: TextAlign.center,
              ),
            ),
            if (!loading &&
                error == null &&
                r != null &&
                registrationOpen &&
                r.distances.any((d) => d.hasSlot))
              OutlinedButton.icon(
                key: const Key('register-group'),
                onPressed: () async {
                  if (widget.user == null) {
                    await _login();
                    return;
                  }
                  _active = false;
                  _boundaryTimer?.cancel();
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => GroupRegistrationScreen(
                        race: r,
                        user: widget.user!,
                        repository: widget.repository,
                      ),
                    ),
                  );
                  if (mounted) {
                    _active = true;
                    await _load();
                  }
                },
                icon: const Icon(Icons.group_add_outlined),
                label: const Text('Đăng ký nhóm / đăng ký hộ'),
              ),
          ],
        ),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
          ? Center(child: RunnerNotice(error!, onRetry: _load))
          : r == null
          ? const SizedBox.shrink()
          : RefreshIndicator(
              onRefresh: _load,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 700),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: ColoredBox(
                          color: AppColors.textPrimary,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (r.banner?.trim().isNotEmpty == true)
                                RaceImage(r.banner, height: 156),
                              Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: registrationOpen
                                            ? AppColors.successBg
                                            : AppColors.surfaceMuted,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        child: Text(
                                          lifecycle!.label,
                                          style: TextStyle(
                                            color: registrationOpen
                                                ? const Color(0xFF166534)
                                                : AppColors.textSecondary,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      r.name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineSmall
                                          ?.copyWith(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                    const SizedBox(height: 10),
                                    _eventFact(
                                      Icons.calendar_today_outlined,
                                      [
                                        calendarDate(r.date),
                                        if (r.endDate != null &&
                                            r.endDate != r.date)
                                          calendarDate(r.endDate),
                                      ].join(' – '),
                                    ),
                                    if (shortTime(r.startTime).isNotEmpty)
                                      _eventFact(
                                        Icons.schedule_rounded,
                                        shortTime(r.startTime),
                                      ),
                                    if (r.location.trim().isNotEmpty)
                                      _eventFact(
                                        Icons.location_on_outlined,
                                        r.location,
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      RunnerPanel(
                        title: existing != null || !registrationOpen
                            ? 'Cự ly'
                            : 'Chọn cự ly',
                        children: [
                          if (r.distances.isEmpty)
                            const Text('Chưa có thông tin cự ly.'),
                          for (final item in r.distances)
                            _DistanceOption(
                              distance: item,
                              selected: distanceId == item.id,
                              registered: existing?.distanceId == item.id,
                              onTap:
                                  registrationOpen &&
                                      item.hasSlot &&
                                      existing == null
                                  ? () => setState(() => selectedId = item.id)
                                  : null,
                            ),
                          if (r.distances.isNotEmpty)
                            const Text(
                              'Giá và số suất có thể thay đổi. Hệ thống chốt giá khi tạo đơn.',
                              style: TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                      if (r.opensAt != null ||
                          r.closesAt != null ||
                          r.description?.trim().isNotEmpty == true)
                        RunnerPanel(
                          title: 'Thông tin giải',
                          children: [
                            if (r.opensAt != null)
                              infoLine('Mở đăng ký', localTime(r.opensAt)),
                            if (r.closesAt != null)
                              infoLine('Đóng đăng ký', localTime(r.closesAt)),
                            infoLine('Giới thiệu', r.description),
                          ],
                        ),
                      RaceKitLink(
                        eventId: r.id,
                        api: RunnerActivityApi(token: widget.user?.token ?? ''),
                      ),
                      EventRunnerInfo(race: r),
                      if (r.distances.isNotEmpty)
                        RunnerPanel(
                          title: 'Đường chạy và kết quả',
                          children: [
                            for (final item in r.distances) ...[
                              Text(
                                '${item.name} · ${item.km} km',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (r.hasDistanceDates)
                                infoLine(
                                  'Ngày chạy',
                                  calendarDate(item.startDate ?? r.date),
                                ),
                              if (shortTime(item.startAt).isNotEmpty)
                                infoLine(
                                  'Giờ chạy',
                                  [
                                    shortTime(item.startAt),
                                    if (shortTime(item.endAt).isNotEmpty)
                                      shortTime(item.endAt),
                                  ].join(' – '),
                                ),
                              infoLine('Xuất phát', item.startLocation),
                              infoLine('Về đích', item.finishLocation),
                              if (item.elevation > 0)
                                infoLine(
                                  'Tổng độ cao leo',
                                  '${item.elevation} m',
                                ),
                              Wrap(
                                spacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    icon: const Icon(Icons.map_outlined),
                                    label: const Text('Bản đồ'),
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => CourseScreen(
                                          api: RunnerActivityApi(
                                            token: widget.user?.token ?? '',
                                          ),
                                          eventId: r.id,
                                          distanceId: item.id,
                                          title: item.name,
                                        ),
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    icon: const Icon(
                                      Icons.emoji_events_outlined,
                                    ),
                                    label: const Text('Bảng xếp hạng'),
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => LeaderboardScreen(
                                          api: RunnerActivityApi(
                                            token: widget.user?.token ?? '',
                                          ),
                                          eventId: r.id,
                                          eventName: r.name,
                                          initialDistance: item.id,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (item != r.distances.last)
                                const Divider(color: AppColors.border),
                            ],
                          ],
                        ),
                      if (widget.user != null)
                        OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EventReportsScreen(
                                eventId: r.id,
                                api: RunnerActivityApi(
                                  token: widget.user?.token ?? '',
                                ),
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.flag_outlined),
                          label: const Text('Báo cáo vi phạm giải tới RaceDay'),
                        ),
                      const RunnerTermsLinks(),
                      if (r.organizerName.isNotEmpty ||
                          r.organizerEmail.isNotEmpty ||
                          r.organizerPhone.isNotEmpty)
                        RunnerPanel(
                          title: 'Ban tổ chức',
                          children: [
                            infoLine('Tên', r.organizerName),
                            if (r.organizerEmail.isNotEmpty)
                              TextButton.icon(
                                onPressed: () => openExternal(
                                  context,
                                  'mailto:${r.organizerEmail}',
                                ),
                                icon: const Icon(Icons.email_outlined),
                                label: Text(r.organizerEmail),
                              ),
                            if (r.organizerPhone.isNotEmpty)
                              TextButton.icon(
                                onPressed: () => openExternal(
                                  context,
                                  'tel:${r.organizerPhone}',
                                ),
                                icon: const Icon(Icons.phone_outlined),
                                label: Text(r.organizerPhone),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _eventFact(IconData icon, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: const Color(0xFFFFA77F)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(value, style: const TextStyle(color: Color(0xFFDCE5F2))),
        ),
      ],
    ),
  );
}

class _DistanceOption extends StatelessWidget {
  final RaceDistance distance;
  final bool selected;
  final bool registered;
  final VoidCallback? onTap;

  const _DistanceOption({
    required this.distance,
    required this.selected,
    required this.registered,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final d = distance;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        selected: selected,
        button: onTap != null,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: selected ? AppColors.primaryLight : AppColors.surfaceMuted,
              border: Border.all(
                color: selected ? AppColors.primaryDark : AppColors.border,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      registered
                          ? Icons.confirmation_number_outlined
                          : onTap != null
                          ? (selected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off)
                          : Icons.directions_run_rounded,
                      size: 20,
                      color: selected
                          ? AppColors.primaryDark
                          : AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${d.name} · ${d.km} km',
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          children: [
                            Text(
                              money(d.estimatedPrice, d.currency),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              d.capacity <= 0
                                  ? 'Không giới hạn số suất'
                                  : d.hasSlot
                                  ? 'Còn ${d.capacity - d.registered} / ${d.capacity} suất'
                                  : 'Đã hết suất',
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        if (d.phaseName?.isNotEmpty == true)
                          Text(
                            d.phaseName!,
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                          ),
                        if (registered)
                          const Text(
                            'Cự ly đã đăng ký',
                            style: TextStyle(
                              color: AppColors.primaryDark,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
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
}
