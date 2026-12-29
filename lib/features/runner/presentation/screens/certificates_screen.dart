import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/brand_logo.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/runner_models.dart';
import '../../domain/runner_repository.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/runner_widgets.dart';
import '../runner_exports.dart';

class CertificatesScreen extends StatelessWidget {
  final RunnerActivityApi api;
  final RunnerRepository repository;
  const CertificatesScreen({
    super.key,
    required this.api,
    required this.repository,
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(title: const Text('Chứng nhận của tôi')),
    body: ActivityResource<List<Registration>>(
      load: repository.registrations,
      builder: (rows, reload) {
        final eligible = rows.where((r) => r.finished).toList();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextButton.icon(
              onPressed: reload,
              icon: const Icon(Icons.refresh),
              label: const Text('Tải lại'),
            ),
            if (eligible.isEmpty)
              const RunnerNotice(
                'Chứng nhận xuất hiện khi bạn hoàn thành giải và có kết quả hợp lệ.',
              ),
            ...eligible.map(
              (r) => RunnerListCard(
                title: r.eventName,
                subtitle: Text('${r.distanceLabel} · BIB ${r.bib ?? '—'}'),
                icon: Icons.workspace_premium_outlined,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        CertificateScreen(api: api, registrationId: r.id),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class CertificateScreen extends StatefulWidget {
  final RunnerActivityApi api;
  final String registrationId;
  const CertificateScreen({
    super.key,
    required this.api,
    required this.registrationId,
  });
  @override
  State<CertificateScreen> createState() => _CertificateScreenState();
}

class _CertificateScreenState extends State<CertificateScreen> {
  final artwork = GlobalKey();
  bool busy = false;
  Future<void> download({bool pdf = false}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          artwork.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) throw Exception('Không xuất được chứng nhận.');
      if (pdf) {
        final document = await certificatePdf(bytes.buffer.asUint8List());
        final saved = await saveRunnerFile(
          document,
          'raceday-certificate-${widget.registrationId}.pdf',
          'application/pdf',
        );
        if (saved && mounted) {
          activityMessage(context, 'Đã lưu chứng nhận PDF.');
        }
      } else if (mounted) {
        await saveImage(
          context,
          bytes.buffer.asUint8List(),
          'raceday-certificate-${widget.registrationId}',
        );
      }
    } catch (e) {
      if (mounted) {
        activityMessage(
          context,
          'Không xuất được chứng nhận. Vui lòng thử lại.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.surfaceMuted,
    appBar: AppBar(title: const Text('Chứng nhận tham gia')),
    body: ActivityResource<Json?>(
      load: () => widget.api.certificate(widget.registrationId),
      builder: (data, reload) {
        if (data == null) {
          return Center(
            child: RunnerNotice(
              'Đăng ký chưa đủ điều kiện nhận chứng nhận.',
              onRetry: reload,
            ),
          );
        }
        return Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: AspectRatio(
                      aspectRatio: 1.41421356237,
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: SizedBox(
                          width: 600,
                          child: RepaintBoundary(
                            key: artwork,
                            child: _CertificateArtwork(data: data),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            RunnerActionBar(
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => download(pdf: true),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: Text(busy ? 'Đang xuất…' : 'Lưu chứng nhận PDF'),
                  ),
                  FilledButton.icon(
                    style: AppTheme.primaryAction,
                    onPressed: busy ? null : () => download(),
                    icon: const Icon(Icons.download),
                    label: Text(busy ? 'Đang xuất ảnh…' : 'Lưu chứng nhận PNG'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _CertificateArtwork extends StatelessWidget {
  final Json data;
  const _CertificateArtwork({required this.data});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: const Color(0xFFFFFCF7),
      border: Border.all(color: const Color(0xFFE7DCCB)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ColoredBox(
          color: AppColors.textPrimary,
          child: ClipRect(
            child: CustomPaint(
              painter: _CertificateTrack(),
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, 20, 24, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        BrandLogo(iconSize: 16, showText: false),
                        SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            'RACEDAY',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 2.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 14),
                    Text(
                      'Chứng nhận tham gia',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 25,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const ColoredBox(
          color: AppColors.primaryDark,
          child: SizedBox(height: 3),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          child: Column(
            children: [
              const Text(
                'Trao cho vận động viên',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 6),
              Text(
                data['runnerName'] as String,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontFamily: 'serif',
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: ColoredBox(
                  color: AppColors.primaryDark,
                  child: SizedBox(width: 36, height: 2),
                ),
              ),
              Text(
                data['eventName'] as String,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 14,
                runSpacing: 6,
                children: [
                  Text('${data['distance']}', textAlign: TextAlign.center),
                  Text(calendarDate(data['raceDate'] as String?)),
                  Text('BIB ${data['bib'] ?? '—'}'),
                ],
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7EFE5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceEvenly,
                  spacing: 14,
                  runSpacing: 10,
                  children: [
                    _CertificateMetric('Thời gian', '${data['finishTime']}'),
                    _CertificateMetric('Pace (phút/km)', '${data['pace']}'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Dựa trên kết quả hoàn thành đã ghi nhận. Không thay thế chứng nhận thành tích chính thức của BTC.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 10),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _CertificateMetric extends StatelessWidget {
  final String label, value;
  const _CertificateMetric(this.label, this.value);

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
      ),
      const SizedBox(height: 3),
      Text(
        value,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontSize: 22,
          fontWeight: FontWeight.w800,
          fontFeatures: [ui.FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

class _CertificateTrack extends CustomPainter {
  const _CertificateTrack();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    for (var lane = 0; lane < 3; lane++) {
      final offset = lane * 11.0;
      paint.color = lane == 0
          ? const Color(0xFFC67147)
          : const Color(0xFF55627A);
      final path = Path()
        ..moveTo(size.width - 105 + offset, -12)
        ..lineTo(size.width - 48 + offset, 45)
        ..quadraticBezierTo(
          size.width - 26 + offset,
          67,
          size.width - 4 + offset,
          45,
        )
        ..lineTo(size.width + 31 + offset, 10);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CertificateTrack oldDelegate) => false;
}
