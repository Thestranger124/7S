import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:seven_stars/main.dart';
import 'package:seven_stars/pages/employer_job_management_page.dart';
import 'package:seven_stars/services/auth_service.dart';
import 'package:seven_stars/services/company_service.dart';
import 'package:seven_stars/services/employer_job_service.dart';

void main() {
  testWidgets('shows employer jobs after loading', (tester) async {
    _configureViewport(tester);
    final jobs = _FakeEmployerJobRepository(initialJobs: [_job()]);
    final companies = _FakeEmployerCompanyRepository();

    await _openPage(tester, jobs, companies);

    expect(find.text('Software Engineer'), findsOneWidget);
    expect(find.textContaining('Pending Owner Review'), findsOneWidget);
  });

  testWidgets('Employer Profile opens job management', (tester) async {
    _configureViewport(tester);
    final jobs = _FakeEmployerJobRepository();
    final companies = _FakeEmployerCompanyRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfilePage(
            user: _employerUser,
            companyService: companies,
            employerJobService: jobs,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('employer-manage-jobs')));
    await tester.pumpAndSettle();

    expect(find.byType(EmployerJobManagementPage), findsOneWidget);
    expect(find.byKey(const ValueKey('job-create')), findsOneWidget);
  });

  testWidgets('job creation is disabled without an approved company', (
    tester,
  ) async {
    _configureViewport(tester);
    final jobs = _FakeEmployerJobRepository();
    final companies = _FakeEmployerCompanyRepository(
      initialCompany: _company(status: 'pending'),
    );

    await _openPage(tester, jobs, companies);

    final createButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey('job-create')),
    );

    expect(createButton.onPressed, isNull);
    expect(
      find.byKey(const ValueKey('job-no-approved-company')),
      findsOneWidget,
    );
  });

  testWidgets('employer can create a job for an approved company', (
    tester,
  ) async {
    _configureViewport(tester);
    final jobs = _FakeEmployerJobRepository();
    final companies = _FakeEmployerCompanyRepository(
      initialCompany: _company(status: 'approved'),
    );

    await _openPage(tester, jobs, companies);
    await tester.tap(find.byKey(const ValueKey('job-create')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('job-title')),
      'Software Engineer',
    );
    await tester.enterText(
      find.byKey(const ValueKey('job-description')),
      'Build and maintain applications for our customers.',
    );
    await tester.enterText(
      find.byKey(const ValueKey('job-location')),
      'Yangon',
    );
    await tester.enterText(
      find.byKey(const ValueKey('job-employment-type')),
      'Full-time',
    );

    await tester.ensureVisible(find.byKey(const ValueKey('job-save')));
    await tester.tap(find.byKey(const ValueKey('job-save')));
    await tester.pumpAndSettle();

    expect(jobs.createCalls, 1);
    expect(jobs.lastCreate!.companyId, 'company-owned-1');
    expect(jobs.lastCreate!.title, 'Software Engineer');
    expect(jobs.lastCreate!.salaryCurrency, 'MMK');
  });

  testWidgets('invalid job form is not submitted', (tester) async {
    _configureViewport(tester);
    final jobs = _FakeEmployerJobRepository();
    final companies = _FakeEmployerCompanyRepository(
      initialCompany: _company(status: 'approved'),
    );

    await _openPage(tester, jobs, companies);
    await tester.tap(find.byKey(const ValueKey('job-create')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('job-save')));
    await tester.tap(find.byKey(const ValueKey('job-save')));
    await tester.pumpAndSettle();

    expect(jobs.createCalls, 0);
    expect(find.text('Enter at least 3 characters'), findsOneWidget);
  });

  testWidgets('maximum salary cannot be lower than minimum salary', (
    tester,
  ) async {
    _configureViewport(tester);
    final jobs = _FakeEmployerJobRepository();
    final companies = _FakeEmployerCompanyRepository(
      initialCompany: _company(status: 'approved'),
    );

    await _openPage(tester, jobs, companies);
    await tester.tap(find.byKey(const ValueKey('job-create')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('job-title')),
      'Software Engineer',
    );
    await tester.enterText(
      find.byKey(const ValueKey('job-description')),
      'Build and maintain applications for our customers.',
    );
    await tester.enterText(
      find.byKey(const ValueKey('job-location')),
      'Yangon',
    );
    await tester.enterText(
      find.byKey(const ValueKey('job-employment-type')),
      'Full-time',
    );
    await tester.enterText(
      find.byKey(const ValueKey('job-salary-min')),
      '500000',
    );
    await tester.enterText(
      find.byKey(const ValueKey('job-salary-max')),
      '300000',
    );

    await tester.ensureVisible(find.byKey(const ValueKey('job-save')));
    await tester.tap(find.byKey(const ValueKey('job-save')));
    await tester.pumpAndSettle();

    expect(jobs.createCalls, 0);
    expect(
      find.text('Maximum salary must be at least the minimum salary.'),
      findsOneWidget,
    );
  });

  testWidgets('editing job content sends an update', (tester) async {
    _configureViewport(tester);
    final jobs = _FakeEmployerJobRepository(initialJobs: [_job()]);
    final companies = _FakeEmployerCompanyRepository();

    await _openPage(tester, jobs, companies);
    await tester.tap(find.byKey(const ValueKey('job-edit-job-1')));
    await tester.pumpAndSettle();

    expect(
      find.text('Editing job content will send it back for Owner approval.'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey('job-title')),
      'Senior Software Engineer',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('job-save')));
    await tester.tap(find.byKey(const ValueKey('job-save')));
    await tester.pumpAndSettle();

    expect(jobs.updateCalls, 1);
    expect(jobs.updatedJobId, 'job-1');
    expect(jobs.lastUpdate!.title, 'Senior Software Engineer');
  });

  testWidgets('active toggle sends only active state update', (tester) async {
    _configureViewport(tester);
    final jobs = _FakeEmployerJobRepository(initialJobs: [_job()]);
    final companies = _FakeEmployerCompanyRepository();

    await _openPage(tester, jobs, companies);
    await tester.tap(find.byKey(const ValueKey('job-active-job-1')));
    await tester.pumpAndSettle();

    expect(jobs.updateCalls, 1);
    expect(jobs.updatedJobId, 'job-1');
    expect(jobs.lastUpdate!.isActive, false);
    expect(jobs.lastUpdate!.title, isNull);
    expect(jobs.lastUpdate!.description, isNull);
  });

  testWidgets('displays rejection reason for rejected job', (tester) async {
    _configureViewport(tester);
    final jobs = _FakeEmployerJobRepository(
      initialJobs: [
        _job(
          status: 'rejected',
          rejectionReason: 'Please provide clearer job requirements.',
        ),
      ],
    );
    final companies = _FakeEmployerCompanyRepository();

    await _openPage(tester, jobs, companies);

    expect(
      find.text('Reason: Please provide clearer job requirements.'),
      findsOneWidget,
    );
  });
}

Future<void> _openPage(
  WidgetTester tester,
  EmployerJobRepository jobs,
  EmployerCompanyRepository companies,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: EmployerJobManagementPage(
        jobService: jobs,
        companyService: companies,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _configureViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Company _company({String status = 'approved'}) => Company(
  id: 'company-owned-1',
  name: 'First Test Systems Ltd',
  businessType: 'Technology',
  address: '10 Market Street, Yangon',
  phone: '09123456789',
  contactEmail: 'company@example.com',
  description: 'Existing company description.',
  logoUrl: null,
  createdAt: DateTime.utc(2026),
  status: status,
);

EmployerJob _job({
  String status = 'pending',
  String? rejectionReason,
  bool isActive = true,
}) => EmployerJob(
  id: 'job-1',
  companyId: 'company-owned-1',
  title: 'Software Engineer',
  description: 'Build and maintain applications for our customers.',
  location: 'Yangon',
  employmentType: 'Full-time',
  requirements: null,
  salaryMin: null,
  salaryMax: null,
  salaryCurrency: 'MMK',
  status: status,
  isActive: isActive,
  rejectionReason: rejectionReason,
  createdAt: DateTime.utc(2026),
);

const _employerUser = AuthUser(
  id: 'employer-1',
  email: 'employer@example.com',
  fullName: 'Employer User',
  role: 'employer',
  isActive: true,
);

class _FakeEmployerCompanyRepository implements EmployerCompanyRepository {
  _FakeEmployerCompanyRepository({Company? initialCompany})
    : companies = [initialCompany ?? _company()];

  List<Company> companies;

  @override
  Future<List<Company>> listMine() async => List<Company>.of(companies);

  @override
  Future<Company> createMine(CompanyCreateInput input) async {
    throw UnimplementedError();
  }

  @override
  Future<Company> updateMine(String companyId, CompanyUpdateInput input) async {
    throw UnimplementedError();
  }
}

class _FakeEmployerJobRepository implements EmployerJobRepository {
  _FakeEmployerJobRepository({List<EmployerJob>? initialJobs})
    : jobs = List<EmployerJob>.of(initialJobs ?? []);

  List<EmployerJob> jobs;
  int createCalls = 0;
  int updateCalls = 0;
  EmployerJobCreateInput? lastCreate;
  EmployerJobUpdateInput? lastUpdate;
  String? updatedJobId;

  @override
  Future<List<EmployerJob>> listMine() async => List<EmployerJob>.of(jobs);

  @override
  Future<EmployerJob> create(EmployerJobCreateInput input) async {
    createCalls++;
    lastCreate = input;
    final created = EmployerJob(
      id: 'job-created-1',
      companyId: input.companyId,
      title: input.title,
      description: input.description,
      location: input.location,
      employmentType: input.employmentType,
      requirements: input.requirements,
      salaryMin: input.salaryMin,
      salaryMax: input.salaryMax,
      salaryCurrency: input.salaryCurrency,
      status: 'pending',
      isActive: true,
      rejectionReason: null,
      createdAt: DateTime.utc(2026),
    );
    jobs = [...jobs, created];
    return created;
  }

  @override
  Future<EmployerJob> update(String jobId, EmployerJobUpdateInput input) async {
    updateCalls++;
    updatedJobId = jobId;
    lastUpdate = input;
    final current = jobs.firstWhere((job) => job.id == jobId);
    final updated = EmployerJob(
      id: current.id,
      companyId: current.companyId,
      title: input.title ?? current.title,
      description: input.description ?? current.description,
      location: input.location ?? current.location,
      employmentType: input.employmentType ?? current.employmentType,
      requirements: input.requirements ?? current.requirements,
      salaryMin: input.salaryMin ?? current.salaryMin,
      salaryMax: input.salaryMax ?? current.salaryMax,
      salaryCurrency: input.salaryCurrency ?? current.salaryCurrency,
      status: input.isActive == null ? 'pending' : current.status,
      isActive: input.isActive ?? current.isActive,
      rejectionReason: current.rejectionReason,
      createdAt: current.createdAt,
    );
    jobs = [
      for (final job in jobs)
        if (job.id == jobId) updated else job,
    ];
    return updated;
  }
}
