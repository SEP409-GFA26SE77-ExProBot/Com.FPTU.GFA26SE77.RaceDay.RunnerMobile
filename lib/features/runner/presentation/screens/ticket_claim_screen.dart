import 'package:flutter/material.dart';
import '../../../authentication/data/repositories/auth_repository_impl.dart';
import '../../../authentication/domain/entities/user_entity.dart';
import '../../../authentication/domain/repositories/auth_repository.dart';
import '../../../authentication/presentation/screens/account_screen.dart';
import '../../../authentication/presentation/screens/login_screen.dart';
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
  final link = TextEditingController();
  late final api = widget.api ?? TicketClaimApi();
  late final auth = widget.auth ?? AuthRepositoryImpl();
  UserEntity? user;
  Json? invitation;
  String? token, error;
  bool busy = false;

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
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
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
    await _continueClaim();
  });

  Future<void> _continueClaim() async {
    if (invitation!['account'] == 'locked') return;
    if (user != null && !_matches) return;
    final stage = invitation!['account'];
    if (stage == 'new' || stage == 'pending') {
      final verified = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (_) => AccountScreen(
            action: stage == 'new'
                ? AccountAction.register
                : AccountAction.verify,
            claimToken: token,
            invitation: invitation,
            client: api.client,
          ),
        ),
      );
      if (!mounted) return;
      if (verified == null) {
        final latest = await api.context(token!);
        if (mounted) setState(() => invitation = latest);
        return;
      }
      setState(() {
        invitation = {...invitation!, 'account': 'existing'};
        user = null;
      });
    }
    if (user == null) {
      final signedIn = await Navigator.push<UserEntity>(
        context,
        MaterialPageRoute(
          builder: (_) => LoginScreen(returnUser: true, auth: auth),
        ),
      );
      if (!mounted || signedIn == null) return;
      setState(() => user = signedIn);
    }
    if (!_matches) return;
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
          repository: RunnerRepositoryImpl(
            token: recipient.token,
            client: api.client,
          ),
        ),
      ),
    );
  }

  bool get _matches =>
      user?.email?.trim().toLowerCase() == invitation?['email'];

  @override
  Widget build(BuildContext context) {
    final stage = invitation?['account'];
    return Scaffold(
      appBar: AppBar(title: const Text('Nhận vé từ email')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (error != null) RunnerNotice(error!),
              RunnerPanel(
                title: 'Nhận vé RaceDay',
                children: [
                  if (invitation == null) ...[
                    const Text('Dán link Nhận vé được gửi đến email của bạn.'),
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
                    if (stage == 'locked')
                      const Text(
                        'Tài khoản đang bị khóa. Vui lòng liên hệ hỗ trợ.',
                      )
                    else if (user != null && !_matches) ...[
                      const Text(
                        'Tài khoản đang đăng nhập không khớp email nhận vé.',
                      ),
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => _run(() async {
                                await auth.logout();
                                if (!mounted) return;
                                setState(() => user = null);
                                await _continueClaim();
                              }),
                        child: const Text('Đổi tài khoản'),
                      ),
                    ] else
                      FilledButton(
                        onPressed: busy ? null : () => _run(_continueClaim),
                        child: Text(
                          stage == 'new'
                              ? 'Tiếp tục đăng ký'
                              : stage == 'pending'
                              ? 'Tiếp tục xác thực email'
                              : 'Tiếp tục nhận vé',
                        ),
                      ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              invitation = null;
                              token = null;
                              error = null;
                            }),
                      child: const Text('Dùng link nhận vé khác'),
                    ),
                  ],
                  if (busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: LinearProgressIndicator(),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
