import 'package:material_ui/material_ui.dart';

import '../services/auth_service.dart';

class PasswordRecoveryScreen extends StatefulWidget {
  const PasswordRecoveryScreen({
    super.key,
    required this.recoveryService,
    this.initialIdentifier = '',
  });

  final PasswordRecoveryGateway recoveryService;
  final String initialIdentifier;

  @override
  State<PasswordRecoveryScreen> createState() => _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends State<PasswordRecoveryScreen> {
  late final TextEditingController identifier;
  final otp = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();

  int stage = 0;
  bool loading = false;
  bool obscure = true;
  String? resetToken;

  @override
  void initState() {
    super.initState();
    identifier = TextEditingController(text: widget.initialIdentifier);
  }

  @override
  void dispose() {
    identifier.dispose();
    otp.dispose();
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  void message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<void> submit() async {
    if (loading) return;
    final value = identifier.text.trim();
    final emailMode = value.contains('@');

    if (stage == 0 && value.isEmpty) {
      message('Email သို့မဟုတ် ဖုန်းနံပါတ် ထည့်ပါ။');
      return;
    }
    if (stage == 0 &&
        !emailMode &&
        !RegExp(r'^[+0-9()\s-]{7,20}$').hasMatch(value)) {
      message('မှန်ကန်သော ဖုန်းနံပါတ် ထည့်ပါ။');
      return;
    }
    if (stage == 1 && !RegExp(r'^\d{6}$').hasMatch(otp.text.trim())) {
      message('ဂဏန်း ၆ လုံးပါ OTP ထည့်ပါ။');
      return;
    }
    if (stage == 2 &&
        (password.text.length < 12 || password.text.length > 128)) {
      message('Password ကို စာလုံး ၁၂ မှ ၁၂၈ အတွင်း ထည့်ပါ။');
      return;
    }
    if (stage == 2 && password.text != confirm.text) {
      message('Password နှစ်ခု မတူပါ။');
      return;
    }

    setState(() => loading = true);
    try {
      if (stage == 0) {
        await widget.recoveryService.requestPasswordReset(identifier: value);
        if (!mounted) return;
        setState(() => stage = emailMode ? 3 : 1);
      } else if (stage == 1) {
        resetToken = await widget.recoveryService.verifyPhonePasswordResetOtp(
          phoneNumber: value,
          otp: otp.text.trim(),
        );
        if (!mounted) return;
        setState(() => stage = 2);
      } else if (stage == 2) {
        await widget.recoveryService.resetPassword(
          token: resetToken!,
          newPassword: password.text,
        );
        if (!mounted) return;
        setState(() => stage = 4);
      }
    } on AuthException catch (error) {
      if (mounted) message(error.message);
    } catch (_) {
      if (mounted) message('တစ်ခုခု မှားယွင်းနေပါသည်။ ပြန်ကြိုးစားပါ။');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'Password ပြန်လည်ရယူရန်',
      'ဖုန်း OTP အတည်ပြုရန်',
      'Password အသစ်သတ်မှတ်ရန်',
      'Email ကို စစ်ဆေးပါ',
      'Password ပြောင်းလဲပြီးပါပြီ',
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('7*Stars • Account Recovery')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        titles[stage],
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (stage == 0) ...[
                        const Text(
                          'မှတ်ပုံတင်ထားသော Email သို့မဟုတ် ဖုန်းနံပါတ် ထည့်ပါ။',
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey('recovery-identifier'),
                          controller: identifier,
                          keyboardType: TextInputType.emailAddress,
                          autocorrect: false,
                          decoration: const InputDecoration(
                            labelText: 'Email or Phone Number',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ] else if (stage == 1) ...[
                        const Text('SMS မှရရှိသော OTP ဂဏန်း ၆ လုံး ထည့်ပါ။'),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey('recovery-otp'),
                          controller: otp,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          decoration: const InputDecoration(
                            labelText: '6-digit OTP',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ] else if (stage == 2) ...[
                        TextField(
                          key: const ValueKey('recovery-new-password'),
                          controller: password,
                          obscureText: obscure,
                          decoration: InputDecoration(
                            labelText: 'Password အသစ် (12–128)',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              onPressed: () =>
                                  setState(() => obscure = !obscure),
                              icon: Icon(
                                obscure
                                    ? Icons.visibility
                                    : Icons.visibility_off,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          key: const ValueKey('recovery-confirm-password'),
                          controller: confirm,
                          obscureText: obscure,
                          decoration: const InputDecoration(
                            labelText: 'Confirm Password',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ] else if (stage == 3) ...[
                        const Text(
                          'အကောင့်ရှိပါက Password Reset Link ကို Email သို့ ပို့ရန် တောင်းဆိုထားပါသည်။ Spam folder ကိုလည်း စစ်ဆေးပါ။ Email ပို့ဆောင်မှုအတွက် Server တွင် Email Provider ချိတ်ဆက်ရန် လိုအပ်ပါသည်။',
                        ),
                      ] else ...[
                        const Text(
                          'Password အသစ်ကို သိမ်းဆည်းပြီးပါပြီ။ Password အသစ်ဖြင့် Login ဝင်နိုင်ပါပြီ။',
                        ),
                      ],
                      const SizedBox(height: 20),
                      if (stage <= 2)
                        FilledButton(
                          key: const ValueKey('recovery-submit'),
                          onPressed: loading ? null : submit,
                          child: loading
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  stage == 0
                                      ? 'Continue'
                                      : stage == 1
                                      ? 'Verify OTP'
                                      : 'Reset Password',
                                ),
                        ),
                      if (stage >= 3)
                        FilledButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Back to Login'),
                        ),
                      TextButton(
                        onPressed: loading
                            ? null
                            : () => Navigator.pop(context),
                        child: const Text('Cancel / ပြန်ထွက်ရန်'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
