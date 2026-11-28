import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/auth_service.dart';
import 'home_screen.dart';
import 'login_screen.dart';

/// One screen for both kinds of 6-digit code:
///  - isLogin = false: first-time email verification after sign-up
///  - isLogin = true : the code sent at every sign-in
class VerifyEmailScreen extends StatefulWidget {
  final String email;

  /// false when the server could not send the email (user must tap Resend)
  final bool emailSent;

  /// true = sign-in code, false = sign-up email verification
  final bool isLogin;

  /// Sign-in mode only: needed to ask for a new code (the server checks the
  /// password again before it sends another email).
  final String? password;

  const VerifyEmailScreen({
    super.key,
    required this.email,
    this.emailSent = true,
    this.isLogin = false,
    this.password,
  });

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  static const int _cooldownSeconds = 60;

  final _codeController = TextEditingController();
  Timer? _timer;
  int _secondsLeft = 0;
  bool _verifying = false;
  bool _resending = false;

  @override
  void initState() {
    super.initState();
    if (widget.emailSent) {
      _secondsLeft = _cooldownSeconds;
      _startTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _secondsLeft--;
        if (_secondsLeft <= 0) {
          _secondsLeft = 0;
          timer.cancel();
        }
      });
    });
  }

  String _friendlyError(Object error) {
    if (error is VerificationRequiredException) return error.message;

    final text = error.toString();
    if (text.startsWith('Exception: ')) {
      return text.replaceFirst('Exception: ', '');
    }
    return 'Cannot reach the server. Is the backend running?';
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _verify() async {
    if (_verifying) return;

    final code = _codeController.text.trim();
    if (code.length != 6) {
      _showMessage('Enter the 6-digit code');
      return;
    }

    setState(() => _verifying = true);

    try {
      final user = widget.isLogin
          ? await AuthService.verifyLoginCode(email: widget.email, code: code)
          : await AuthService.verifyEmail(email: widget.email, code: code);

      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => HomeScreen(
            name: user['displayName'] as String,
            huddleId: user['huddleId'] as String,
          ),
        ),
        (route) => false,
      );
    } catch (e) {
      if (!mounted) return;
      _showMessage(_friendlyError(e));
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _resend() async {
    if (_resending || _secondsLeft > 0) return;

    setState(() => _resending = true);

    try {
      if (widget.isLogin) {
        final password = widget.password;
        if (password == null) {
          throw Exception('Please go back and sign in again');
        }
        // Signing in again checks the password and emails a fresh code
        await AuthService.login(email: widget.email, password: password);
      } else {
        await AuthService.resendCode(widget.email);
      }

      if (!mounted) return;
      _codeController.clear();
      setState(() => _secondsLeft = _cooldownSeconds);
      _startTimer();
      _showMessage('A new code was sent to ${widget.email}');
    } catch (e) {
      if (!mounted) return;
      _showMessage(_friendlyError(e));
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  void _backToSignIn() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isLogin = widget.isLogin;

    return Scaffold(
      appBar: AppBar(
        title: Text(isLogin ? 'Confirm sign-in' : 'Verify your email'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    isLogin
                        ? Icons.lock_person_outlined
                        : Icons.mark_email_read_outlined,
                    size: 72,
                    color: colors.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isLogin ? 'Enter your sign-in code' : 'Check your email',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.emailSent
                        ? (isLogin
                            ? 'We sent a 6-digit sign-in code to\n${widget.email}'
                            : 'We sent a 6-digit code to\n${widget.email}')
                        : 'We could not send the email yet.\n'
                            'Tap "Resend code" to try again.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 28),
                  TextField(
                    controller: _codeController,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 10,
                    ),
                    decoration: const InputDecoration(
                      counterText: '',
                      hintText: '000000',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (value) {
                      if (value.length == 6) _verify();
                    },
                    onSubmitted: (_) => _verify(),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _verifying ? null : _verify,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: _verifying
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(isLogin ? 'Sign in' : 'Verify'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed:
                        (_secondsLeft > 0 || _resending) ? null : _resend,
                    child: Text(
                      _secondsLeft > 0
                          ? 'Resend code in ${_secondsLeft}s'
                          : 'Resend code',
                    ),
                  ),
                  TextButton(
                    onPressed: _backToSignIn,
                    child: const Text('Back to sign in'),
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