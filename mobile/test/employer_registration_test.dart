import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:seven_stars/main.dart';
import 'package:seven_stars/services/auth_service.dart';
import 'package:seven_stars/services/company_service.dart';

void main() {
  testWidgets('registration offers Worker and Employer, Worker by default', (
    tester,
  ) async {
    final auth = _FakeAuthGateway();
    await _openRegistration(tester, auth);

    expect(find.byKey(const ValueKey('register-worker')), findsOneWidget);
    expect(find.byKey(const ValueKey('register-employer')), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('register-worker')))
          .selected,
      isTrue,
    );
    expect(
      find.byKey(const ValueKey('register-confirm-password')),
      findsOneWidget,
    );
  });

  testWidgets('Worker selection uses existing Worker registration operation', (
    tester,
  ) async {
    final auth = _FakeAuthGateway();
    await _openRegistration(tester, auth);
    await _fillRegistration(tester);
    await tester.tap(find.byKey(const ValueKey('submit-auth')));
    await tester.pumpAndSettle();

    expect(auth.workerRegisterCalls, 1);
    expect(auth.employerRegisterCalls, 0);
    expect(auth.lastEmail, 'worker@example.com');
    expect(auth.lastFullName, 'Worker Example');
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('Employer selection uses Employer registration operation', (
    tester,
  ) async {
    final auth = _FakeAuthGateway();
    await _openRegistration(tester, auth);
    await _chooseEmployer(tester);
    await _fillRegistration(tester);
    await tester.tap(find.byKey(const ValueKey('submit-auth')));
    await tester.pumpAndSettle();

    expect(auth.workerRegisterCalls, 0);
    expect(auth.employerRegisterCalls, 1);
    expect(auth.lastFullName, 'Worker Example');
    expect(auth.lastEmail, 'worker@example.com');
    expect(auth.lastPassword, 'long-password-123');
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.textContaining('Please sign in to continue'), findsOneWidget);
  });

  testWidgets(
    'Employer form validates email, name, password, and confirmation',
    (tester) async {
      final auth = _FakeAuthGateway();
      await _openRegistration(tester, auth);
      await _chooseEmployer(tester);
      await tester.tap(find.byKey(const ValueKey('submit-auth')));
      await tester.pumpAndSettle();
      expect(find.textContaining('valid email'), findsOneWidget);
      expect(auth.employerRegisterCalls, 0);

      await tester.pump(const Duration(seconds: 5));
      await _fillRegistration(tester, confirm: 'different-password');
      await tester.tap(find.byKey(const ValueKey('submit-auth')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Passwords do not match'), findsOneWidget);
      expect(auth.employerRegisterCalls, 0);
    },
  );

  testWidgets('Employer token response routes only after verified role', (
    tester,
  ) async {
    final auth = _FakeAuthGateway()
      ..employerResult = const EmployerRegistrationResult(
        user: _employer,
        authenticated: true,
      );
    await _openRegistration(tester, auth);
    await _chooseEmployer(tester);
    await _fillRegistration(tester);
    await tester.tap(find.byKey(const ValueKey('submit-auth')));
    await tester.pumpAndSettle();

    expect(find.byType(HomeShell), findsOneWidget);
    expect(auth.workerRegisterCalls, 0);
  });

  testWidgets('Employer registration rejects an unverified non-Employer role', (
    tester,
  ) async {
    final auth = _FakeAuthGateway()
      ..employerResult = const EmployerRegistrationResult(
        user: _worker,
        authenticated: true,
      );
    await _openRegistration(tester, auth);
    await _chooseEmployer(tester);
    await _fillRegistration(tester);
    await tester.tap(find.byKey(const ValueKey('submit-auth')));
    await tester.pumpAndSettle();

    expect(find.byType(HomeShell), findsNothing);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(
      find.textContaining('Employer role could not be verified'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Employer duplicate and registration limit errors are shown safely',
    (tester) async {
      final auth = _FakeAuthGateway()
        ..employerError = const AuthException(
          'An account with this email already exists. / ဤ Email ဖြင့် အကောင့်ရှိပြီးသားဖြစ်ပါသည်။',
        );
      await _openRegistration(tester, auth);
      await _chooseEmployer(tester);
      await _fillRegistration(tester);
      await tester.tap(find.byKey(const ValueKey('submit-auth')));
      await tester.pumpAndSettle();
      expect(find.textContaining('already exists'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      auth.employerError = const AuthException(
        'Employer registration is unavailable or its limit has been reached. / Employer ကန့်သတ်ချက် ပြည့်နေပါသည်။',
      );
      await tester.tap(find.byKey(const ValueKey('submit-auth')));
      await tester.pumpAndSettle();
      expect(find.textContaining('limit has been reached'), findsOneWidget);
      expect(find.textContaining('secret'), findsNothing);
    },
  );

  testWidgets('successful Employer login shows Employer company entry', (
    tester,
  ) async {
    final auth = _FakeAuthGateway()..loginUser = _employer;
    await tester.pumpWidget(MaterialApp(home: LoginScreen(authService: auth)));
    await tester.enterText(
      find.byKey(const ValueKey('register-email')),
      'employer@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('register-password')),
      'valid-password',
    );
    await tester.tap(find.byKey(const ValueKey('submit-auth')));
    await tester.pumpAndSettle();

    expect(find.byType(HomeShell), findsOneWidget);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('employer-manage-company')),
      findsOneWidget,
    );
  });

  testWidgets('company management gives clear no-company next step', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EmployerCompanyManagementPage(
          companyService: _EmptyCompanyRepository(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('company-name')), findsOneWidget);
    expect(find.byKey(const ValueKey('company-phone')), findsOneWidget);
    expect(find.byKey(const ValueKey('company-contact-email')), findsOneWidget);
    expect(find.textContaining('Register company'), findsOneWidget);
    expect(find.byKey(const ValueKey('company-status-card')), findsNothing);
  });

  testWidgets('Worker and Guest navigation remain separate', (tester) async {
    final auth = _FakeAuthGateway();
    await tester.pumpWidget(
      MaterialApp(home: GuestHomeShell(authService: auth)),
    );
    await tester.pumpAndSettle();
    expect(find.text('သိမ်းထား'), findsNothing);
    expect(find.text('Profile'), findsNothing);
    expect(find.text('Companies'), findsNothing);
    expect(find.text('Account/Login'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(home: HomeShell(user: _worker)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('သိမ်းထား'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
    expect(find.byKey(const ValueKey('employer-manage-company')), findsNothing);
  });

  testWidgets('registration submit is disabled while request is pending', (
    tester,
  ) async {
    final auth = _FakeAuthGateway()
      ..pendingEmployerRegistration = Completer<EmployerRegistrationResult>();
    await _openRegistration(tester, auth);
    await _chooseEmployer(tester);
    await _fillRegistration(tester);
    await tester.tap(find.byKey(const ValueKey('submit-auth')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('submit-auth')));
    expect(auth.employerRegisterCalls, 1);
    auth.pendingEmployerRegistration!.complete(
      const EmployerRegistrationResult(user: _employer, authenticated: false),
    );
    await tester.pumpAndSettle();
  });
}

Future<void> _openRegistration(
  WidgetTester tester,
  _FakeAuthGateway auth,
) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(home: LoginScreen(authService: auth)));
  await tester.tap(find.text('အကောင့်မရှိသေးဘူးလား။ Register လုပ်ရန်'));
  await tester.pumpAndSettle();
}

Future<void> _chooseEmployer(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('register-employer')));
  await tester.pumpAndSettle();
}

Future<void> _fillRegistration(
  WidgetTester tester, {
  String email = 'worker@example.com',
  String password = 'long-password-123',
  String confirm = 'long-password-123',
}) async {
  await tester.enterText(
    find.byKey(const ValueKey('register-full-name')),
    ' Worker Example ',
  );
  await tester.enterText(find.byKey(const ValueKey('register-email')), email);
  await tester.enterText(
    find.byKey(const ValueKey('register-password')),
    password,
  );
  await tester.enterText(
    find.byKey(const ValueKey('register-confirm-password')),
    confirm,
  );
}

const _employer = AuthUser(
  id: 'employer-id',
  email: 'employer@example.com',
  fullName: 'Employer User',
  role: 'employer',
  isActive: true,
);

const _worker = AuthUser(
  id: 'worker-id',
  email: 'worker@example.com',
  fullName: 'Worker User',
  role: 'worker',
  isActive: true,
);

class _FakeAuthGateway implements AuthGateway {
  int workerRegisterCalls = 0;
  int employerRegisterCalls = 0;
  String? lastFullName;
  String? lastEmail;
  String? lastPassword;
  AuthUser loginUser = _worker;
  EmployerRegistrationResult employerResult = const EmployerRegistrationResult(
    user: _employer,
    authenticated: false,
  );
  AuthException? employerError;
  Completer<EmployerRegistrationResult>? pendingEmployerRegistration;

  @override
  Future<AuthUser> login({
    required String identifier,
    required String password,
  }) async {
    return loginUser;
  }

  @override
  Future<AuthUser> register({
    required String fullName,
    required String email,
    required String password,
  }) async {
    workerRegisterCalls++;
    lastFullName = fullName;
    lastEmail = email;
    lastPassword = password;
    return _worker;
  }

  @override
  Future<EmployerRegistrationResult> registerEmployer({
    required String fullName,
    required String email,
    required String password,
  }) async {
    employerRegisterCalls++;
    lastFullName = fullName;
    lastEmail = email;
    lastPassword = password;
    if (employerError != null) throw employerError!;
    return pendingEmployerRegistration?.future ?? employerResult;
  }

  @override
  Future<AuthUser> updateProfile({
    required String fullName,
    String? phoneNumber,
    String? address,
    String? skills,
    String? experience,
    String? education,
  }) async {
    return AuthUser(
      id: 'test-user',
      email: 'test@example.com',
      fullName: fullName,
      role: 'worker',
      isActive: true,
      phoneNumber: phoneNumber,
      address: address,
      skills: skills,
      experience: experience,
      education: education,
      profileComplete: true,
    );
  }

  @override
  Future<AuthUser?> restoreSession() async => null;

  @override
  Future<String?> readToken() async => null;
}

class _EmptyCompanyRepository implements EmployerCompanyRepository {
  @override
  Future<List<Company>> listMine() async => [];

  @override
  Future<Company> createMine(CompanyCreateInput input) {
    throw UnimplementedError();
  }

  @override
  Future<Company> updateMine(String companyId, CompanyUpdateInput input) {
    throw UnimplementedError();
  }
}
