import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seven_stars/main.dart';
import 'package:seven_stars/services/auth_service.dart';
import 'package:seven_stars/services/company_service.dart';
import 'package:seven_stars/services/job_service.dart';

void main() {
  late _FakeAuthGateway auth;
  late _FakeJobRepository jobs;
  late _FakeCompanyRepository companies;

  setUp(() {
    auth = _FakeAuthGateway();
    jobs = _FakeJobRepository();
    companies = _FakeCompanyRepository();
  });

  testWidgets('no token opens Guest Mode without login or registration', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AppGate(
          authService: auth,
          jobService: jobs,
          companyService: companies,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(GuestHomeShell), findsOneWidget);
    expect(auth.tokenReads, 1);
    expect(auth.restoreCalls, 0);
    expect(auth.token, isNull);
    expect(auth.loginCalls, 0);
    expect(auth.registerCalls, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('expired token falls back to Guest Mode', (tester) async {
    auth.token = 'expired-test-token';

    await tester.pumpWidget(
      MaterialApp(
        home: AppGate(
          authService: auth,
          jobService: jobs,
          companyService: companies,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(GuestHomeShell), findsOneWidget);
    expect(auth.restoreCalls, 1);
    expect(auth.token, isNull);
    expect(auth.loginCalls, 0);
    expect(auth.registerCalls, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('temporary restore failure offers Retry and Guest entry', (
    tester,
  ) async {
    auth.token = 'valid-looking-token';
    auth.temporaryFailuresRemaining = 1;

    await tester.pumpWidget(
      MaterialApp(
        home: AppGate(
          authService: auth,
          jobService: jobs,
          companyService: companies,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ပြန်စစ်မည်'), findsOneWidget);
    expect(find.text('Guest Mode ဖြင့် ဆက်လက်ကြည့်ရန်'), findsOneWidget);
    expect(auth.token, 'valid-looking-token');

    await tester.tap(find.text('ပြန်စစ်မည်'));
    await tester.pumpAndSettle();

    expect(auth.restoreCalls, 2);
    expect(find.byType(GuestHomeShell), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Guest Apply opens Login/Register without a mutation', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GuestHomeShell(
          authService: auth,
          jobService: jobs,
          companyService: companies,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('အလုပ်များ').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(jobs.job.title));
    await tester.pumpAndSettle();
    await tester.tap(find.text('အလုပ်လျှောက်ထားမည်'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(auth.loginCalls, 0);
    expect(auth.registerCalls, 0);
    expect(jobs.mutationCalls, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('guest navigation excludes protected account screens', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GuestHomeShell(
          authService: auth,
          jobService: jobs,
          companyService: companies,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SavedPage), findsNothing);
    expect(find.byType(ProfilePage), findsNothing);
    expect(find.byType(OwnerMediaModerationPage), findsNothing);
    expect(find.text('Upload Profile Photo'), findsNothing);
    expect(find.text('Upload Portfolio Image'), findsNothing);
    expect(find.text('Upload CV / Resume PDF'), findsNothing);
    expect(find.text('အလုပ်များ'), findsOneWidget);
    expect(find.text('ကုမ္ပဏီများ'), findsOneWidget);
    expect(find.text('Account/Login'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Account/Login opens the authentication flow', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GuestHomeShell(
          authService: auth,
          jobService: jobs,
          companyService: companies,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Account/Login'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Login / Register'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('ပြန်လည်ဝင်ရောက်ရန်'), findsOneWidget);

    await tester.tap(find.text('အကောင့်မရှိသေးဘူးလား။ Register လုပ်ရန်'));
    await tester.pumpAndSettle();

    expect(find.text('အကောင့်အသစ်ဖွင့်ရန်'), findsOneWidget);
    expect(auth.loginCalls, 0);
    expect(auth.registerCalls, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}

class _FakeAuthGateway implements AuthGateway {
  String? token;
  AuthUser? restoredUser;
  int tokenReads = 0;
  int restoreCalls = 0;
  int loginCalls = 0;
  int registerCalls = 0;
  int temporaryFailuresRemaining = 0;

  @override
  Future<String?> readToken() async {
    tokenReads++;
    return token;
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
  Future<AuthUser?> restoreSession() async {
    restoreCalls++;
    if (temporaryFailuresRemaining > 0) {
      temporaryFailuresRemaining--;
      throw const AuthException('Temporary restore failure');
    }
    if (token == 'expired-test-token') {
      token = null;
      return null;
    }
    return restoredUser;
  }

  @override
  Future<AuthUser> login({
    required String identifier,
    required String password,
  }) async {
    loginCalls++;
    return const AuthUser(
      id: 'test-user',
      email: 'test@example.com',
      fullName: 'Test User',
      role: 'worker',
      isActive: true,
    );
  }

  @override
  Future<AuthUser> register({
    required String fullName,
    required String email,
    required String password,
  }) async {
    registerCalls++;
    return const AuthUser(
      id: 'test-user',
      email: 'test@example.com',
      fullName: 'Test User',
      role: 'worker',
      isActive: true,
    );
  }

  @override
  Future<EmployerRegistrationResult> registerEmployer({
    required String fullName,
    required String email,
    required String password,
  }) async => EmployerRegistrationResult(
    user: const AuthUser(
      id: 'test-employer',
      email: 'employer@example.com',
      fullName: 'Test Employer',
      role: 'employer',
      isActive: true,
    ),
    authenticated: false,
  );
}

class _FakeJobRepository implements JobRepository {
  _FakeJobRepository();

  final job = Job(
    id: 'test-job',
    companyId: 'test-company',
    title: 'Test public job',
    description: 'A public job description for widget tests.',
    location: 'Yangon',
    employmentType: 'Full-time',
    requirements: 'Testing requirements',
    salaryMin: 100,
    salaryMax: 200,
    salaryCurrency: 'MMK',
    createdAt: DateTime.utc(2026),
  );

  int mutationCalls = 0;

  @override
  Future<List<Job>> list() async => [job];

  @override
  Future<Job> get(String id) async => job;
}

class _FakeCompanyRepository implements CompanyRepository {
  const _FakeCompanyRepository();

  @override
  Future<List<Company>> list() async => const [];
}
