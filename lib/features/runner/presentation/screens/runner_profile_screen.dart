import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/errors/app_exceptions.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../domain/identity_photo.dart';
import '../../domain/profile_completeness.dart';
import '../../domain/runner_models.dart';
import '../../domain/registration_form_values.dart';
import '../../domain/registration_validation.dart';
import '../../domain/runner_repository.dart';
import '../../data/runner_activity_api.dart';
import '../widgets/activity_widgets.dart';
import '../widgets/identity_photo_field.dart';
import '../widgets/runner_terms_links.dart';
import '../../../authentication/presentation/screens/account_screen.dart';

class RunnerProfileScreen extends StatefulWidget {
  final UserEntity user;
  final RunnerRepository repository;
  final RunnerActivityApi? activityApi;
  final ImagePicker? imagePicker;

  /// Mở từ chỗ bị chặn vì hồ sơ chưa đủ: lưu đủ thì tự quay lại chỗ đó.
  final bool returnWhenComplete;

  const RunnerProfileScreen({
    super.key,
    required this.user,
    required this.repository,
    this.activityApi,
    this.imagePicker,
    this.returnWhenComplete = false,
  });

  @override
  State<RunnerProfileScreen> createState() => _RunnerProfileScreenState();
}

class _RunnerProfileScreenState extends State<RunnerProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _idNumberController = TextEditingController();
  late final activityApi =
      widget.activityApi ?? RunnerActivityApi(token: widget.user.token);

  RunnerProfile? profile;
  DateTime? dateOfBirth;
  int gender = 0;
  bool loading = true;
  bool saving = false;
  bool uploadingAvatar = false;
  bool uploadingPhoto = false;
  String? error;
  String? success;
  String? photoNotice;

  /// Các ô vừa bị sửa theo CCCD, để VĐV kiểm tra lại trước khi lưu.
  Set<String> corrected = {};

  Map<String, dynamic> get fields =>
      profile?.fields ?? const <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _idNumberController.dispose();
    super.dispose();
  }

  int _genderCode(dynamic value) {
    return switch (registrationGender(value, fromProfile: true)) {
      'Male' => 1,
      'Female' => 2,
      _ => 0,
    };
  }

  Future<void> _load() async {
    if (uploadingPhoto) return;
    setState(() {
      loading = true;
      error = null;
      success = null;
      photoNotice = null;
      corrected = {};
    });
    try {
      final loaded = await widget.repository.profile();
      if (!mounted) return;
      setState(() {
        profile = loaded;
        _nameController.text = loaded.fields['fullName']?.toString() ?? '';
        _phoneController.text = loaded.fields['phone']?.toString() ?? '';
        _idNumberController.text = loaded.fields['idNumber']?.toString() ?? '';
        dateOfBirth = DateTime.tryParse(
          registrationBirthDate(loaded.fields['dateOfBirth']),
        );
        gender = _genderCode(loaded.fields['gender']);
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = _message(e);
      });
    }
  }

  String _message(Object exception) => exception is AppException
      ? exception.message
      : exception.toString().replaceFirst('Exception: ', '');

  Future<void> _selectDate() async {
    final today = DateTime.now();
    final firstDate = runnerBirthDateAtAge(today, 100);
    final lastDate = runnerBirthDateAtAge(today, 5);
    final currentDate =
        dateOfBirth ?? DateTime(today.year - 25, today.month, today.day);
    final initialDate = currentDate.isBefore(firstDate)
        ? firstDate
        : currentDate.isAfter(lastDate)
        ? lastDate
        : currentDate;
    final selected = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: 'Chọn ngày sinh',
      cancelText: 'Hủy',
      confirmText: 'Chọn',
    );
    if (selected != null) {
      setState(() {
        dateOfBirth = selected;
        corrected.remove('dateOfBirth');
        success = null;
      });
    }
  }

  String? get _birthDate => dateOfBirth == null
      ? null
      : '${dateOfBirth!.year.toString().padLeft(4, '0')}-'
            '${dateOfBirth!.month.toString().padLeft(2, '0')}-'
            '${dateOfBirth!.day.toString().padLeft(2, '0')}';

  String? get _idNumberProblem => identityNumberProblem(
    _idNumberController.text,
    fields['hasIdentityPhoto'] == true
        ? fields['identityDocumentType'] as String?
        : null,
  );

  /// Số đã lưu từ trước mà không đổi thì không chặn lưu các ô khác, chỉ nhắc dưới ô.
  bool get _idNumberChanged =>
      _idNumberController.text.trim().toUpperCase() !=
      (fields['idNumber']?.toString() ?? '').trim().toUpperCase();

  /// Ảnh đã được lưu. Các ô điền theo CCCD chỉ được lưu khi VĐV bấm «Lưu hồ sơ».
  void _photoUploaded(Json result) {
    if (!mounted) return;
    final card = result['fields'];
    final filled = applyCardFields({
      'fullName': _nameController.text,
      'idNumber': _idNumberController.text,
      'dateOfBirth': _birthDate ?? '',
      'gender': {1: 'Male', 2: 'Female'}[gender] ?? '',
    }, card is Map ? Json.from(card) : const {});
    final missing = [
      ...?(fields['missingProfileFields'] as List?)?.where(
        (field) => field != 'identityPhoto',
      ),
    ];
    setState(() {
      profile = RunnerProfile({
        ...fields,
        'hasIdentityPhoto': true,
        'identityPhotoUploadedAt': result['uploadedAt'],
        'identityDocumentType': result['documentType'],
        'isGuardianDocument': result['isGuardianDocument'],
        'missingProfileFields': missing,
      });
      final values = filled.values;
      if (values['fullName'] case final name?) _nameController.text = name;
      if (values['idNumber'] case final id?) _idNumberController.text = id;
      if (values['dateOfBirth'] case final date?) {
        dateOfBirth = DateTime.tryParse(date);
      }
      if (values['gender'] case final value?) gender = _genderCode(value);
      corrected = filled.corrected;
      success = null;
      photoNotice = values.isNotEmpty
          ? 'Đã lưu ảnh và điền thông tin theo CCCD. Kiểm tra lại rồi bấm «Lưu hồ sơ».'
          : missing.isNotEmpty
          ? 'Đã lưu ảnh. Nhập đủ thông tin bên dưới rồi bấm «Lưu hồ sơ».'
          : 'Đã lưu ảnh.';
    });
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    final birthDate = registrationBirthDate(dateOfBirth?.toIso8601String());
    final dateError = validateRegistrationField('dateOfBirth', birthDate);
    if (dateError != null) {
      setState(() {
        error = dateError;
        success = null;
      });
      return;
    }

    setState(() {
      saving = true;
      error = null;
      success = null;
    });

    try {
      final body = <String, dynamic>{
        'fullName': _nameController.text.trim(),
        'phone': _phoneController.text.trim(),
        'dateOfBirth': birthDate.isEmpty ? null : birthDate,
        'gender': gender,
        'avatarUrl': fields['avatarUrl'],
        // Empty string tells the API that the runner cleared this field.
        'idNumber': _idNumberController.text.trim(),
      };
      final updated = await widget.repository.updateProfile(body);
      if (!mounted) return;
      setState(() {
        profile = updated;
        _nameController.text = updated.fields['fullName']?.toString() ?? '';
        _phoneController.text = updated.fields['phone']?.toString() ?? '';
        _idNumberController.text = updated.fields['idNumber']?.toString() ?? '';
        dateOfBirth = DateTime.tryParse(
          registrationBirthDate(updated.fields['dateOfBirth']),
        );
        gender = _genderCode(updated.fields['gender']);
        saving = false;
        success = 'Đã lưu hồ sơ runner.';
        photoNotice = null;
        corrected = {};
      });
      if (widget.returnWhenComplete &&
          missingProfileLabels(updated.fields).isEmpty) {
        activityMessage(context, 'Đã lưu hồ sơ runner.');
        Navigator.pop(context);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = _message(e);
      });
    }
  }

  Future<void> _avatar() async {
    setState(() {
      uploadingAvatar = true;
      error = null;
    });
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'gif'],
      );
      if (file == null) return;
      final length = await file.length();
      if (length != null && length > 2 * 1024 * 1024) {
        throw Exception('Ảnh đại diện tối đa 2MB.');
      }
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || bytes.length > 2 * 1024 * 1024) {
        throw Exception('Ảnh đại diện phải có dữ liệu và tối đa 2MB.');
      }
      final updated = await RunnerActivityApi(
        token: widget.user.token,
      ).uploadAvatar(file.name, bytes);
      if (mounted) {
        setState(() {
          profile = updated;
          success = 'Đã cập nhật ảnh đại diện.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = _message(e));
    } finally {
      if (mounted) setState(() => uploadingAvatar = false);
    }
  }

  Future<void> _changePassword() async {
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => AccountScreen(
          action: AccountAction.change,
          token: widget.user.token,
        ),
      ),
    );
    if (mounted && result != null) activityMessage(context, result);
  }

  String _dateLabel(DateTime? value) {
    if (value == null) return 'Chưa cập nhật';
    return '${value.day.toString().padLeft(2, '0')}/'
        '${value.month.toString().padLeft(2, '0')}/'
        '${value.year}';
  }

  int get _completedFields => [
    _nameController.text.trim().isNotEmpty,
    _phoneController.text.trim().isNotEmpty,
    dateOfBirth != null,
    gender != 0,
    _idNumberController.text.trim().isNotEmpty,
    fields['hasIdentityPhoto'] == true,
  ].where((complete) => complete).length;

  /// [field]: ô có thể điền theo CCCD, bị sửa thì ghi chú dưới ô.
  InputDecoration _decoration(
    String label, {
    Widget? suffixIcon,
    String? field,
    String? helperText,
  }) => InputDecoration(
    labelText: label,
    suffixIcon: suffixIcon,
    helperText: corrected.contains(field) ? 'Đã sửa theo CCCD' : helperText,
    helperMaxLines: 3,
    errorMaxLines: 3,
    filled: true,
    fillColor: AppColors.surfaceMuted,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());

    if (profile == null) {
      return Center(
        child: _MessageCard(
          message: error ?? 'Chưa tải được hồ sơ runner.',
          onRetry: _load,
        ),
      );
    }

    final name = _nameController.text.trim().isEmpty
        ? widget.user.username
        : _nameController.text.trim();
    final email = fields['email']?.toString() ?? widget.user.email ?? '';
    final progress = _completedFields / 6;
    final missing = missingProfileLabels(fields);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 660),
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Hồ sơ runner',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                    ),
                  ),
                  IconButton(
                    onPressed: _load,
                    tooltip: 'Tải lại hồ sơ',
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _ProfileHeader(
                name: name,
                username:
                    fields['username']?.toString() ?? widget.user.username,
                avatarUrl: mediaUrl(fields['avatarUrl'] as String?),
                completedFields: _completedFields,
                progress: progress,
                uploadingAvatar: uploadingAvatar,
                onAvatar: uploadingAvatar || saving ? null : _avatar,
                onChangePassword: _changePassword,
              ),
              const SizedBox(height: 16),
              if (error != null) ...[
                _MessageCard(message: error!, isError: true),
                const SizedBox(height: 12),
              ],
              if (success != null) ...[
                _MessageCard(message: success!, isSuccess: true),
                const SizedBox(height: 12),
              ],
              if (missing.isNotEmpty) ...[
                _MessageCard(
                  message:
                      'Hồ sơ chưa đủ để đăng ký giải. Còn thiếu: ${missing.map((label) => label[0].toLowerCase() + label.substring(1)).join(', ')}.',
                ),
                const SizedBox(height: 12),
              ],
              _SectionCard(
                icon: Icons.badge_outlined,
                title: 'Ảnh giấy tờ tùy thân',
                subtitle: fields['hasIdentityPhoto'] == true
                    ? 'Đã có ảnh'
                    : 'Chưa có ảnh',
                children: [
                  IdentityPhotoField(
                    profile: fields,
                    dateOfBirth: dateOfBirth,
                    api: activityApi,
                    picker: widget.imagePicker,
                    enabled: !saving,
                    notice: photoNotice,
                    onBusy: (busy) {
                      if (mounted) setState(() => uploadingPhoto = busy);
                    },
                    onUploaded: _photoUploaded,
                  ),
                ],
              ),
              Form(
                key: _formKey,
                child: Column(
                  children: [
                    _SectionCard(
                      icon: Icons.person_outline,
                      title: 'Thông tin cá nhân',
                      subtitle: 'Tên, liên hệ và giấy tờ của bạn',
                      children: [
                        TextFormField(
                          controller: _nameController,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          decoration: _decoration(
                            'Họ và tên',
                            field: 'fullName',
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Vui lòng nhập họ tên.';
                            }
                            if (value.trim().length > 100) {
                              return 'Họ tên tối đa 100 ký tự.';
                            }
                            return null;
                          },
                          onChanged: (_) => setState(() {
                            corrected.remove('fullName');
                            success = null;
                          }),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _phoneController,
                          keyboardType: TextInputType.phone,
                          textInputAction: TextInputAction.next,
                          decoration: _decoration(
                            'Số điện thoại',
                            suffixIcon: const Icon(Icons.phone_outlined),
                          ),
                          validator: (value) {
                            final phone = value?.trim() ?? '';
                            if (phone.isEmpty) return null;
                            if (!RegExp(r'^(0|\+84)(3|5|7|8|9)\d{8}$').hasMatch(
                              phone.replaceAll(RegExp(r'[\s.\-()]'), ''),
                            )) {
                              return 'Nhập số di động Việt Nam hợp lệ.';
                            }
                            return null;
                          },
                          onChanged: (_) => setState(() => success = null),
                        ),
                        const SizedBox(height: 14),
                        InkWell(
                          onTap: _selectDate,
                          borderRadius: BorderRadius.circular(14),
                          child: InputDecorator(
                            decoration: _decoration(
                              'Ngày sinh',
                              field: 'dateOfBirth',
                              suffixIcon: const Icon(
                                Icons.calendar_month_outlined,
                              ),
                            ),
                            child: Text(
                              _dateLabel(dateOfBirth),
                              style: TextStyle(
                                color: dateOfBirth == null
                                    ? AppColors.textMuted
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                        if (dateOfBirth != null)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () => setState(() {
                                dateOfBirth = null;
                                corrected.remove('dateOfBirth');
                                success = null;
                              }),
                              icon: const Icon(Icons.close, size: 16),
                              label: const Text('Xóa ngày sinh'),
                            ),
                          ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<int>(
                          key: ValueKey('gender-$gender'),
                          initialValue: gender,
                          decoration: _decoration('Giới tính', field: 'gender'),
                          items: const [
                            DropdownMenuItem(
                              value: 0,
                              child: Text('Chưa chọn'),
                            ),
                            DropdownMenuItem(value: 1, child: Text('Nam')),
                            DropdownMenuItem(value: 2, child: Text('Nữ')),
                          ],
                          onChanged: (value) => setState(() {
                            gender = value ?? 0;
                            corrected.remove('gender');
                            success = null;
                          }),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _idNumberController,
                          textCapitalization: TextCapitalization.characters,
                          textInputAction: TextInputAction.done,
                          decoration: _decoration(
                            'Số CCCD hoặc hộ chiếu',
                            field: 'idNumber',
                            helperText: _idNumberChanged
                                ? null
                                : _idNumberProblem,
                            suffixIcon: const Icon(Icons.badge_outlined),
                          ),
                          validator: (_) =>
                              _idNumberChanged ? _idNumberProblem : null,
                          onChanged: (_) => setState(() {
                            corrected.remove('idNumber');
                            success = null;
                          }),
                        ),
                      ],
                    ),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton.icon(
                        onPressed: saving || uploadingAvatar || uploadingPhoto
                            ? null
                            : _save,
                        icon: saving
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.save_outlined),
                        label: Text(saving ? 'Đang lưu…' : 'Lưu hồ sơ'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primaryDark,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    _SectionCard(
                      icon: Icons.lock_outline,
                      title: 'Thông tin tài khoản',
                      subtitle: 'Tài khoản dùng để đăng nhập RaceDay',
                      children: [
                        _ReadOnlyField(
                          label: 'Email tài khoản',
                          value: email.isEmpty ? 'Chưa cập nhật' : email,
                          icon: Icons.mail_outline,
                        ),
                        const SizedBox(height: 12),
                        const _ReadOnlyField(
                          label: 'Vai trò',
                          value: 'Vận động viên',
                          icon: Icons.directions_run,
                        ),
                        const RunnerTermsLinks(),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  final String name;
  final String username;
  final String avatarUrl;
  final int completedFields;
  final double progress;
  final bool uploadingAvatar;
  final VoidCallback? onAvatar;
  final VoidCallback onChangePassword;

  const _ProfileHeader({
    required this.name,
    required this.username,
    required this.avatarUrl,
    required this.completedFields,
    required this.progress,
    required this.uploadingAvatar,
    required this.onAvatar,
    required this.onChangePassword,
  });

  @override
  Widget build(BuildContext context) {
    const secondary = Color(0xFFDCE5F2);
    const avatarPlaceholder = ColoredBox(
      color: AppColors.primaryLight,
      child: Icon(Icons.person_outline_rounded, color: AppColors.primaryDark),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.textPrimary, Color(0xFF28405C)],
          begin: Alignment.centerLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox.square(
                  dimension: 54,
                  child: ClipOval(
                    child: avatarUrl.isEmpty
                        ? avatarPlaceholder
                        : Image.network(
                            avatarUrl,
                            cacheWidth: 216,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => avatarPlaceholder,
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '@$username',
                        style: const TextStyle(color: secondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Độ hoàn thiện hồ sơ',
                    style: TextStyle(color: secondary),
                  ),
                ),
                Text(
                  '$completedFields/6',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                backgroundColor: const Color(0xFF405570),
                color: const Color(0xFFFFA77F),
                semanticsLabel: 'Độ hoàn thiện hồ sơ',
              ),
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: onAvatar,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    disabledForegroundColor: secondary,
                  ),
                  icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                  label: Text(
                    uploadingAvatar ? 'Đang tải ảnh…' : 'Đổi ảnh đại diện',
                  ),
                ),
                TextButton.icon(
                  onPressed: onChangePassword,
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  icon: const Icon(Icons.lock_outline_rounded, size: 18),
                  label: const Text('Đổi mật khẩu'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;

  const _SectionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 14),
    elevation: 0,
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: const BorderSide(color: AppColors.border),
    ),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: AppColors.primaryDark, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          ...children,
        ],
      ),
    ),
  );
}

class _ReadOnlyField extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;

  const _ReadOnlyField({
    required this.label,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      filled: true,
      fillColor: const Color(0xFFF1F5F9),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
    child: Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: AppColors.textSecondary),
    ),
  );
}

class _MessageCard extends StatelessWidget {
  final String message;
  final bool isError;
  final bool isSuccess;
  final VoidCallback? onRetry;

  const _MessageCard({
    required this.message,
    this.isError = false,
    this.isSuccess = false,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final color = isError
        ? AppColors.error
        : isSuccess
        ? AppColors.success
        : AppColors.textSecondary;
    final background = isError
        ? AppColors.errorBg
        : isSuccess
        ? AppColors.successBg
        : Colors.white;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isError
              ? AppColors.errorBorder
              : isSuccess
              ? AppColors.success.withValues(alpha: 0.25)
              : AppColors.border,
        ),
      ),
      child: Row(
        children: [
          Icon(
            isError
                ? Icons.error_outline
                : isSuccess
                ? Icons.check_circle_outline
                : Icons.info_outline,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: TextStyle(color: color)),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Thử lại')),
        ],
      ),
    );
  }
}
