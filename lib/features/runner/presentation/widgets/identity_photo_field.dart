import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/errors/app_exceptions.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/runner_activity_api.dart';
import '../../domain/identity_photo.dart';
import '../../domain/runner_models.dart';
import '../screens/runner_terms_screen.dart';
import 'runner_widgets.dart';

/// Ô ảnh giấy tờ tùy thân ở màn Hồ sơ. Ảnh được lưu ngay khi tải; các ô thông tin chỉ lưu khi bấm «Lưu hồ sơ».
class IdentityPhotoField extends StatefulWidget {
  final Json profile;

  /// Ngày sinh đang chọn trong form: dưới 14 tuổi mới dùng được giấy tờ của người giám hộ.
  final DateTime? dateOfBirth;
  final RunnerActivityApi api;
  final ImagePicker? picker;
  final bool enabled;

  /// Câu báo sau khi tải ảnh, tùy các ô mà màn Hồ sơ vừa điền.
  final String? notice;
  final ValueChanged<bool> onBusy;
  final ValueChanged<Json> onUploaded;

  const IdentityPhotoField({
    super.key,
    required this.profile,
    required this.dateOfBirth,
    required this.api,
    required this.onBusy,
    required this.onUploaded,
    this.picker,
    this.enabled = true,
    this.notice,
  });

  @override
  State<IdentityPhotoField> createState() => _IdentityPhotoFieldState();
}

class _IdentityPhotoFieldState extends State<IdentityPhotoField>
    with AutomaticKeepAliveClientMixin {
  static const documentHints = {
    'cccd':
        'Chụp mặt trước, để thẻ chiếm ít nhất 80% bề ngang ảnh, đủ sáng và không bị lóa.',
    'passport':
        'Chụp trang có ảnh và thông tin cá nhân, đủ sáng và không bị lóa.',
  };
  late final picker = widget.picker ?? ImagePicker();
  String documentType = 'cccd';
  bool replacing = false,
      guardian = false,
      consent = false,
      consentMissing = false,
      busy = false;
  String? error;

  /// Máy yếu có thể tắt app khi mở máy ảnh: ảnh vừa chụp được lấy lại ở lần mở sau.
  XFile? recovered;

  /// Cuộn xa khỏi ô này vẫn giữ lựa chọn và lượt tải đang chạy.
  @override
  bool get wantKeepAlive => true;

  bool get guardianAllowed => canUseGuardianDocument(widget.dateOfBirth);
  bool get isGuardian => guardian && guardianAllowed;

  @override
  void initState() {
    super.initState();
    if (defaultTargetPlatform == TargetPlatform.android) _recover();
  }

  Future<void> _recover() async {
    try {
      final lost = (await picker.retrieveLostData()).file;
      if (lost != null && mounted) setState(() => recovered = lost);
    } catch (_) {
      // Không lấy lại được thì VĐV chụp lại.
    }
  }

  /// [source] để trống: tải ảnh vừa lấy lại.
  Future<void> _upload([ImageSource? source]) async {
    if (busy) return;
    if (!consent) {
      setState(() => consentMissing = true);
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    widget.onBusy(true);
    try {
      final file = source == null
          ? recovered
          : await picker.pickImage(
              source: source,
              // Đủ nét để đọc mã QR, vẫn nhẹ khi tải bằng mạng di động.
              maxWidth: 2000,
              maxHeight: 2000,
              imageQuality: 90,
              requestFullMetadata: false,
            );
      if (file == null) return;
      final result = await widget.api.uploadIdentityPhoto(
        await file.readAsBytes(),
        documentType: documentType,
        isGuardianDocument: isGuardian,
      );
      if (!mounted) return;
      setState(() {
        replacing = false;
        consent = false;
        recovered = null;
      });
      widget.onUploaded(result);
    } catch (e) {
      if (mounted) setState(() => error = _message(e));
    } finally {
      if (mounted) setState(() => busy = false);
      widget.onBusy(false);
    }
  }

  String _message(Object e) => switch (e) {
    NetworkException() => 'Chưa tải được ảnh vì mất kết nối. Vui lòng thử lại.',
    AppException() => e.message,
    PlatformException() =>
      'Không mở được máy ảnh hoặc thư viện ảnh. Hãy kiểm tra quyền của ứng dụng rồi thử lại.',
    _ => 'Chưa tải được ảnh. Vui lòng thử lại.',
  };

  Future<void> _view() async {
    final title = 'Ảnh ${identityDocumentLabel(widget.profile)}';
    late final image = widget.api.identityPhoto();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        insetPadding: const EdgeInsets.all(12),
        contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        title: Text(title),
        content: SizedBox(
          width: 600,
          height: MediaQuery.sizeOf(context).height * 0.6,
          child: FutureBuilder<Uint8List>(
            future: image,
            builder: (context, snapshot) {
              if (snapshot.data case final bytes?) {
                return InteractiveViewer(
                  maxScale: 5,
                  child: Center(
                    child: Image.memory(bytes, semanticLabel: title),
                  ),
                );
              }
              return Center(
                child: snapshot.hasError
                    ? const Text('Không tải được ảnh. Hãy đóng rồi thử lại.')
                    : const CircularProgressIndicator(),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
    // Đóng là bỏ ảnh giấy tờ khỏi bộ nhớ đệm.
    image.then((bytes) => MemoryImage(bytes).evict()).ignore();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final hasPhoto = widget.profile['hasIdentityPhoto'] == true;
    final uploadedAt = DateTime.tryParse(
      widget.profile['identityPhotoUploadedAt']?.toString() ?? '',
    );
    final enabled = widget.enabled && !busy;
    const secondary = TextStyle(color: AppColors.textSecondary);
    const danger = TextStyle(color: AppColors.error);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Bạn cần có ảnh giấy tờ để đăng ký giải. Nhân sự của giải mở ảnh này để đối chiếu khi check-in.',
          style: secondary,
        ),
        const SizedBox(height: 12),
        if (hasPhoto) ...[
          Row(
            children: [
              const Icon(Icons.check_circle_outline, color: AppColors.success),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Ảnh ${identityDocumentLabel(widget.profile)}${uploadedAt == null ? '' : ', tải lên ${localTime(uploadedAt)}'}.',
                ),
              ),
            ],
          ),
          if (widget.profile['isGuardianDocument'] == true &&
              widget.dateOfBirth != null &&
              !guardianAllowed)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Bạn đã đủ 14 tuổi, hãy thay bằng ảnh giấy tờ của chính mình.',
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _view,
                icon: const Icon(Icons.badge_outlined),
                label: const Text('Xem ảnh'),
              ),
              if (!replacing)
                OutlinedButton(
                  onPressed: enabled
                      ? () => setState(() {
                          replacing = true;
                          documentType =
                              widget.profile['identityDocumentType'] ==
                                  'passport'
                              ? 'passport'
                              : 'cccd';
                        })
                      : null,
                  child: const Text('Thay ảnh'),
                ),
            ],
          ),
        ],
        if (widget.notice != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                widget.notice!,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        if (!hasPhoto || replacing || recovered != null) ...[
          if (hasPhoto) const Divider(height: 32),
          DropdownButtonFormField<String>(
            key: ValueKey('document-$documentType'),
            initialValue: documentType,
            isExpanded: true,
            decoration: AppTheme.formField('Loại giấy tờ'),
            items: const [
              DropdownMenuItem(
                value: 'cccd',
                child: Text('CCCD hoặc thẻ Căn cước'),
              ),
              DropdownMenuItem(value: 'passport', child: Text('Hộ chiếu')),
            ],
            onChanged: enabled
                ? (value) => setState(() => documentType = value!)
                : null,
          ),
          const SizedBox(height: 8),
          Text(
            '${documentHints[documentType]} RaceDay không nhận CMND.',
            style: secondary,
          ),
          if (guardianAllowed)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Dùng giấy tờ của người giám hộ'),
              value: guardian,
              onChanged: enabled
                  ? (value) => setState(() => guardian = value!)
                  : null,
            ),
          CheckboxListTile(
            key: const Key('identity-consent'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            isError: consentMissing,
            title: Text(
              'Tôi đồng ý để RaceDay lưu ảnh giấy tờ tùy thân này để điền hồ sơ và đối chiếu khi check-in, theo Mục 11 của Điều khoản sử dụng. Tôi hiểu đây là dữ liệu cá nhân nhạy cảm và tôi có thể yêu cầu xóa bất cứ lúc nào.${isGuardian ? ' Người giám hộ đã đồng ý cho tải ảnh này.' : ''}',
              style: const TextStyle(fontSize: 14, height: 1.45),
            ),
            value: consent,
            onChanged: enabled
                ? (value) => setState(() {
                    consent = value!;
                    consentMissing = false;
                  })
                : null,
          ),
          if (consentMissing)
            Semantics(
              liveRegion: true,
              child: const Text(
                'Bạn cần tích ô đồng ý trước khi tải ảnh.',
                style: danger,
              ),
            ),
          TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const RunnerTermsScreen()),
            ),
            child: const Text('Xem Điều khoản sử dụng'),
          ),
          if (busy)
            const Row(
              children: [
                SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 10),
                Text('Đang tải ảnh…'),
              ],
            )
          else ...[
            if (recovered != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Ảnh bạn vừa chụp vẫn còn. Tích ô đồng ý rồi tải lên, không cần chụp lại.',
                    ),
                    FilledButton(
                      style: AppTheme.primaryAction,
                      onPressed: enabled ? _upload : null,
                      child: const Text('Tải ảnh vừa chụp'),
                    ),
                  ],
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  style: AppTheme.primaryAction,
                  onPressed: enabled ? () => _upload(ImageSource.camera) : null,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Chụp ảnh'),
                ),
                OutlinedButton.icon(
                  onPressed: enabled
                      ? () => _upload(ImageSource.gallery)
                      : null,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Chọn ảnh'),
                ),
                if (hasPhoto)
                  TextButton(
                    onPressed: () => setState(() {
                      replacing = false;
                      recovered = null;
                      consent = false;
                      consentMissing = false;
                      error = null;
                    }),
                    child: const Text('Hủy'),
                  ),
              ],
            ),
          ],
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(error!, style: danger),
              ),
            ),
        ],
      ],
    );
  }
}
