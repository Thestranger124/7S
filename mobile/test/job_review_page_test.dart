import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:seven_stars/pages/job_review_page.dart';
import 'package:seven_stars/services/job_review_service.dart';

class FakeJobReviewRepository implements JobReviewRepository {
  FakeJobReviewRepository({List<ReviewJob>? jobs, this.shouldFail = false})
    : jobs = jobs ?? [testJob];

  List<ReviewJob> jobs;
  final bool shouldFail;
  final List<String> reviewedStatuses = [];

  static const testJob = ReviewJob(
    id: 'job-001',
    companyId: 'company-001',
    employerUserId: 'employer-001',
    title: 'Flutter Developer',
    description: 'Develop mobile applications',
    location: 'Yangon',
    employmentType: 'full_time',
    status: 'pending',
    isActive: true,
    salaryMin: 500000,
    salaryMax: 1000000,
    salaryCurrency: 'MMK',
  );

  @override
  Future<List<ReviewJob>> listPending() async {
    if (shouldFail) {
      throw const JobReviewServiceException(403, 'Permission မရှိပါ။');
    }
    return List.of(jobs);
  }

  @override
  Future<void> review(
    String jobId,
    String status, {
    String? rejectionReason,
  }) async {
    reviewedStatuses.add(status);
    jobs.removeWhere((job) => job.id == jobId);
  }
}

void main() {
  Future<void> openPage(
    WidgetTester tester,
    FakeJobReviewRepository repository,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: JobReviewPage(repository: repository)),
    );
    await tester.pumpAndSettle();
  }

  group('JobReviewPage', () {
    testWidgets('displays pending job information', (tester) async {
      final repository = FakeJobReviewRepository();

      await openPage(tester, repository);

      expect(find.text('Job Approval'), findsOneWidget);
      expect(find.text('Flutter Developer'), findsOneWidget);
      expect(find.text('တည်နေရာ - Yangon'), findsOneWidget);
      expect(find.textContaining('500000'), findsOneWidget);
      expect(find.byKey(const ValueKey('approve-job-001')), findsOneWidget);
      expect(find.byKey(const ValueKey('reject-job-001')), findsOneWidget);
    });

    testWidgets('shows empty state when there are no pending jobs', (
      tester,
    ) async {
      final repository = FakeJobReviewRepository(jobs: []);

      await openPage(tester, repository);

      expect(find.text('စစ်ဆေးရန် Job မရှိသေးပါ။'), findsOneWidget);
    });

    testWidgets('shows permission error and retry option', (tester) async {
      final repository = FakeJobReviewRepository(shouldFail: true);

      await openPage(tester, repository);

      expect(find.text('Permission မရှိပါ။'), findsOneWidget);
      expect(find.text('ပြန်ကြိုးစားရန်'), findsOneWidget);
    });

    testWidgets('approves job after confirmation', (tester) async {
      final repository = FakeJobReviewRepository();

      await openPage(tester, repository);

      await tester.tap(find.byKey(const ValueKey('approve-job-001')));
      await tester.pumpAndSettle();

      expect(find.text('Job Approval အတည်ပြုရန်'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
      await tester.pumpAndSettle();

      expect(repository.reviewedStatuses, ['approved']);
      expect(find.text('Flutter Developer'), findsNothing);
      expect(find.text('Job ကို Approve လုပ်ပြီးပါပြီ။'), findsOneWidget);
    });

    testWidgets('rejects job with a reason', (tester) async {
      final repository = FakeJobReviewRepository();

      await openPage(tester, repository);

      await tester.tap(find.byKey(const ValueKey('reject-job-001')));
      await tester.pumpAndSettle();

      expect(find.text('Reject အကြောင်းပြချက်'), findsWidgets);

      await tester.enterText(
        find.byKey(const ValueKey('job-rejection-reason')),
        'Incomplete job details',
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Reject'));
      await tester.pumpAndSettle();

      expect(repository.reviewedStatuses, ['rejected']);
      expect(find.text('Flutter Developer'), findsNothing);
      expect(find.text('Job ကို Reject လုပ်ပြီးပါပြီ။'), findsOneWidget);
    });
  });
}
