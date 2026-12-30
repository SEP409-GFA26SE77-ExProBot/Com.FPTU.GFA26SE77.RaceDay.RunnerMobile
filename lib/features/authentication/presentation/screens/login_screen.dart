import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../../shared/widgets/brand_logo.dart';
import '../../../../shared/widgets/custom_button.dart';
import '../../../home/presentation/screens/home_screen.dart';
import '../controller/auth_controller.dart';
import '../widgets/login_error_banner.dart';
import 'account_screen.dart';
import '../../../runner/data/ticket_claim_api.dart';
import '../../../runner/presentation/screens/ticket_claim_screen.dart';
import '../../domain/entities/user_entity.dart';
import '../../domain/repositories/auth_repository.dart';

class LoginScreen extends StatefulWidget {
  final bool returnUser;
  final AuthRepository? auth;
  const LoginScreen({super.key, this.returnUser = false, this.auth});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final _controller = AuthController(repository: widget.auth);
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    TicketClaimLinks.pending.addListener(_openPendingClaim);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openPendingClaim());
    _controller.addListener(_onControllerUpdate);
  }

  void _onControllerUpdate() {
    if (mounted) setState(() {});
  }

  void _openPendingClaim() {
    final link = TicketClaimLinks.pending.value;
    if (!mounted || link == null) return;
    TicketClaimLinks.pending.value = null;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => TicketClaimScreen(link: link)),
    );
  }

  @override
  void dispose() {
    TicketClaimLinks.pending.removeListener(_openPendingClaim);
    _controller.removeListener(_onControllerUpdate);
    _controller.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (_controller.isLoading) return;
    final success = await _controller.login(
      _usernameController.text,
      _passwordController.text,
    );
    if (success && mounted && _controller.currentUser != null) {
      if (widget.returnUser) {
        Navigator.pop<UserEntity>(context, _controller.currentUser!);
        return;
      }
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => HomeScreen(user: _controller.currentUser!),
        ),
      );
    }
  }

  Future<void> _openAccount(AccountAction action) async {
    final message = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => AccountScreen(action: action)),
    );
    if (mounted && message != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  InputDecoration _fieldDecoration({
    required String label,
    required String hint,
    required IconData icon,
    Widget? suffix,
  }) {
    final hasError = _controller.errorMessage != null;
    final outline = OutlineInputBorder(borderRadius: BorderRadius.circular(12));
    return InputDecoration(
      labelText: label,
      hintText: hint,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      prefixIcon: Icon(icon),
      suffixIcon: suffix,
      filled: true,
      fillColor: hasError ? AppColors.errorBg : AppColors.surfaceMuted,
      border: outline,
      enabledBorder: outline.copyWith(
        borderSide: BorderSide(
          color: hasError ? AppColors.error : AppColors.border,
        ),
      ),
      focusedBorder: outline.copyWith(
        borderSide: BorderSide(
          color: hasError ? AppColors.error : AppColors.primaryDark,
          width: 2,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final form = DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppStrings.loginTitle,
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.8,
                ),
              ),
              const SizedBox(height: 24),
              if (_controller.errorMessage case final message?) ...[
                LoginErrorBanner(errorMessage: message),
                const SizedBox(height: 20),
              ],
              TextFormField(
                controller: _usernameController,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username],
                decoration: _fieldDecoration(
                  label: AppStrings.emailOrUsername,
                  hint: AppStrings.emailPlaceholder,
                  icon: Icons.mail_outline_rounded,
                ),
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.password],
                onFieldSubmitted: (_) => _handleLogin(),
                decoration: _fieldDecoration(
                  label: AppStrings.password,
                  hint: '••••••••',
                  icon: Icons.lock_outline_rounded,
                  suffix: IconButton(
                    tooltip: _obscurePassword ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
              if (_controller.passwordHelperError case final message?) ...[
                const SizedBox(height: 6),
                Text(
                  message,
                  style: const TextStyle(color: AppColors.error, fontSize: 12),
                ),
              ],
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _openAccount(AccountAction.forgot),
                  child: const Text(AppStrings.forgotPassword),
                ),
              ),
              const SizedBox(height: 4),
              CustomButton(
                text: AppStrings.loginButton,
                onPressed: _handleLogin,
                isLoading: _controller.isLoading,
                backgroundColor: AppColors.primaryDark,
              ),
              const SizedBox(height: 16),
              if (!widget.returnUser)
                TextButton(
                  onPressed: () => Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (_) => const HomeScreen()),
                  ),
                  child: const Text('Khám phá giải chạy không cần đăng nhập'),
                ),
              const Divider(height: 1, color: AppColors.border),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => _openAccount(AccountAction.register),
                    child: const Text('Đăng ký tài khoản'),
                  ),
                  TextButton(
                    onPressed: () => _openAccount(AccountAction.verify),
                    child: const Text('Xác thực email'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const TicketClaimScreen(),
                      ),
                    ),
                    child: const Text('Nhận vé từ email'),
                  ),
                ],
              ),
              if (kDebugMode)
                TextButton(
                  onPressed: () {
                    _usernameController.text = 'an.nguyen';
                    _passwordController.text = 'MatKhau@123';
                    _controller.clearErrors();
                  },
                  child: const Text('Điền tài khoản kiểm thử'),
                ),
            ],
          ),
        ),
      ),
    );

    return Scaffold(
      appBar: widget.returnUser ? AppBar(title: const Text('Đăng nhập')) : null,
      backgroundColor: AppColors.surfaceMuted,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 800;
            final cover = SizedBox(
              height: wide ? 480 : 200,
              width: double.infinity,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      'assets/images/runner-login.webp',
                      fit: BoxFit.cover,
                      alignment: const Alignment(0.35, -0.15),
                      excludeFromSemantics: true,
                    ),
                    Align(
                      alignment: Alignment.topLeft,
                      child: Container(
                        margin: const EdgeInsets.all(16),
                        padding: const EdgeInsets.fromLTRB(8, 5, 12, 5),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: const BrandLogo(iconSize: 18, fontSize: 18),
                      ),
                    ),
                  ],
                ),
              ),
            );
            return SingleChildScrollView(
              padding: EdgeInsets.all(wide ? 28 : 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 1000 : 460),
                  child: wide
                      ? Row(
                          children: [
                            Expanded(flex: 6, child: cover),
                            const SizedBox(width: 24),
                            Expanded(flex: 5, child: form),
                          ],
                        )
                      : Column(
                          children: [cover, const SizedBox(height: 12), form],
                        ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
