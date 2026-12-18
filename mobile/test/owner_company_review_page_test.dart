import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:seven_stars/pages/owner_company_review_page.dart';
import 'package:seven_stars/services/company_service.dart';
import 'package:seven_stars/services/owner_company_review_service.dart';

class FakeOwnerCompanyReviewRepository
    implements OwnerCompanyReviewRepository {
  FakeOwnerCompanyReviewRepository({
    List<Company>? companies,
    this.shouldFail = false,
  }) : companies = companies ?? [testCompany];

  List<Company> companies;
  final bool shouldFail;
  final List<String> reviewedStatuses = [];
  int loadCount = 0;

  static final testCompany = Company(
    id: 'company-001',
    name: 'Test Company',
    businessType: 'Technology',
    address: 'Yangon',
    phone: '09123456789',
    contactEmail: 'test@example.com',
    description: 'Test company description',
    logoUrl: null,
    createdAt: DateTime.utc(2026, 12, 17),
    status: 'pending',
  );

  @override
  Future<List<Company>> listPending() async {
    loadCount++;
    if (shouldFail) {
      throw const OwnerCompanyReviewException(403, 'Permission မရှိပါ။');
    }
    return List.of(companies);
  }

  @override
  Future<void> review(
    String companyId,
    String status, {
    String? rejectionReason,
  }) async {
    reviewedStatuses.add(status);
    companies.removeWhere((company) => company.id == companyId);
  }
}

void main() {
  Future<void> openPage(
    WidgetTester tester,
    FakeOwnerCompanyReviewRepository repository,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OwnerCompanyReviewPage(repository: repository),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('OwnerCompanyReviewPage', () {
    testWidgets('displays pending company information', (tester) async {
      final repository = FakeOwnerCompanyReviewRepository();

      await openPage(tester, repository);

      expect(find.text('Company Review'), findsOneWidget);
      expect(find.text('Test Company'), findsOneWidget);
      expect(find.text('လုပ်ငန်းအမျိုးအစား - Technology'), findsOneWidget);
      expect(find.text('လိပ်စာ - Yangon'), findsOneWidget);
      expect(find.byKey(const ValueKey('approve-company-company-001')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('reject-company-company-001')),
          findsOneWidget);
    });

    testWidgets('shows empty state when no pending companies exist',
        (tester) async {
      final repository = FakeOwnerCompanyReviewRepository(companies: []);

      await openPage(tester, repository);

      expect(find.text('စစ်ဆေးရန် ကုမ္ပဏီမရှိသေးပါ။'), findsOneWidget);
    });

    testWidgets('shows permission error and retry option', (tester) async {
      final repository = FakeOwnerCompanyReviewRepository(shouldFail: true);

      await openPage(tester, repository);

      expect(find.text('Permission မရှိပါ။'), findsOneWidget);
      expect(find.text('ပြန်ကြိုးစားရန်'), findsOneWidget);
    });

    testWidgets('approves company after confirmation', (tester) async {
      final repository = FakeOwnerCompanyReviewRepository();

      await openPage(tester, repository);

      await tester.tap(
        find.byKey(const ValueKey('approve-company-company-001')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Company Approval အတည်ပြုရန်'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
      await tester.pumpAndSettle();

      expect(repository.reviewedStatuses, ['approved']);
      expect(find.text('Test Company'), findsNothing);
    });

    testWidgets('rejects company with a reason', (tester) async {
      final repository = FakeOwnerCompanyReviewRepository();

      await openPage(tester, repository);

      await tester.tap(
        find.byKey(const ValueKey('reject-company-company-001')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reject အကြောင်းပြချက်'), findsWidgets);

      await tester.enterText(
        find.byKey(const ValueKey('company-rejection-reason')),
        'Incomplete documents',
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Reject'));
      await tester.pumpAndSettle();

      expect(repository.reviewedStatuses, ['rejected']);
      expect(find.text('Test Company'), findsNothing);
    });

    testWidgets('refresh reloads pending companies', (tester) async {
      final repository = FakeOwnerCompanyReviewRepository();

      await openPage(tester, repository);
      expect(repository.loadCount, 1);

      await tester.tap(
        find.byKey(const ValueKey('refresh-company-review')),
      );
      await tester.pumpAndSettle();

      expect(repository.loadCount, 2);
    });
  });
}
