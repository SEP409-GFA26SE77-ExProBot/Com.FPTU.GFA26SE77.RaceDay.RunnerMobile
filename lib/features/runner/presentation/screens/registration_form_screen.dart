import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/errors/app_exceptions.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../data/registration_draft_store.dart';
import '../../domain/profile_completeness.dart';
import '../../domain/runner_models.dart';
import '../../domain/runner_repository.dart';
import '../../domain/registration_form_rules.dart';
import '../../domain/registration_form_values.dart';
import '../../domain/registration_group.dart';
import '../../domain/registration_validation.dart';
import '../widgets/runner_widgets.dart';
import '../widgets/event_runner_info.dart';
import '../widgets/pledge_widgets.dart';
import '../widgets/profile_incomplete_panel.dart';
import '../widgets/runner_terms_links.dart';
import '../../data/registration_groups_api.dart';
import '../../data/runner_activity_api.dart';
import 'payment_screen.dart';

class RegistrationFormScreen extends StatefulWidget {
  final RaceDetail race;
  final RaceDistance? distance;
  final UserEntity user;
  final RunnerRepository repository;
  final Registration? existing, resumeRegistration;
  final Json? groupMember;
  final int? memberNumber;

  /// Cả nhóm theo thứ tự, để báo email trùng.
  final List<Json> groupMembers;
  final RegistrationGroupsApi? groupsApi;
  final RunnerActivityApi? activityApi;
  const RegistrationFormScreen({
    super.key,
    required this.race,
    this.distance,
    required this.user,
    required this.repository,
    this.existing,
    this.resumeRegistration,
    this.groupMember,
    this.memberNumber,
    this.groupMembers = const [],
    this.groupsApi,
    this.activityApi,
  });
  @override
  State<RegistrationFormScreen> createState() => _RegistrationFormScreenState();
}

class _RegistrationFormScreenState extends State<RegistrationFormScreen> {
  static const labels = {
    'fullName': 'Họ và tên *',
    'email': 'Email *',
    'phone': 'Số điện thoại *',
    'dateOfBirth': 'Ngày sinh *',
    'idNumber': 'CCCD / hộ chiếu *',
    'bibName': 'Tên trên BIB',
    'emergencyName': 'Người liên hệ khẩn cấp *',
    'emergencyPhone': 'SĐT khẩn cấp *',
  };
  static const steps = [
    'Chọn cự ly',
    'Thông tin cá nhân',
    'Thông tin y tế',
    'Thanh toán',
  ];
  late final fields = {
    for (final key in labels.keys) key: TextEditingController(),
  };
  late final drafts = RegistrationDraftStore(
    widget.user.id ?? widget.user.username,
    widget.race.id,
  );
  late final activityApi =
      widget.activityApi ?? RunnerActivityApi(token: widget.user.token);
  late final groupsApi =
      widget.groupsApi ?? RegistrationGroupsApi(token: widget.user.token);
  final scroll = ScrollController();
  List<String> medical = [];
  Map<String, String> errors = {};
  String? distanceId,
      gender,
      blood,
      shirtSize,
      relation,
      certUrl,
      certName,
      error;
  Uint8List? certBytes;
  Registration? pending;
  bool loading = true,
      busy = false,
      liability = false,
      terms = false,
      uncertain = false;
  int step = 0;

  /// Size áo của giải; null khi đang tải.
  List<String>? eventSizes;
  List<String> get shirtSizeOptions {
    // Đơn đã lưu được giữ size cũ dù BTC đã bỏ size đó.
    final saved = (widget.existing ?? pending)?.data['shirtSize'] as String?;
    final sizes = eventSizes ?? [?shirtSize];
    return [
      if (saved != null && saved.isNotEmpty && !sizes.contains(saved)) saved,
      ...sizes,
    ];
  }

  /// Bản nháp có thể còn size BTC đã bỏ: coi như chưa chọn.
  String? get selectedShirtSize =>
      shirtSizeOptions.contains(shirtSize) ? shirtSize : null;
  RaceDistance? get distance =>
      widget.race.distances.where((d) => d.id == distanceId).firstOrNull;
  bool get resubmitting => widget.existing != null;
  bool get editingMember => widget.memberNumber != null;
  bool get reviewingPending => pending != null && !resubmitting;
  bool get editingEnabled => !busy && !reviewingPending;
  bool registrationCheckFailed = false;

  /// Đơn đã tạo từ trước vẫn thanh toán tiếp như cũ; chỉ chặn khi đang khai mới hoặc nộp lại.
  bool get refused => !reviewingPending && hasMedicalCondition(medical);
  bool get isProxy => editingMember
      ? (widget.groupMember?['isSelf'] != true)
      : (widget.existing?.isProxy ?? false);

  /// Các mục hồ sơ còn thiếu của chính chủ: thiếu thì chưa mở form.
  List<String> missingProfile = [];

  /// Số giấy tờ của chính chủ lấy theo hồ sơ nên khóa ô nhập.
  bool idFromProfile = false;

  /// Hồ sơ lúc điền form, lưu cùng nháp để biết hồ sơ có đổi sau đó không.
  String? profileVersion;

  /// Người được đăng ký hộ: nhập email trước, tra xong thì các ô khác mới mở.
  bool get emailFirst => editingMember && isProxy;
  MemberLookup? lookup;
  Future<void>? emailCheck;
  bool lookupFailed = false;
  bool get emailReady =>
      !emailFirst || (lookup != null && lookup!.error == null);

  /// Ô lấy từ hồ sơ của thành viên, chỉ xem.
  Map<String, String> get lockedFields => lookup?.locked ?? const {};

  @override
  void initState() {
    super.initState();
    _prefill();
    _loadShirtSizes();
  }

  Future<void> _loadShirtSizes() async {
    List<String> sizes;
    try {
      sizes = eventShirtSizes(await activityApi.apparel(widget.race.id));
    } catch (_) {
      // Vẫn cho đăng ký; máy chủ kiểm tra lại size khi nhận đơn.
      sizes = defaultShirtSizes;
    }
    if (mounted) setState(() => eventSizes = sizes);
  }

  Future<void> _prefill() async {
    setState(() {
      loading = true;
      error = null;
      missingProfile = [];
      registrationCheckFailed = !resubmitting && !editingMember;
    });
    if (editingMember) {
      final member = widget.groupMember ?? {};
      if (isProxy) {
        _fill(member);
      } else {
        try {
          await _fillOwn(member['fullName'] == null ? null : member);
        } catch (e) {
          _fillWithoutProfile(e);
        }
      }
      if (!mounted) return;
      setState(() {
        distanceId = widget.distance?.id;
        liability = true;
        step = 1;
        loading = false;
      });
      if (emailFirst) await _checkEmail();
      return;
    }
    try {
      final draft = await drafts.read();
      Registration? resume = widget.resumeRegistration;
      if (!resubmitting && resume == null) {
        resume = (await widget.repository.registrations())
            .where(
              (r) =>
                  r.eventId == widget.race.id &&
                  !r.isProxy &&
                  r.groupId == null &&
                  r.status == 'pending_payment',
            )
            .firstOrNull;
      }
      if (!resubmitting && resume != null) {
        final saved = await widget.repository.registration(resume.id);
        if (!mounted) return;
        registrationCheckFailed = false;
        if (saved.status == 'cancelled') {
          await _resetCancelled();
        } else if (saved.status != 'pending_payment') {
          await _finish(saved);
        } else {
          _restorePending(saved);
        }
        if (mounted) setState(() => loading = false);
        return;
      }
      registrationCheckFailed = false;
      if (resubmitting) {
        _fill(widget.existing!.data);
      } else {
        await _fillOwn(draft);
      }
      if (!mounted) return;
      distanceId =
          widget.existing?.distanceId ??
          draft?['distanceId'] as String? ??
          widget.distance?.id;
      if (distance == null) distanceId = null;
      if (resubmitting) {
        // Nội dung xác nhận đã đổi, VĐV phải tự tích lại.
        liability = false;
        step = 1;
      }
    } catch (e) {
      if (!mounted) return;
      _fillWithoutProfile(e);
    }
    if (mounted) setState(() => loading = false);
  }

  void _fillWithoutProfile(Object e) {
    error = registrationCheckFailed
        ? 'Chưa kiểm tra được đơn đăng ký hiện có. Vui lòng thử lại trước khi tiếp tục. $e'
        : 'Chưa tải được hồ sơ. Bạn có thể tự điền thông tin. $e';
    fields['fullName']!.text = widget.user.fullName ?? '';
    fields['email']!.text = widget.user.email ?? '';
  }

  /// Điền form của chính chủ từ hồ sơ hoặc từ bản đã lưu. Số giấy tờ luôn theo hồ sơ. Hồ sơ đổi sau lần lưu
  /// (ví dụ vừa sửa theo CCCD) thì họ tên, ngày sinh, giới tính cũng lấy lại theo hồ sơ.
  Future<void> _fillOwn(Json? saved) async {
    Json? me;
    try {
      me = (await widget.repository.profile()).fields;
    } catch (_) {
      // Có bản đã lưu thì vẫn điền tiếp được, máy chủ kiểm hồ sơ khi nhận đơn.
      if (saved == null) rethrow;
    }
    if (!mounted) return;
    _fill(saved ?? me!, fromProfile: saved == null);
    if (me == null) return;
    missingProfile = missingProfileLabels(me);
    final idNumber = me['idNumber']?.toString().trim() ?? '';
    idFromProfile = idNumber.isNotEmpty;
    if (idFromProfile) fields['idNumber']!.text = idNumber;
    profileVersion = jsonEncode([
      me['fullName'],
      me['dateOfBirth'],
      me['gender'],
    ]);
    if (saved == null || saved['_profile'] == profileVersion) return;
    final name = me['fullName']?.toString().trim() ?? '';
    if (name.isNotEmpty) fields['fullName']!.text = name;
    final birthDate = registrationBirthDate(me['dateOfBirth']);
    if (birthDate.isNotEmpty) fields['dateOfBirth']!.text = birthDate;
    gender = registrationGender(me['gender'], fromProfile: true) ?? gender;
  }

  /// Tra email của người được đăng ký hộ khi rời ô, bấm Enter, «Thử lại» hoặc «Tiếp tục».
  Future<void> _checkEmail() async {
    final email = fields['email']!.text.trim();
    if (!mounted || email.isEmpty || lookup != null) return;
    final duplicate = duplicateEmailNumber(
      widget.groupMembers,
      widget.memberNumber!,
      email,
    );
    final invalid =
        validateRegistrationField('email', email) ??
        (duplicate == null
            ? null
            : 'Email trùng với người $duplicate trong nhóm.');
    if (invalid != null) {
      setState(() => errors['email'] = invalid);
      return;
    }
    await (emailCheck ??= _lookupEmail(email));
  }

  Future<void> _lookupEmail(String email) async {
    setState(() {
      lookupFailed = false;
      errors.remove('email');
    });
    MemberLookup? found;
    String? problem;
    try {
      final self = widget.groupMembers.indexWhere((m) => m['isSelf'] == true);
      found = MemberLookup.fromJson(
        await groupsApi.lookupMember(widget.race.id, email),
        selfNumber: self < 0 ? null : self + 1,
      );
      problem = found.error;
    } catch (e) {
      // Máy chủ từ chối thì hiện lý do; mất mạng hoặc máy chủ lỗi thì mời thử lại.
      problem = e is AppException && (e.statusCode ?? 500) < 500
          ? e.message
          : 'Chưa kiểm tra được email.';
    }
    // Email đã bị sửa trong lúc chờ: kết quả này không còn dùng.
    if (!mounted || fields['email']!.text.trim() != email) return;
    setState(() {
      emailCheck = null;
      lookup = found;
      lookupFailed = found == null;
      if (problem != null) errors['email'] = problem;
    });
  }

  void _fill(Json data, {bool fromProfile = false}) {
    for (final key in fields.keys) {
      fields[key]!.text = data[key]?.toString() ?? '';
    }
    fields['dateOfBirth']!.text = registrationBirthDate(data['dateOfBirth']);
    gender = registrationGender(data['gender'], fromProfile: fromProfile);
    blood = bloodOptions.contains(data['bloodType'])
        ? data['bloodType'] as String
        : null;
    final savedSize = data['shirtSize']?.toString() ?? '';
    shirtSize = savedSize.isEmpty ? null : savedSize;
    relation = emergencyRelations.contains(data['emergencyRelation'])
        ? data['emergencyRelation'] as String
        : null;
    medical = registrationMedicalCodes(data['medicalCodes']);
    certName = data['healthCertFileName'] as String?;
    certUrl = data['healthCertUrl'] as String?;
    liability = data['liabilityAccepted'] == true;
    terms = data['paymentTermsAccepted'] == true;
  }

  Json _data() => {
    'distanceId': distanceId,
    for (final key in fields.keys) key: fields[key]!.text.trim(),
    'gender': gender,
    'bloodType': blood,
    'shirtSize': selectedShirtSize,
    'emergencyRelation': relation,
    'medicalCodes': medical,
    'healthCertUrl': certUrl,
    'healthCertFileName': certUrl == null ? null : certName,
    'liabilityAccepted': liability,
    'paymentTermsAccepted': terms,
    // Ô lấy từ hồ sơ của thành viên thì để trống, máy chủ tự lấy giá trị thật.
    for (final key in lockedFields.keys) key: key == 'dateOfBirth' ? null : '',
  };

  /// Bản lưu trong máy, thêm các khóa không gửi lên máy chủ.
  Json _savedData() => {
    ..._data(),
    '_profile': ?profileVersion,
    if (lockedFields.isNotEmpty) '_locked': lockedFields,
  };

  Future<void> _save() async {
    if (!editingMember) await drafts.save(_savedData());
  }

  void _restorePending(Registration reg) {
    setState(() {
      pending = reg;
      _fill(reg.data);
      // Creating a saved registration requires acceptance; the read DTO omits it.
      liability = true;
      distanceId = reg.distanceId;
      certBytes = null;
      step = 1;
      errors = {};
      error = null;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void _changeStep(int next) {
    setState(() {
      step = next;
      errors = {};
      error = null;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  bool _validate(int at) {
    final found = at == 1 && !emailReady
        ? {
            'email':
                errors['email'] ??
                validateRegistrationField('email', fields['email']!.text) ??
                'Chưa kiểm tra được email.',
          }
        : validateRunnerStep(
            at,
            _data(),
            locked: [...lockedFields.keys, if (idFromProfile) 'idNumber'],
          );
    if (found.isEmpty) return true;
    setState(() {
      step = at;
      errors = found;
      error = 'Vui lòng kiểm tra các thông tin được đánh dấu.';
    });
    if (scroll.hasClients) scroll.jumpTo(0);
    return false;
  }

  Future<void> _next() async {
    if (emailFirst && lookup == null) {
      setState(() => busy = true);
      await _checkEmail();
      if (!mounted) return;
      setState(() => busy = false);
    }
    if (!_validate(step)) return;
    await _save();
    if (mounted) _changeStep(step + 1);
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    scroll.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final first = runnerBirthDateAtAge(now, 100);
    final last = runnerBirthDateAtAge(now, 5);
    final saved = DateTime.tryParse(fields['dateOfBirth']!.text);
    final chosen = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      initialDate:
          saved != null && !saved.isBefore(first) && !saved.isAfter(last)
          ? saved
          : DateTime(now.year - 25),
    );
    if (chosen != null && mounted) {
      setState(() {
        fields['dateOfBirth']!.text = DateFormat('yyyy-MM-dd').format(chosen);
        errors.remove('dateOfBirth');
      });
    }
  }

  Future<void> _chooseFile() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
      );
      if (result.isEmpty) return;
      final file = result.single;
      final size = await file.length();
      final sizeError = size == null
          ? null
          : validateHealthFile(file.name, size);
      if (sizeError != null) throw AppException(sizeError);
      final bytes = await file.readAsBytes();
      final invalid = validateHealthFile(file.name, bytes.length);
      if (invalid != null) throw AppException(invalid);
      if (!mounted) return;
      setState(() {
        certName = file.name;
        certBytes = bytes;
        certUrl = null;
        errors.remove('healthCert');
      });
    } catch (e) {
      if (mounted) setState(() => errors['healthCert'] = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<Registration?> _recover() async =>
      (await widget.repository.registrations())
          .where(
            (r) =>
                r.eventId == widget.race.id &&
                !r.isProxy &&
                r.groupId == null &&
                r.distanceId == distanceId &&
                r.status != 'cancelled',
          )
          .firstOrNull;

  Future<void> _finish(Registration reg) async {
    await drafts.clear();
    if (!mounted) return;
    setState(() => busy = false);
    Navigator.pop(context, reg);
  }

  Future<void> _resetCancelled() async {
    await drafts.clear();
    if (!mounted) return;
    setState(() {
      for (final MapEntry(:key, value: c) in fields.entries) {
        // Số giấy tờ theo hồ sơ thì giữ lại vì ô này đang khóa.
        if (key != 'idNumber' || !idFromProfile) c.clear();
      }
      distanceId = null;
      gender = null;
      blood = null;
      shirtSize = null;
      relation = null;
      medical = [];
      certName = null;
      certUrl = null;
      certBytes = null;
      pending = null;
      liability = false;
      terms = false;
      uncertain = false;
      registrationCheckFailed = false;
    });
    _changeStep(0);
  }

  Future<void> _pay(Registration reg) async {
    if (reg.status == 'cancelled') {
      await _resetCancelled();
      return;
    }
    if (reg.status != 'pending_payment') {
      await _finish(reg);
      return;
    }
    if (!mounted) return;
    _restorePending(reg);
    setState(() => busy = false);
    final outcome = await Navigator.push<PaymentOutcome>(
      context,
      MaterialPageRoute(
        builder: (_) => PaymentScreen(
          repository: widget.repository,
          registrationId: reg.id,
          user: widget.user,
        ),
      ),
    );
    if (!mounted) return;
    if (outcome == PaymentOutcome.cancelled) {
      await _resetCancelled();
    } else if (outcome == PaymentOutcome.paid) {
      await _finish(await widget.repository.registration(reg.id));
    } else {
      final saved = await widget.repository.registration(reg.id);
      if (!mounted) return;
      if (saved.status == 'cancelled') {
        await _resetCancelled();
        return;
      }
      if (saved.status != 'pending_payment') {
        await _finish(saved);
        return;
      }
      _restorePending(saved);
    }
  }

  Future<void> _continuePayment() async {
    if (busy || pending == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await _pay(await widget.repository.registration(pending!.id));
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _submit() async {
    if (busy || loading || registrationCheckFailed) return;
    if (editingMember) {
      if (!_validate(1) || !_validate(2)) return;
      setState(() {
        busy = true;
        error = null;
      });
      try {
        if (certBytes != null) {
          final uploaded = await widget.repository.upload(
            certName!,
            certBytes!,
          );
          certUrl = uploaded['fileUrl'] as String;
          certName = uploaded['fileName'] as String? ?? certName;
          certBytes = null;
        }
        if (mounted) Navigator.pop(context, _savedData());
      } catch (e) {
        if (mounted) setState(() => error = e.toString());
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    if (reviewingPending) {
      await _continuePayment();
      return;
    }
    for (var i = resubmitting ? 1 : 0; i < (resubmitting ? 3 : 4); i++) {
      if (!_validate(i)) return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (uncertain) {
        final recovered = resubmitting
            ? await widget.repository.registration(widget.existing!.id)
            : await _recover();
        if (recovered != null &&
            (!resubmitting || recovered.status != 'rejected')) {
          if (resubmitting) {
            await _finish(recovered);
          } else {
            await _pay(recovered);
          }
          return;
        }
      }
      final fresh = await widget.repository.event(widget.race.id);
      if (!fresh.acceptsNow) throw AppException(fresh.registrationMessage);
      if (!resubmitting &&
          !fresh.distances.any((d) => d.id == distanceId && d.hasSlot)) {
        throw AppException('Cự ly đã hết suất. Vui lòng chọn cự ly khác.');
      }
      if (certBytes != null) {
        final uploaded = await widget.repository.upload(certName!, certBytes!);
        certUrl = uploaded['fileUrl'] as String;
        certName = uploaded['fileName'] as String? ?? certName;
        certBytes = null;
      }
      await _save();
      final body = _data()..remove('paymentTermsAccepted');
      for (final key in ['heightCm', 'weightKg', 'shirtType', 'shirtColor']) {
        if (widget.existing?.data[key] != null) {
          body[key] = widget.existing!.data[key];
        }
      }
      uncertain = true;
      final reg = resubmitting
          ? await widget.repository.resubmit(widget.existing!.id, body)
          : await widget.repository.createRegistration(widget.race.id, body);
      uncertain = false;
      if (resubmitting) {
        await _finish(reg);
      } else {
        await _pay(reg);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => error = e.toString());
      if (uncertain) {
        try {
          final recovered = resubmitting
              ? await widget.repository.registration(widget.existing!.id)
              : await _recover();
          if (recovered != null &&
              (!resubmitting || recovered.status != 'rejected')) {
            uncertain = false;
            if (resubmitting) {
              await _finish(recovered);
            } else {
              await _pay(recovered);
            }
          }
        } catch (_) {
          /* Keep the form; next submit first checks the saved order. */
        }
      }
      // Hồ sơ vừa thành chưa đủ (ví dụ ảnh giấy tờ đã bị xóa): nạp lại để hiện các mục còn thiếu.
      if (isProfileIncomplete(e) && mounted) {
        await _prefill();
        if (mounted && missingProfile.isEmpty) {
          setState(() => error = e.toString());
        }
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  InputDecoration _inputDecoration(String key, String? label) {
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: AppColors.border),
    );
    return InputDecoration(
      labelText: label,
      errorText: errors[key],
      errorMaxLines: 3,
      filled: true,
      fillColor: AppColors.surfaceMuted,
      border: border,
      enabledBorder: border,
      disabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: AppColors.primaryDark, width: 2),
      ),
    );
  }

  Widget _field(String key) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      key: Key('field-$key'),
      controller: fields[key],
      enabled: editingEnabled && emailReady,
      maxLength: key == 'bibName' ? 40 : null,
      readOnly: key == 'dateOfBirth' || (key == 'idNumber' && idFromProfile),
      onTap: key == 'dateOfBirth' ? _pickDate : null,
      onChanged: (_) => setState(() => errors.remove(key)),
      keyboardType: key.toLowerCase().contains('phone')
          ? TextInputType.phone
          : key == 'email'
          ? TextInputType.emailAddress
          : TextInputType.text,
      decoration: _inputDecoration(key, labels[key]).copyWith(
        helperText: key != 'idNumber'
            ? null
            : idFromProfile
            ? 'Lấy từ hồ sơ tài khoản. Muốn đổi, hãy cập nhật ở màn Hồ sơ.'
            : 'Nếu chưa đủ tuổi, có thể điền CCCD/hộ chiếu của người giám hộ hoặc người liên hệ khẩn cấp.',
        helperMaxLines: 4,
        suffixIcon: key == 'dateOfBirth'
            ? const Icon(Icons.calendar_month)
            : null,
      ),
    ),
  );

  /// Ô lấy từ hồ sơ của thành viên: chỉ xem. Ngày sinh, SĐT, số giấy tờ đã được máy chủ che.
  Widget _lockedField(String key, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: InputDecorator(
      key: Key('locked-$key'),
      decoration: _inputDecoration(key, label).copyWith(
        fillColor: AppColors.border,
        suffixIcon: const Icon(Icons.lock_outline, size: 18),
      ),
      child: Text(lockedFields[key]!),
    ),
  );

  Widget _personalField(String key) => lockedFields.containsKey(key)
      ? _lockedField(key, labels[key]!)
      : _field(key);

  /// Ô email đứng đầu form của người được đăng ký hộ.
  Widget _memberEmail() => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) {
            if (!focused) _checkEmail();
          },
          child: TextFormField(
            key: const Key('field-email'),
            controller: fields['email'],
            enabled: editingEnabled,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            // Các ô bên dưới còn khóa nên chạm vào không lấy được con trỏ: chạm ra ngoài cũng là rời ô.
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            onFieldSubmitted: (_) => _checkEmail(),
            // Đổi email thì bỏ kết quả cũ, các ô vừa tự điền mất theo.
            onChanged: (_) => setState(() {
              lookup = null;
              emailCheck = null;
              lookupFailed = false;
              errors.remove('email');
            }),
            decoration: _inputDecoration('email', 'Email nhận vé *').copyWith(
              helper: Semantics(
                liveRegion: true,
                child: Text(
                  emailCheck != null
                      ? 'Đang kiểm tra email…'
                      : lookup == null
                      ? 'Nhập email trước. Kiểm tra xong thì các ô bên dưới mở ra.'
                      : lookup!.hasAccount
                      ? 'Đã có tài khoản RaceDay. Thông tin được lấy từ hồ sơ của thành viên.'
                      : 'Email này chưa có tài khoản RaceDay. Bạn nhập thông tin bên dưới, vé sẽ được gửi về email này.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (lookupFailed)
          TextButton(
            onPressed: editingEnabled ? _checkEmail : null,
            child: const Text('Thử lại'),
          ),
      ],
    ),
  );
  Widget _dropdown(
    String key,
    String label,
    String? value,
    List<String> options,
    ValueChanged<String?> change, {
    Map<String, String>? display,
    bool allowEmpty = false,
    bool enabled = true,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: DropdownButtonFormField<String>(
      key: ValueKey('$key-$value'),
      initialValue: allowEmpty ? value ?? '' : value,
      isExpanded: true,
      decoration: _inputDecoration(key, label),
      items: [
        if (allowEmpty)
          const DropdownMenuItem(
            value: '',
            child: Text('Để trống / Chọn size'),
          ),
        ...options.map(
          (o) => DropdownMenuItem(value: o, child: Text(display?[o] ?? o)),
        ),
      ],
      onChanged: !editingEnabled || !enabled
          ? null
          : (v) => setState(() {
              change(v == '' ? null : v);
              errors.remove(key);
            }),
    ),
  );
  Widget _error(String key) => errors[key] == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            errors[key]!,
            style: const TextStyle(color: AppColors.error),
          ),
        );

  Widget _content() {
    if (step == 0) {
      return RunnerPanel(
        title: 'Chọn cự ly',
        children: [
          for (final d in widget.race.distances)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                key: Key('distance-${d.id}'),
                onTap: !editingEnabled || !d.hasSlot
                    ? null
                    : () => setState(() {
                        distanceId = d.id;
                        errors.remove('distanceId');
                      }),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: distanceId == d.id
                          ? AppColors.primaryDark
                          : AppColors.border,
                      width: distanceId == d.id ? 2 : 1,
                    ),
                    color: distanceId == d.id
                        ? AppColors.primaryLight
                        : AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        distanceId == d.id
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: AppColors.primaryDark,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${d.name} · ${d.km} km',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(money(d.estimatedPrice, d.currency)),
                            if (d.phaseName != null)
                              Text(
                                d.phaseName!,
                                style: const TextStyle(fontSize: 12),
                              ),
                            Text(
                              !d.hasSlot
                                  ? 'Hết suất'
                                  : d.capacity <= 0
                                  ? 'Không giới hạn'
                                  : 'Còn ${d.capacity - d.registered} suất',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          _error('distanceId'),
        ],
      );
    }
    if (step == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RunnerPanel(
            title: 'Thông tin cá nhân',
            children: [
              if (emailFirst) _memberEmail(),
              _personalField('fullName'),
              if (!emailFirst) _field('email'),
              _personalField('phone'),
              if (lockedFields.containsKey('gender'))
                _lockedField('gender', 'Giới tính *')
              else
                _dropdown(
                  'gender',
                  'Giới tính *',
                  gender,
                  ['Male', 'Female', 'Other'],
                  (v) => gender = v,
                  display: genderLabels,
                  enabled: emailReady,
                ),
              _personalField('dateOfBirth'),
              _personalField('idNumber'),
            ],
          ),
          RunnerPanel(
            title: 'Thông tin bổ sung',
            children: [
              RaceKitLink(eventId: widget.race.id, api: activityApi),
              _dropdown(
                'shirtSize',
                'Size áo (tùy chọn)',
                selectedShirtSize,
                shirtSizeOptions,
                (v) => shirtSize = v,
                allowEmpty: true,
                enabled: eventSizes != null && emailReady,
              ),
              if (!editingMember) _field('bibName'),
            ],
          ),
        ],
      );
    }
    if (step == 2) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RunnerPanel(
            title: 'Thông tin y tế',
            children: [
              HealthPledge(isProxy: isProxy),
              _dropdown(
                'bloodType',
                'Nhóm máu *',
                blood,
                bloodOptions,
                (v) => blood = v,
              ),
              const Text(
                'Bệnh lý / tình trạng sức khỏe *',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const Text(
                'Chọn tất cả mục đang mắc. Có bất kỳ bệnh lý nào sẽ không được đăng ký.',
                style: TextStyle(fontSize: 12),
              ),
              for (final code in [
                'none',
                ...medicalOptions.keys.where((code) => code != 'none'),
              ])
                CheckboxListTile(
                  key: Key('medical-$code'),
                  contentPadding: EdgeInsets.zero,
                  value: medical.contains(code),
                  title: Text(medicalOptions[code]!),
                  controlAffinity: ListTileControlAffinity.leading,
                  onChanged: !editingEnabled
                      ? null
                      : (_) => setState(() {
                          medical = toggleMedical(medical, code);
                          errors.remove('medicalCodes');
                        }),
                ),
              if (!refused) _error('medicalCodes'),
              if (refused)
                MedicalRefusalNotice(medical, inGroup: editingMember)
              else if (!editingMember) ...[
                const Divider(),
                const Text('Phiếu khám sức khỏe (tùy chọn)'),
                const Text(
                  'PDF, JPG, PNG · Tối đa 5MB',
                  style: TextStyle(fontSize: 12),
                ),
                if (certName != null) Text(certName!),
                OutlinedButton.icon(
                  key: const Key('health-file'),
                  onPressed: editingEnabled ? _chooseFile : null,
                  icon: const Icon(Icons.attach_file),
                  label: Text(certName == null ? 'Chọn file' : 'Đổi file'),
                ),
                _error('healthCert'),
              ],
            ],
          ),
          RunnerPanel(
            title: 'Liên hệ khẩn cấp',
            children: [
              _field('emergencyName'),
              _field('emergencyPhone'),
              _dropdown(
                'emergencyRelation',
                'Mối quan hệ *',
                relation,
                emergencyRelations,
                (v) => relation = v,
              ),
            ],
          ),
          if (!editingMember)
            RunnerPanel(
              title: 'Điều khoản trách nhiệm',
              children: [
                const RunnerTermsLinks(),
                PledgeCheckbox(
                  key: const Key('liability'),
                  value: liability,
                  invalid: errors['liabilityAccepted'] != null,
                  pledge: liabilityPledge(isProxy: isProxy),
                  onChanged: !editingEnabled
                      ? null
                      : (v) => setState(() {
                          liability = v ?? false;
                          errors.remove('liabilityAccepted');
                        }),
                ),
                _error('liabilityAccepted'),
              ],
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RunnerPanel(
          title: 'Phương thức thanh toán',
          children: [
            const RunnerTermsLinks(),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.qr_code_2),
              title: Text('Quét mã QR ngân hàng (PayOS)'),
            ),
            Text(
              reviewingPending
                  ? 'Tiếp tục thanh toán sử dụng thông tin và số tiền đã lưu trong đơn.'
                  : 'Giá tham khảo. Sau khi bấm Thanh toán, hệ thống tạo đơn và mở mã QR với số tiền đã chốt.',
            ),
            if (!reviewingPending)
              PledgeCheckbox(
                key: const Key('payment-terms'),
                value: terms,
                invalid: errors['paymentTermsAccepted'] != null,
                pledge: paymentPledge,
                onChanged: !editingEnabled
                    ? null
                    : (v) => setState(() {
                        terms = v ?? false;
                        errors.remove('paymentTermsAccepted');
                      }),
              ),
            if (!reviewingPending) _error('paymentTermsAccepted'),
          ],
        ),
        RunnerPanel(
          title: 'Kiểm tra thông tin',
          children: [
            infoLine('Giải chạy', widget.race.name),
            infoLine(
              'Cự ly',
              distance == null
                  ? null
                  : '${distance!.name} · ${distance!.km} km',
            ),
            for (final key in fields.keys)
              infoLine(labels[key]!.replaceAll(' *', ''), fields[key]!.text),
            infoLine('Giới tính', genderLabels[gender]),
            infoLine('Size áo', selectedShirtSize),
            infoLine('Nhóm máu', blood),
            infoLine('Mối quan hệ', relation),
            infoLine(
              'Sức khỏe',
              medical.map((c) => medicalOptions[c] ?? c).join(', '),
            ),
            infoLine('Phiếu khám', certName),
            infoLine(
              'Trách nhiệm',
              liability ? 'Đã chấp nhận' : 'Chưa chấp nhận',
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(
        title: Text(
          editingMember
              ? 'Người ${widget.memberNumber} · ${widget.distance?.name ?? ""}'
              : resubmitting
              ? 'Chỉnh sửa & nộp lại'
              : 'Đăng ký tham gia giải',
        ),
      ),
      bottomNavigationBar: loading || missingProfile.isNotEmpty
          ? null
          : RunnerActionBar(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (reviewingPending || (!resubmitting && step == 3))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              reviewingPending ? 'Số tiền đã chốt' : 'Tạm tính',
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              money(
                                reviewingPending
                                    ? pending!.price
                                    : distance?.estimatedPrice,
                                reviewingPending
                                    ? pending!.currency
                                    : distance?.currency ?? 'VND',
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
                  Row(
                    children: [
                      if (step > (resubmitting || editingMember ? 1 : 0)) ...[
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textSecondary,
                            minimumSize: const Size(0, 46),
                          ),
                          onPressed: busy
                              ? null
                              : () async {
                                  if (!reviewingPending) await _save();
                                  if (mounted) _changeStep(step - 1);
                                },
                          child: const Text('Quay lại'),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primaryDark,
                            minimumSize: const Size(0, 46),
                          ),
                          key: Key(
                            reviewingPending ? 'resume-payment' : 'form-next',
                          ),
                          onPressed:
                              busy ||
                                  registrationCheckFailed ||
                                  (step == 2 && refused)
                              ? null
                              : reviewingPending
                              ? _continuePayment
                              : step < (resubmitting || editingMember ? 2 : 3)
                              ? _next
                              : _submit,
                          child: Text(
                            busy
                                ? 'Đang xử lý…'
                                : reviewingPending
                                ? 'Tiếp tục thanh toán'
                                : step < (resubmitting || editingMember ? 2 : 3)
                                ? 'Tiếp tục'
                                : editingMember
                                ? 'Lưu thông tin người này'
                                : resubmitting
                                ? 'Nộp lại hồ sơ'
                                : 'Thanh toán',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 700),
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.all(16),
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.textPrimary,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.race.name,
                              style: Theme.of(context).textTheme.titleLarge
                                  ?.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                            if (!resubmitting && missingProfile.isEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                editingMember
                                    ? 'Bước $step/2 · ${steps[step]}'
                                    : 'Bước ${step + 1}/${steps.length} · ${steps[step]}',
                                style: const TextStyle(
                                  color: Color(0xFFDCE5F2),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  for (
                                    var i = editingMember ? 1 : 0;
                                    i < (editingMember ? 3 : steps.length);
                                    i++
                                  )
                                    Expanded(
                                      child: Container(
                                        margin: EdgeInsets.only(
                                          right: i == steps.length - 1 ? 0 : 6,
                                        ),
                                        height: 4,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                          color: i <= step
                                              ? const Color(0xFFFFA77F)
                                              : const Color(0xFF405570),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (busy) const LinearProgressIndicator(),
                    if (error != null)
                      RunnerNotice(
                        error!,
                        onRetry: registrationCheckFailed ? _prefill : null,
                      ),
                    if (missingProfile.isNotEmpty)
                      ProfileIncompletePanel(
                        title: 'Hoàn thiện hồ sơ để đăng ký',
                        message:
                            'Bạn cần có hồ sơ đầy đủ trước khi đăng ký giải. Hồ sơ còn thiếu:',
                        missing: missingProfile,
                        user: widget.user,
                        repository: widget.repository,
                        activityApi: activityApi,
                        onReturn: _prefill,
                      ),
                    if (pending != null && !resubmitting)
                      RunnerPanel(
                        title: 'Đơn đang chờ thanh toán',
                        children: [
                          Text(
                            'Cự ly: ${pending!.distanceLabel}. Đây là thông tin đã lưu trong đơn và không thể sửa tại đây. Tiếp tục thanh toán sẽ dùng đơn này. Nếu cần đổi thông tin, hãy hủy đơn chưa thanh toán ở màn hình thanh toán rồi đăng ký lại.',
                          ),
                          if (step < 3)
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => _changeStep(step + 1),
                              child: const Text('Xem tiếp thông tin đã lưu'),
                            ),
                        ],
                      ),
                    if (missingProfile.isEmpty) _content(),
                  ],
                ),
              ),
            ),
    ),
  );
}
