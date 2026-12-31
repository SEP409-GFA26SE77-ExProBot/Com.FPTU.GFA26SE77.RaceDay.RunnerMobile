import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../domain/profile_completeness.dart';
import '../../domain/runner_models.dart';
import '../../domain/runner_repository.dart';
import '../widgets/runner_widgets.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/profile_incomplete_panel.dart';
import '../widgets/registration_progress_panel.dart';
import '../widgets/prize_award_panel.dart';
import '../widgets/bib_preview.dart';
import '../widgets/cancelled_event_refund_panel.dart';
import 'payment_screen.dart';
import 'registration_form_screen.dart';
import 'photos_screen.dart';
import 'results_screen.dart';
import 'certificates_screen.dart';
import 'complaints_screen.dart';
import 'course_screen.dart';
import '../../data/runner_activity_api.dart';

class RegistrationDetailScreen extends StatefulWidget {
  final String registrationId;
  final UserEntity user;
  final RunnerRepository repository;
  final bool openPayment;
  final RunnerActivityApi? activityApi;
  const RegistrationDetailScreen({
    super.key,
    required this.registrationId,
    required this.user,
    required this.repository,
    this.openPayment = false,
    this.activityApi,
  });
  @override
  State<RegistrationDetailScreen> createState() =>
      _RegistrationDetailScreenState();
}

class _RegistrationDetailScreenState extends State<RegistrationDetailScreen>
    with WidgetsBindingObserver {
  Timer? _poll;
  late final activityApi =
      widget.activityApi ?? RunnerActivityApi(token: widget.user.token);
  bool _polling = false, _active = true, _loadingDetails = false;
  int _loadVersion = 0;
  Registration? registration;
  RaceDetail? race;
  RunnerPayment? payment;
  String? error, extraError, refreshError;
  bool loading = true, didAutoOpen = false;
  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addObserver(this);
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _refreshStatus());
  }

  Future<void> _refreshStatus({bool force = false}) async {
    if (!mounted ||
        !_active ||
        loading ||
        _polling ||
        ModalRoute.of(context)?.isCurrent != true ||
        (!force &&
            !(registration?.status == 'pending_approval' ||
                (registration?.status == 'confirmed' &&
                    (!(registration!.hasTicket ||
                            registration!.canActivateTicket) ||
                        registration!.checkedInAt == null))))) {
      return;
    }
    _polling = true;
    final version = _loadVersion;
    try {
      final updated = await widget.repository.registration(
        widget.registrationId,
      );
      if (mounted && version == _loadVersion) {
        setState(() {
          registration = updated;
          refreshError = null;
        });
      }
    } catch (_) {
      if (mounted && version == _loadVersion) {
        setState(
          () => refreshError =
              'Chưa cập nhật được trạng thái. Đang hiển thị thông tin gần nhất; vui lòng kiểm tra kết nối và thử lại.',
        );
      }
    } finally {
      _polling = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) _refreshStatus(force: true);
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    if (_loadingDetails) return;
    _loadingDetails = true;
    _loadVersion++;
    setState(() {
      loading = true;
      error = null;
      extraError = null;
      refreshError = null;
    });
    try {
      registration = await widget.repository.registration(
        widget.registrationId,
      );
      try {
        race = await widget.repository.event(registration!.eventId);
      } catch (_) {
        extraError =
            'Thông tin giải hiện không khả dụng. Bạn vẫn có thể xem hồ sơ và vé đã cấp.';
      }
      try {
        final list =
            (await widget.repository.payments())
                .where((p) => p.registrationId == widget.registrationId)
                .toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        payment = list.where((p) => p.paid).firstOrNull ?? list.firstOrNull;
      } catch (_) {
        extraError =
            'Chưa tải được thông tin thanh toán. Vui lòng kiểm tra lại trước khi thanh toán.';
      }
    } catch (e) {
      if (registration == null) {
        error = e.toString();
      } else {
        refreshError =
            'Chưa cập nhật được trạng thái. Đang hiển thị thông tin gần nhất; vui lòng kiểm tra kết nối và thử lại.';
      }
    }
    _loadingDetails = false;
    if (!mounted) return;
    setState(() => loading = false);
    if (widget.openPayment &&
        !didAutoOpen &&
        registration?.eventCancelled != true &&
        registration?.status == 'pending_payment') {
      didAutoOpen = true;
      await _payment();
    }
  }

  Future<void> _payment() async {
    if (registration?.eventCancelled == true) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            race != null &&
                registration?.status == 'pending_payment' &&
                registration?.groupId == null
            ? RegistrationFormScreen(
                race: race!,
                resumeRegistration: registration,
                user: widget.user,
                repository: widget.repository,
              )
            : PaymentScreen(
                repository: widget.repository,
                registrationId: widget.registrationId,
                user: widget.user,
              ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _resubmit() async {
    final r = race!;
    final distance = r.distances
        .where((d) => d.id == registration!.distanceId)
        .firstOrNull;
    if (distance == null) {
      setState(
        () => extraError = 'Cự ly không còn khả dụng. Vui lòng liên hệ BTC.',
      );
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RegistrationFormScreen(
          race: r,
          distance: distance,
          existing: registration,
          user: widget.user,
          repository: widget.repository,
        ),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final r = registration;
    final reconciliation =
        r?.eventCancelled != true &&
        payment?.status == 'paid' &&
        ['pending_payment', 'cancelled'].contains(r?.status);
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: const Text('Chi tiết đăng ký / Vé')),
      body: loading && r == null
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
                      if (loading) const LinearProgressIndicator(),
                      if (refreshError != null)
                        RunnerNotice(
                          refreshError!,
                          onRetry: loading ? null : _load,
                        ),
                      if (extraError != null)
                        RunnerNotice(extraError!, onRetry: _load),
                      if (r.eventCancelled)
                        CancelledEventRefundPanel(
                          key: ValueKey((r.id, _loadVersion)),
                          registration: r,
                          api: activityApi,
                        ),
                      if (!r.eventCancelled &&
                          ['confirmed', 'finished'].contains(r.status))
                        _TicketPanel(
                          registration: r,
                          user: widget.user,
                          repository: widget.repository,
                          activityApi: activityApi,
                          activate: () async {
                            final data = await activityApi.activateTicket(r.id);
                            if (!mounted) return;
                            // Bỏ kết quả polling đang chờ: có thể là vé trước khi có QR.
                            _loadVersion++;
                            setState(() => registration = Registration(data));
                          },
                        ),
                      if (!r.eventCancelled &&
                          ['confirmed', 'finished'].contains(r.status)) ...[
                        RegistrationProgressPanel(
                          registration: r,
                          api: activityApi,
                          onChanged: (patch) => setState(
                            () => registration = Registration({
                              ...registration!.data,
                              ...patch,
                            }),
                          ),
                        ),
                        PrizeAwardPanel(
                          registration: r,
                          api: activityApi,
                          repository: widget.repository,
                          onChanged: (prize) => setState(
                            () => registration = Registration({
                              ...registration!.data,
                              'prize': prize,
                            }),
                          ),
                        ),
                      ],
                      if (!r.eventCancelled && r.status == 'pending_approval')
                        const RunnerPanel(
                          title: 'Chờ BTC duyệt',
                          children: [
                            Text(
                              'Đã thanh toán. Sau khi ban tổ chức duyệt hồ sơ, bạn có BIB và nút «Tôi muốn check-in» để hiện QR.',
                              style: TextStyle(color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      RunnerPanel(
                        title: r.eventName,
                        children: [
                          if (r.isProxy) const StatusPill('Đăng ký hộ'),
                          infoLine('Người tham gia', r.fullName),
                          if (r.status != 'pending_approval')
                            StatusPill(r.statusLabel),
                          infoLine('Cự ly', r.distanceLabel),
                          infoLine('Mã đăng ký', r.id),
                          infoLine('Giá đã chốt', money(r.price, r.currency)),
                          if (payment?.paid == true)
                            infoLine(
                              payment!.status == 'refunded'
                                  ? 'Đã hoàn tiền'
                                  : 'Đã thanh toán',
                              money(payment!.amount, payment!.currency),
                            ),
                          if ((r.raceDate ?? race?.date) case final date?)
                            infoLine('Ngày tổ chức', calendarDate(date)),
                        ],
                      ),
                      if (reconciliation)
                        const RunnerNotice(
                          'Đã nhận thanh toán, đăng ký đang cần xử lý. Vui lòng liên hệ BTC và cung cấp mã đăng ký.',
                        ),
                      if (!r.eventCancelled && r.status == 'pending_payment')
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primaryDark,
                          ),
                          onPressed: _payment,
                          icon: const Icon(Icons.payment),
                          label: Text(
                            reconciliation
                                ? 'Kiểm tra trạng thái thanh toán'
                                : r.groupId == null
                                ? 'Tiếp tục thanh toán'
                                : 'Thanh toán chung cả nhóm',
                          ),
                        ),
                      if (!r.eventCancelled && r.status == 'rejected') ...[
                        RunnerPanel(
                          title: 'Lý do từ chối',
                          children: [
                            Text(r.rejectionReason ?? 'Vui lòng liên hệ BTC.'),
                          ],
                        ),
                        FilledButton(
                          onPressed: race?.acceptsNow == true
                              ? _resubmit
                              : null,
                          child: const Text('Sửa hồ sơ và nộp lại'),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          race?.acceptsNow == true
                              ? 'Giữ nguyên cự ly và giá. Không thanh toán lại.'
                              : 'Giải hiện không nhận nộp lại hồ sơ. Vui lòng liên hệ BTC.',
                        ),
                      ],
                      const SizedBox(height: 16),
                      RunnerPanel(
                        title: 'Tiện ích giải chạy',
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (r.bib?.isNotEmpty ?? false)
                                OutlinedButton.icon(
                                  icon: const Icon(
                                    Icons.photo_library_outlined,
                                  ),
                                  label: const Text('Ảnh theo BIB'),
                                  onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => PhotosScreen(
                                        api: RunnerActivityApi(
                                          token: widget.user.token,
                                        ),
                                        repository: widget.repository,
                                        initial: r,
                                      ),
                                    ),
                                  ),
                                ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.emoji_events_outlined),
                                label: const Text('Kết quả'),
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => LeaderboardScreen(
                                      api: RunnerActivityApi(
                                        token: widget.user.token,
                                      ),
                                      eventId: r.eventId,
                                      eventName: r.eventName,
                                      initialDistance: r.distanceId,
                                    ),
                                  ),
                                ),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.map_outlined),
                                label: const Text('Đường chạy'),
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => CourseScreen(
                                      api: RunnerActivityApi(
                                        token: widget.user.token,
                                      ),
                                      eventId: r.eventId,
                                      distanceId: r.distanceId,
                                      title: r.distanceLabel,
                                    ),
                                  ),
                                ),
                              ),
                              if (r.finished)
                                OutlinedButton.icon(
                                  icon: const Icon(
                                    Icons.workspace_premium_outlined,
                                  ),
                                  label: const Text('Chứng nhận'),
                                  onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => CertificateScreen(
                                        api: RunnerActivityApi(
                                          token: widget.user.token,
                                        ),
                                        registrationId: r.id,
                                      ),
                                    ),
                                  ),
                                ),
                              if (['confirmed', 'finished'].contains(r.status))
                                TextButton.icon(
                                  icon: const Icon(Icons.support_agent),
                                  label: const Text('Gửi khiếu nại'),
                                  onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => CreateComplaintScreen(
                                        api: RunnerActivityApi(
                                          token: widget.user.token,
                                        ),
                                        repository: widget.repository,
                                        initial: r,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                      RunnerPanel(
                        title: 'Hồ sơ runner',
                        children: [
                          infoLine('Họ tên', r.fullName),
                          infoLine('Email', r.data['email'] as String?),
                          infoLine('Điện thoại', r.data['phone'] as String?),
                          if (r.data['dateOfBirth'] != null)
                            infoLine(
                              'Ngày sinh',
                              calendarDate(r.data['dateOfBirth'] as String?),
                            ),
                          infoLine('Giới tính', r.data['gender'] as String?),
                          infoLine(
                            'CCCD / hộ chiếu',
                            r.data['idNumber'] as String?,
                          ),
                          infoLine(
                            'Liên hệ khẩn cấp',
                            r.data['emergencyName'] as String?,
                          ),
                          infoLine(
                            'Điện thoại khẩn cấp',
                            r.data['emergencyPhone'] as String?,
                          ),
                          infoLine(
                            'Chiều cao (cm)',
                            r.data['heightCm']?.toString(),
                          ),
                          infoLine(
                            'Cân nặng (kg)',
                            r.data['weightKg']?.toString(),
                          ),
                          infoLine('Nhóm máu', r.data['bloodType'] as String?),
                          infoLine(
                            'Tình trạng sức khỏe',
                            (r.data['medicalCodes'] as List?)?.join(', '),
                          ),
                          infoLine(
                            'Áo',
                            [
                              r.data['shirtType'],
                              r.data['shirtSize'],
                              r.data['shirtColor'],
                            ].whereType<String>().join(' · '),
                          ),
                          if (r.data['healthCertUrl'] is String)
                            TextButton.icon(
                              onPressed: () => openExternal(
                                context,
                                r.data['healthCertUrl'] as String,
                              ),
                              icon: const Icon(Icons.description_outlined),
                              label: Text(
                                r.data['healthCertFileName'] as String? ??
                                    'Xem giấy khám',
                              ),
                            ),
                        ],
                      ),
                      if (race != null)
                        RunnerPanel(
                          title: 'Liên hệ Ban tổ chức',
                          children: [
                            infoLine('Tên', race!.organizerName),
                            if (race!.organizerEmail.isNotEmpty)
                              TextButton(
                                onPressed: () => openExternal(
                                  context,
                                  'mailto:${race!.organizerEmail}',
                                ),
                                child: Text(race!.organizerEmail),
                              ),
                            if (race!.organizerPhone.isNotEmpty)
                              TextButton(
                                onPressed: () => openExternal(
                                  context,
                                  'tel:${race!.organizerPhone}',
                                ),
                                child: Text(race!.organizerPhone),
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
}

class _TicketPanel extends StatefulWidget {
  final Registration registration;
  final UserEntity user;
  final RunnerRepository repository;
  final RunnerActivityApi activityApi;
  final Future<void> Function() activate;

  const _TicketPanel({
    required this.registration,
    required this.user,
    required this.repository,
    required this.activityApi,
    required this.activate,
  });

  @override
  State<_TicketPanel> createState() => _TicketPanelState();
}

class _TicketPanelState extends State<_TicketPanel> {
  final qrKey = GlobalKey();
  bool saving = false, activating = false;

  /// Hồ sơ chưa đủ nên máy chủ chưa cấp QR; câu báo nêu các mục còn thiếu.
  String? incomplete;

  Future<void> showCheckInQr() async {
    if (activating) return;
    setState(() {
      activating = true;
      incomplete = null;
    });
    try {
      await widget.activate();
      if (mounted) {
        activityMessage(
          context,
          'Mã QR đã sẵn sàng. Đưa mã cho nhân viên quét.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      if (isProfileIncomplete(e)) {
        setState(() => incomplete = e.toString());
      } else {
        activityMessage(context, e.toString());
      }
    } finally {
      if (mounted) setState(() => activating = false);
    }
  }

  Future<void> saveQr() async {
    if (saving) return;
    setState(() => saving = true);
    ui.Image? image;
    try {
      final boundary =
          qrKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw Exception('Không xuất được mã QR. Vui lòng thử lại.');
      }
      if (mounted) {
        await saveImage(
          context,
          data.buffer.asUint8List(),
          'raceday-qr-${widget.registration.bib}',
        );
      }
    } catch (e) {
      if (mounted) activityMessage(context, e.toString());
    } finally {
      image?.dispose();
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.registration;
    return RunnerPanel(
      title: 'Vé tham dự',
      children: [
        if (r.hasTicket) ...[
          BibPreview(registration: r),
          const Text(
            'Hình minh họa BIB của bạn. BIB thật nhận tại khu phát kit.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: AspectRatio(
                aspectRatio: 1,
                child: RepaintBoundary(
                  key: qrKey,
                  child: QrImageView(
                    data: r.qrJson!,
                    backgroundColor: Colors.white,
                    padding: const EdgeInsets.all(20),
                  ),
                ),
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(
                        title: const Text('QR check-in toàn màn hình'),
                      ),
                      body: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 600),
                          child: QrImageView(
                            data: r.qrJson!,
                            backgroundColor: Colors.white,
                            padding: const EdgeInsets.all(24),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                icon: const Icon(Icons.fullscreen),
                label: const Text('QR toàn màn hình'),
              ),
              OutlinedButton.icon(
                onPressed: saving ? null : saveQr,
                icon: const Icon(Icons.download_outlined),
                label: Text(saving ? 'Đang lưu…' : 'Lưu QR PNG'),
              ),
            ],
          ),
          Text(
            r.checkedInAt == null
                ? 'Đưa mã QR này cho staff tại điểm check-in.'
                : 'Check-in đã được ghi nhận. Giữ vé để đối chiếu khi cần.',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ] else if (r.canActivateTicket) ...[
          BibPreview(registration: r),
          const Text(
            'Bạn đã đến quầy check-in?',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const Text(
            'Bấm nút bên dưới để hiện mã QR, rồi đưa cho nhân viên quét.',
          ),
          if (incomplete != null)
            ProfileIncompletePanel(
              title: 'Hồ sơ chưa đủ',
              message: incomplete!,
              user: widget.user,
              repository: widget.repository,
              activityApi: widget.activityApi,
              onReturn: () => setState(() => incomplete = null),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primaryDark,
            ),
            onPressed: activating ? null : showCheckInQr,
            icon: const Icon(Icons.qr_code_2),
            label: Text(activating ? 'Đang tạo mã QR…' : 'Tôi muốn check-in'),
          ),
        ] else if (r.status == 'finished' && (r.bib?.isNotEmpty ?? false)) ...[
          Text(
            'BIB ${r.bib}',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          Text('Trạng thái thi đấu: ${r.statusLabel}. Xem kết quả bên dưới.'),
        ] else if (r.isProxy &&
            !r.requiresTicketClaim &&
            r.status == 'confirmed' &&
            (r.bib?.isNotEmpty ?? false)) ...[
          BibPreview(registration: r),
          const Text(
            'Đây là vé đăng ký hộ nên bạn không check-in thay được. VĐV đến quầy và đưa CCCD để nhân viên tra cứu.',
          ),
        ] else
          const Text(
            'Vé chưa đủ dữ liệu BIB/QR. Vui lòng tải lại hoặc liên hệ BTC.',
          ),
        const SizedBox(height: 12),
        CheckInStatus(checkedInAt: r.checkedInAt),
        if (r.checkedInAt == null) ...[
          const SizedBox(height: 8),
          const Text(
            'Trạng thái check-in sẽ tự cập nhật sau khi staff đồng bộ dữ liệu.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ],
      ],
    );
  }
}
