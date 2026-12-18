import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:seven_stars/pages/application_pages.dart';
import 'package:seven_stars/services/application_service.dart';

void main() {
  testWidgets('Worker application list displays job title', (tester) async {
    await tester.pumpWidget(
      mui.MaterialApp(home: MyApplicationsPage(repository: _FakeRepository())),
    );
    await tester.pumpAndSettle();

    expect(find.text('Python Developer'), findsOneWidget);
    expect(find.text('Job ID: test-job-id'), findsNothing);
  });

  testWidgets('Employer application list displays job title and worker', (
    tester,
  ) async {
    await tester.pumpWidget(
      mui.MaterialApp(
        home: EmployerApplicationsPage(repository: _FakeRepository()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Python Developer'), findsOneWidget);
    expect(find.text('Test Worker'), findsOneWidget);
    expect(find.text('Job ID: test-job-id'), findsOneWidget);
  });

  testWidgets('Employer filter defaults to All and shows all applications', (
    tester,
  ) async {
    final repository = _FakeRepository(applications: _multipleApplications());

    await tester.pumpWidget(
      mui.MaterialApp(home: EmployerApplicationsPage(repository: repository)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pending Worker'), findsOneWidget);
    expect(find.text('Shortlisted Worker'), findsOneWidget);
    expect(find.text('Hired Worker'), findsOneWidget);
  });

  testWidgets('Employer Pending filter shows only pending applications', (
    tester,
  ) async {
    final repository = _FakeRepository(applications: _multipleApplications());

    await tester.pumpWidget(
      mui.MaterialApp(home: EmployerApplicationsPage(repository: repository)),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find
          .byWidgetPredicate(
            (widget) => widget.runtimeType.toString().startsWith(
              'DropdownButtonFormField',
            ),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('စောင့်ဆိုင်းဆဲ').last);
    await tester.pumpAndSettle();

    expect(find.text('Pending Worker'), findsOneWidget);
    expect(find.text('Shortlisted Worker'), findsNothing);
    expect(find.text('Hired Worker'), findsNothing);
  });

  testWidgets(
    'Employer Shortlisted filter shows only shortlisted applications',
    (tester) async {
      final repository = _FakeRepository(applications: _multipleApplications());

      await tester.pumpWidget(
        mui.MaterialApp(home: EmployerApplicationsPage(repository: repository)),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find
            .byWidgetPredicate(
              (widget) => widget.runtimeType.toString().startsWith(
                'DropdownButtonFormField',
              ),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('ရွေးချယ်ထားသည်').last);
      await tester.pumpAndSettle();

      expect(find.text('Pending Worker'), findsNothing);
      expect(find.text('Shortlisted Worker'), findsOneWidget);
      expect(find.text('Hired Worker'), findsNothing);
    },
  );

  testWidgets('Employer filter displays empty state when no match exists', (
    tester,
  ) async {
    final repository = _FakeRepository(applications: _multipleApplications());

    await tester.pumpWidget(
      mui.MaterialApp(home: EmployerApplicationsPage(repository: repository)),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find
          .byWidgetPredicate(
            (widget) => widget.runtimeType.toString().startsWith(
              'DropdownButtonFormField',
            ),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('ပယ်ချထားသည်').last);
    await tester.pumpAndSettle();

    expect(find.text('ဒီအခြေအနေအတွက် လျှောက်ထားသူမရှိပါ။'), findsOneWidget);
    expect(find.text('Pending Worker'), findsNothing);
    expect(find.text('Shortlisted Worker'), findsNothing);
    expect(find.text('Hired Worker'), findsNothing);
  });
  testWidgets('Employer review submits status and note', (tester) async {
    final repository = _FakeRepository();

    await tester.pumpWidget(
      mui.MaterialApp(home: EmployerApplicationsPage(repository: repository)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('စိစစ် / အခြေအနေပြောင်းရန်'));
    await tester.pumpAndSettle();

    final dropdowns = find.byWidgetPredicate(
      (widget) =>
          widget.runtimeType.toString().startsWith('DropdownButtonFormField'),
    );

    await tester.tap(dropdowns.last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ရွေးချယ်ထားသည်').last);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(mui.TextField), 'Interview scheduled');

    await tester.tap(find.text('သိမ်းမည်'));
    await tester.pumpAndSettle();

    expect(repository.reviewCalls, 1);
    expect(repository.reviewedApplicationId, 'test-application-id');
    expect(repository.reviewedStatus, 'shortlisted');
    expect(repository.reviewedEmployerNote, 'Interview scheduled');
    expect(find.text('Application အခြေအနေ ပြောင်းပြီးပါပြီ။'), findsOneWidget);
  });

  testWidgets('Employer review cancel does not submit', (tester) async {
    final repository = _FakeRepository();

    await tester.pumpWidget(
      mui.MaterialApp(home: EmployerApplicationsPage(repository: repository)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('စိစစ် / အခြေအနေပြောင်းရန်'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('မလုပ်တော့ပါ'));
    await tester.pumpAndSettle();

    expect(repository.reviewCalls, 0);
  });

  testWidgets('Finalized applications have no review button', (tester) async {
    final repository = _FakeRepository(
      applications: [
        _makeApplication(
          id: 'hired-id',
          worker: 'Hired Worker',
          status: 'hired',
        ),
        _makeApplication(
          id: 'rejected-id',
          worker: 'Rejected Worker',
          status: 'rejected',
        ),
      ],
    );

    await tester.pumpWidget(
      mui.MaterialApp(home: EmployerApplicationsPage(repository: repository)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Hired Worker'), findsOneWidget);
    expect(find.text('Rejected Worker'), findsOneWidget);
    expect(find.text('စိစစ် / အခြေအနေပြောင်းရန်'), findsNothing);
  });

  testWidgets('Worker empty state supports pull to refresh', (tester) async {
    final repository = _FakeRepository(applications: []);
    repository.mineApplications = [];

    await tester.pumpWidget(
      mui.MaterialApp(home: MyApplicationsPage(repository: repository)),
    );
    await tester.pumpAndSettle();

    expect(find.text('အလုပ်လျှောက်ထားမှု မရှိသေးပါ။'), findsOneWidget);
    expect(repository.mineCalls, 1);

    repository.mineApplications = [
      _makeApplication(
        id: 'refreshed-id',
        worker: 'Refreshed Worker',
        status: 'pending',
        jobTitle: 'Refreshed Python Role',
      ),
    ];

    await tester.dragFrom(const Offset(200, 100), const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(repository.mineCalls, 2);
    expect(find.text('Refreshed Python Role'), findsOneWidget);
    expect(find.text('အလုပ်လျှောက်ထားမှု မရှိသေးပါ။'), findsNothing);
  });
}

List<JobApplication> _multipleApplications() => [
  _makeApplication(
    id: 'pending-id',
    worker: 'Pending Worker',
    status: 'pending',
  ),
  _makeApplication(
    id: 'shortlisted-id',
    worker: 'Shortlisted Worker',
    status: 'shortlisted',
  ),
  _makeApplication(id: 'hired-id', worker: 'Hired Worker', status: 'hired'),
];

JobApplication _makeApplication({
  required String id,
  required String worker,
  required String status,
  String jobTitle = 'Python Developer',
}) {
  return JobApplication(
    id: id,
    jobId: 'test-job-id',
    jobTitle: jobTitle,
    workerFullName: worker,
    status: status,
    createdAt: DateTime.utc(2026, 12, 16),
  );
}

class _FakeRepository implements ApplicationRepository {
  _FakeRepository({List<JobApplication>? applications})
    : applications =
          applications ??
          [
            _makeApplication(
              id: 'test-application-id',
              worker: 'Test Worker',
              status: 'pending',
            ),
          ];

  final List<JobApplication> applications;

  JobApplication get application => applications.first;

  @override
  Future<JobApplication> apply({
    required String jobId,
    String? resumeText,
    String? resumeMediaId,
    String? coverLetter,
  }) async => application;

  List<JobApplication>? mineApplications;
  int mineCalls = 0;

  @override
  Future<List<JobApplication>> listMine() async {
    mineCalls++;
    return mineApplications ?? applications;
  }

  @override
  Future<List<JobApplication>> listEmployerApplications() async => applications;

  int reviewCalls = 0;
  String? reviewedApplicationId;
  String? reviewedStatus;
  String? reviewedEmployerNote;

  @override
  Future<JobApplication> review({
    required String applicationId,
    required String status,
    String? employerNote,
  }) async {
    reviewCalls++;
    reviewedApplicationId = applicationId;
    reviewedStatus = status;
    reviewedEmployerNote = employerNote;
    return application;
  }

  @override
  Future<void> previewResume(String applicationId) async {}
}
