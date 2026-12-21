import 'package:material_ui/material_ui.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:seven_stars/pages/password_recovery_screen.dart';
import 'package:seven_stars/services/auth_service.dart';

class FakeRecoveryService implements PasswordRecoveryGateway {
  String? requestedIdentifier;
  String? verifiedPhone;
  String? verifiedOtp;
  String? resetToken;
  String? newPassword;

  @override
  Future<void> requestPasswordReset({required String identifier}) async {
    requestedIdentifier = identifier;
  }

  @override
  Future<String> verifyPhonePasswordResetOtp({
    required String phoneNumber,
    required String otp,
  }) async {
    verifiedPhone = phoneNumber;
    verifiedOtp = otp;
    return 'test-reset-token';
  }

  @override
  Future<void> resetPassword({
    required String token,
    required String newPassword,
  }) async {
    resetToken = token;
    this.newPassword = newPassword;
  }
}

void main() {
  testWidgets('Email recovery shows email information', (tester) async {
    final service = FakeRecoveryService();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale("en", "US")],
        home: PasswordRecoveryScreen(recoveryService: service),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('recovery-identifier')),
      'user@example.com',
    );
    await tester.tap(find.byKey(const ValueKey('recovery-submit')));
    await tester.pumpAndSettle();
    expect(service.requestedIdentifier, 'user@example.com');
    expect(find.text('Email ကို စစ်ဆေးပါ'), findsOneWidget);
    expect(find.text('Back to Login'), findsOneWidget);
  });

  testWidgets('Phone recovery verifies OTP and resets password', (
    tester,
  ) async {
    final service = FakeRecoveryService();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale("en", "US")],
        home: PasswordRecoveryScreen(recoveryService: service),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('recovery-identifier')),
      '09123456789',
    );
    await tester.tap(find.byKey(const ValueKey('recovery-submit')));
    await tester.pumpAndSettle();
    expect(service.requestedIdentifier, '09123456789');
    await tester.enterText(
      find.byKey(const ValueKey('recovery-otp')),
      '123456',
    );
    await tester.tap(find.byKey(const ValueKey('recovery-submit')));
    await tester.pumpAndSettle();
    expect(service.verifiedPhone, '09123456789');
    expect(service.verifiedOtp, '123456');
    await tester.enterText(
      find.byKey(const ValueKey('recovery-new-password')),
      'NewPassword123',
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('recovery-confirm-password')),
      'NewPassword123',
    );
    await tester.tap(find.byKey(const ValueKey('recovery-submit')));
    await tester.pumpAndSettle();
    expect(service.resetToken, 'test-reset-token');
    expect(service.newPassword, 'NewPassword123');
    expect(find.text('Password ပြောင်းလဲပြီးပါပြီ'), findsOneWidget);
  });

  testWidgets('Invalid OTP is rejected before service call', (tester) async {
    final service = FakeRecoveryService();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale("en", "US")],
        home: PasswordRecoveryScreen(recoveryService: service),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('recovery-identifier')),
      '09123456789',
    );
    await tester.tap(find.byKey(const ValueKey('recovery-submit')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('recovery-otp')), '123');
    await tester.tap(find.byKey(const ValueKey('recovery-submit')));
    await tester.pumpAndSettle();
    expect(service.verifiedOtp, isNull);
    expect(find.text('ဂဏန်း ၆ လုံးပါ OTP ထည့်ပါ။'), findsOneWidget);
  });
}
