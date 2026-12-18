import 'package:flutter/material.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../authentication/data/repositories/auth_repository_impl.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../../authentication/domain/repositories/auth_repository.dart';
import '../../../authentication/presentation/controller/auth_controller.dart';
import '../../../authentication/presentation/screens/account_screen.dart';
import '../../../authentication/presentation/screens/login_screen.dart';
import '../../../authentication/presentation/widgets/otp_code_input.dart';
import '../../../home/presentation/screens/home_screen.dart';
import '../../data/runner_repository_impl.dart';
import '../../data/ticket_claim_api.dart';
import '../../domain/runner_models.dart';
import '../widgets/runner_widgets.dart';
import 'registration_detail_screen.dart';

class TicketClaimScreen extends StatefulWidget {
  final UserEntity? user;
  final String? link;
  final TicketClaimApi? api;
  final AuthRepository? auth;
  const TicketClaimScreen({
    super.key,
    this.user,
    this.link,
    this.api,
    this.auth,
  });
  @override
  State<TicketClaimScreen> createState() => _TicketClaimScreenState();
}

class _TicketClaimScreenState extends State<TicketClaimScreen> {
  final form = GlobalKey<FormState>();
  final link = TextEditingController(),
      username = TextEditingController(),
      password = TextEditingController(),
      otp = TextEditingController();
  late final api = widget.api ?? TicketClaimApi();
  late final auth = widget.auth ?? AuthRepositoryImpl();
  late final controller = AuthController(repository: auth);
  UserEntity? user;
  Json? invitation;
  String? token, error, notice;
  bool busy = false;
  int resendAfter = 0;

  @override
  void initState() {
    super.initState();
    user = widget.user;
    link.text = widget.link ?? '';
    auth
        .getSavedUser()
        .then((saved) {
          if (!mounted) return;
          if (user == null) setState(() => user = saved);
          if (widget.link != null) _inspect();
        })
        .catchError((Object e) {
          if (mounted) setState(() => error = e.toString());
        });
  }

  @override
  void dispose() {
    link.dispose();
    username.dispose();
    password.dispose();
    otp.dispose();
    controller.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      await work();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _inspect() => _run(() async {
    final parsed = ticketClaimTokenFromLink(link.text);
    if (parsed == null) {
      throw StateError('Hãy dán đầy đủ link Nhận vé trong email.');
    }
    final result = await api.context(parsed);
    if (!mounted) return;
    setState(() {
      token = parsed;
      invitation = result;
    });
    link.clear();
  });
  Future<void> _submit() async {
    if (!(form.currentState?.validate() ?? false)) return;
    await _run(() async {
      final stage = invitation!['account'];
      if (user != null && stage != 'pending') {
        final id = await api.accept(token!, user!.token);
        if (!mounted) return;
        final recipient = user!;
        final nav = Navigator.of(context);
        nav.pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => HomeScreen(user: recipient)),
          (_) => false,
        );
        nav.push(
          MaterialPageRoute(
            builder: (_) => RegistrationDetailScreen(
              registrationId: id,
              user: recipient,
              repository: RunnerRepositoryImpl(token: recipient.token),
            ),
          ),
        );
      } else if (stage == 'new') {
        await api.register(token!, username.text.trim(), password.text);
        if (!mounted) return;
        password.clear();
        setState(() {
          invitation = {...invitation!, 'account': 'pending'};
          notice = 'Đã gửi OTP đến email nhận vé.';
        });
      } else if (stage == 'pending') {
        await api.client.post(
          ApiEndpoints.verifyEmail,
          body: {'email': invitation!['email'], 'otp': otp.text},
        );
        if (!mounted) return;
        setState(() {
          invitation = {...invitation!, 'account': 'existing'};
          notice = 'Đã xác thực email. Đăng nhập để nhận vé.';
        });
      } else {
        if (!await controller.login(username.text, password.text)) {
          throw StateError(controller.errorMessage ?? 'Không thể đăng nhập.');
        }
        if (!mounted) return;
        _replaceSession(controller.currentUser);
      }
    });
  }

  void _replaceSession(UserEntity? next) {
    final nav = Navigator.of(context);
    nav.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) =>
            next == null ? const LoginScreen() : HomeScreen(user: next),
      ),
      (_) => false,
    );
    nav.push(
      MaterialPageRoute(
        builder: (_) => TicketClaimScreen(
          user: next,
          link: 'raceday://claim-ticket#$token',
          api: api,
          auth: auth,
        ),
      ),
    );
  }

  Future<void> _resend() => _run(() async {
    if (DateTime.now().millisecondsSinceEpoch < resendAfter) {
      throw StateError('Vui lòng chờ 60 giây trước khi gửi lại OTP.');
    }
    await api.client.post(
      ApiEndpoints.resendOtp,
      body: {'email': invitation!['email']},
    );
    resendAfter = DateTime.now().millisecondsSinceEpoch + 60000;
    if (mounted) setState(() => notice = 'Đã yêu cầu gửi lại OTP.');
  });

  @override
  Widget build(BuildContext context) {
    final stage = invitation?['account'];
    final matches =
        user?.email?.trim().toLowerCase() ==
        invitation?['email']?.toString().trim().toLowerCase();
    return Scaffold(
      appBar: AppBar(title: const Text('Nhận vé từ email')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (error != null) RunnerNotice(error!),
              if (notice != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(notice!),
                ),
              Form(
                key: form,
                child: RunnerPanel(
                  title: 'Nhận vé RaceDay',
                  children: [
                    if (invitation == null) ...[
                      const Text(
                        'Dán link Nhận vé được gửi đến email của bạn.',
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: link,
                        enabled: !busy,
                        decoration: const InputDecoration(
                          labelText: 'Link nhận vé',
                          border: OutlineInputBorder(),
                        ),
                        autocorrect: false,
                        enableSuggestions: false,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: busy ? null : _inspect,
                        child: const Text('Kiểm tra lời mời'),
                      ),
                    ] else ...[
                      Text('Email nhận vé: ${invitation!['email']}'),
                      const SizedBox(height: 16),
                      if (user != null && !matches) ...[
                        const Text(
                          'Tài khoản đang đăng nhập không khớp email nhận vé.',
                        ),
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => _run(() async {
                                  await auth.logout();
                                  if (mounted) _replaceSession(null);
                                }),
                          child: const Text('Đổi tài khoản'),
                        ),
                      ] else if (user != null && stage != 'pending') ...[
                        const Text(
                          'Vé sẽ được liên kết với tài khoản của bạn.',
                        ),
                        FilledButton(
                          onPressed: busy ? null : _submit,
                          child: const Text('Nhận vé'),
                        ),
                      ] else if (stage == 'locked') ...[
                        const Text(
                          'Tài khoản đang bị khóa. Vui lòng liên hệ hỗ trợ.',
                        ),
                      ] else ...[
                        if (stage == 'pending')
                          OtpCodeInput(controller: otp, enabled: !busy)
                        else ...[
                          TextFormField(
                            controller: username,
                            enabled: !busy,
                            decoration: const InputDecoration(
                              labelText: 'Tên đăng nhập',
                            ),
                            autofillHints: const [AutofillHints.username],
                            validator: (v) => (v?.trim().isEmpty ?? true)
                                ? 'Nhập tên đăng nhập.'
                                : null,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: password,
                            enabled: !busy,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'Mật khẩu',
                            ),
                            autofillHints: [
                              stage == 'new'
                                  ? AutofillHints.newPassword
                                  : AutofillHints.password,
                            ],
                            validator: (v) =>
                                stage == 'new' && (v?.length ?? 0) < 8
                                ? 'Mật khẩu cần ít nhất 8 ký tự.'
                                : (v?.isEmpty ?? true)
                                ? 'Nhập mật khẩu.'
                                : null,
                          ),
                        ],
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: busy ? null : _submit,
                          child: Text(
                            stage == 'new'
                                ? 'Tạo tài khoản và gửi OTP'
                                : stage == 'pending'
                                ? 'Xác thực email'
                                : 'Đăng nhập',
                          ),
                        ),
                        if (stage == 'pending')
                          TextButton(
                            onPressed: busy ? null : _resend,
                            child: const Text('Gửi lại OTP'),
                          ),
                        if (stage == 'existing')
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => const AccountScreen(
                                        action: AccountAction.forgot,
                                      ),
                                    ),
                                  ),
                            child: const Text('Quên mật khẩu?'),
                          ),
                      ],
                    ],
                    if (invitation != null)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                invitation = null;
                                token = null;
                                error = null;
                                notice = null;
                                otp.clear();
                                password.clear();
                              }),
                        child: const Text('Dùng link nhận vé khác'),
                      ),
                    if (busy)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(),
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
