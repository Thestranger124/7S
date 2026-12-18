import 'package:material_ui/material_ui.dart' as mui;
import 'package:flutter_test/flutter_test.dart';

import 'package:seven_stars/main.dart';
import 'package:seven_stars/services/application_service.dart';
import 'package:seven_stars/services/auth_service.dart';
import 'package:seven_stars/services/job_service.dart';
import 'package:seven_stars/services/media_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Job application flow', () {
    testWidgets('Worker can apply without a resume or cover letter', (
      tester,
    ) async {
      final applications = _FakeApplicationRepository();

      await _openJobDetails(
        tester,
        applications: applications,
        mediaLoader: () async => [],
      );

      await tester.tap(find.text('အလုပ်လျှောက်ထားမည်'));
      await tester.pumpAndSettle();

      expect(find.text('အလုပ်လျှောက်ထားရန်'), findsOneWidget);
      expect(find.text('CV မထည့်ပါ'), findsOneWidget);

      await tester.tap(find.text('လျှောက်ထားမည်'));
      await tester.pumpAndSettle();

      expect(applications.applyCalls, 1);
      expect(applications.lastJobId, 'test-job');
      expect(applications.lastResumeMediaId, isNull);
      expect(applications.lastCoverLetter, isNull);
      expect(find.text('အလုပ်လျှောက်လွှာ ပေးပို့ပြီးပါပြီ။'), findsOneWidget);
    });

    testWidgets('Worker can select a PDF resume when applying', (tester) async {
      final applications = _FakeApplicationRepository();
      final resume = _resume();

      await _openJobDetails(
        tester,
        applications: applications,
        mediaLoader: () async => [resume],
      );

      await tester.tap(find.text('အလုပ်လျှောက်ထားမည်'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(mui.DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('worker_resume.pdf').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('လျှောက်ထားမည်'));
      await tester.pumpAndSettle();

      expect(applications.applyCalls, 1);
      expect(applications.lastResumeMediaId, resume.id);
    });

    testWidgets('Cover-letter-only application is allowed', (tester) async {
      final applications = _FakeApplicationRepository();

      await _openJobDetails(
        tester,
        applications: applications,
        mediaLoader: () async => [],
      );

      await tester.tap(find.text('အလုပ်လျှောက်ထားမည်'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(mui.TextField),
        'I am interested in this position.',
      );

      await tester.tap(find.text('လျှောက်ထားမည်'));
      await tester.pumpAndSettle();

      expect(applications.applyCalls, 1);
      expect(applications.lastResumeMediaId, isNull);
      expect(applications.lastCoverLetter, 'I am interested in this position.');
    });

    testWidgets('CV loading failure does not block applying', (tester) async {
      final applications = _FakeApplicationRepository();

      await _openJobDetails(
        tester,
        applications: applications,
        mediaLoader: () async => throw Exception('Media unavailable'),
      );

      await tester.pumpAndSettle();

      await tester.tap(find.text('အလုပ်လျှောက်ထားမည်'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('မလုပ်တော့ပါ'));
      await tester.pumpAndSettle();

      expect(
        find.text('CV စာရင်းကို ရယူ၍မရပါ။ CV မပါဘဲလည်း လျှောက်ထားနိုင်ပါသည်။'),
        findsOneWidget,
      );

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.text('အလုပ်လျှောက်ထားမည်'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('လျှောက်ထားမည်'));
      await tester.pumpAndSettle();

      expect(applications.applyCalls, 1);
      expect(applications.lastResumeMediaId, isNull);
    });

    testWidgets('Non-worker account cannot apply', (tester) async {
      final applications = _FakeApplicationRepository();

      await _openJobDetails(
        tester,
        applications: applications,
        user: _user(role: 'employer'),
        mediaLoader: () async => [],
      );

      expect(find.text('အလုပ်လျှောက်ထားမည်'), findsNothing);
      expect(
        find.text('အလုပ်လျှောက်ထားရန် Worker account လိုအပ်ပါသည်။'),
        findsOneWidget,
      );
      expect(applications.applyCalls, 0);
    });
  });
}

Future<void> _openJobDetails(
  WidgetTester tester, {
  required _FakeApplicationRepository applications,
  required Future<List<MediaAsset>> Function() mediaLoader,
  AuthUser? user,
}) async {
  await tester.pumpWidget(
    mui.MaterialApp(
      home: JobDetailsPage(
        jobId: 'test-job',
        jobService: _FakeJobRepository(),
        user: user ?? _user(),
        applicationService: applications,
        mediaLoader: mediaLoader,
      ),
    ),
  );

  await tester.pumpAndSettle();
  expect(find.text('Test public job'), findsOneWidget);
}

AuthUser _user({String role = 'worker'}) => AuthUser(
  id: 'test-user',
  email: 'test@example.com',
  fullName: 'Test User',
  role: role,
  isActive: true,
);

MediaAsset _resume() => MediaAsset(
  id: 'resume-123',
  filename: 'worker_resume.pdf',
  mimeType: 'application/pdf',
  sizeBytes: 1024,
  purpose: 'resume',
  status: 'approved',
  createdAt: DateTime.utc(2026),
);

class _FakeJobRepository implements JobRepository {
  final Job job = Job(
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

  @override
  Future<List<Job>> list() async => [job];

  @override
  Future<Job> get(String id) async => job;
}

class _FakeApplicationRepository implements ApplicationRepository {
  int applyCalls = 0;
  String? lastJobId;
  String? lastResumeMediaId;
  String? lastCoverLetter;

  @override
  Future<JobApplication> apply({
    required String jobId,
    String? resumeText,
    String? resumeMediaId,
    String? coverLetter,
  }) async {
    applyCalls++;
    lastJobId = jobId;
    lastResumeMediaId = resumeMediaId;
    lastCoverLetter = coverLetter?.trim().isEmpty == true
        ? null
        : coverLetter?.trim();

    return JobApplication(
      id: 'application-123',
      jobId: jobId,
      status: 'pending',
      createdAt: DateTime.utc(2026),
      resumeMediaId: resumeMediaId,
      coverLetter: lastCoverLetter,
    );
  }

  @override
  Future<List<JobApplication>> listMine() async => [];

  @override
  Future<List<JobApplication>> listEmployerApplications() async => [];

  @override
  Future<JobApplication> review({
    required String applicationId,
    required String status,
    String? employerNote,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<void> previewResume(String applicationId) async {
    throw UnimplementedError();
  }
}
