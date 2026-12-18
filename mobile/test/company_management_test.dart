import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:seven_stars/main.dart';
import 'package:seven_stars/services/auth_service.dart';
import 'package:seven_stars/services/company_service.dart';
import 'package:seven_stars/services/media_service.dart';

void main() {
  testWidgets('company management shows loading then owned company', (
    tester,
  ) async {
    _configureViewport(tester);
    final pendingLoad = Completer<List<Company>>();
    final service = _FakeEmployerCompanyRepository()..pendingLoad = pendingLoad;

    await tester.pumpWidget(
      MaterialApp(home: EmployerCompanyManagementPage(companyService: service)),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pendingLoad.complete([_company(status: 'pending')]);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('company-name')), findsOneWidget);
    expect(find.textContaining('Pending Owner Review'), findsOneWidget);
    final nameField = tester.widget<TextFormField>(
      find.byKey(const ValueKey('company-name')),
    );
    expect(nameField.controller!.text, 'First Test Systems Ltd');
  });

  testWidgets('Employer Profile opens the company management screen', (
    tester,
  ) async {
    _configureViewport(tester);
    final service = _FakeEmployerCompanyRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfilePage(user: _employerUser, companyService: service),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('employer-manage-company')));
    await tester.pumpAndSettle();

    expect(find.byType(EmployerCompanyManagementPage), findsOneWidget);
    expect(find.byKey(const ValueKey('company-name')), findsOneWidget);
  });

  testWidgets('Employer can edit fields for a company from their own list', (
    tester,
  ) async {
    final service = _FakeEmployerCompanyRepository();
    await _openManagement(tester, service);

    await tester.enterText(
      find.byKey(const ValueKey('company-name')),
      'Updated Test Systems Ltd',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-business-type')),
      'Technology services',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-address')),
      '88 Golden Road, Yangon',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-phone')),
      '09123456789',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-contact-email')),
      'updated@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-description')),
      'A verified company description.',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-logo-url')),
      'https://example.com/logo.png',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('company-save')));
    await tester.tap(find.byKey(const ValueKey('company-save')));
    await tester.pumpAndSettle();

    expect(service.updateCalls, 1);
    expect(service.updatedCompanyId, 'company-owned-1');
    expect(service.lastUpdate?.name, 'Updated Test Systems Ltd');
    expect(service.lastUpdate?.businessType, 'Technology services');
    expect(service.lastUpdate?.address, '88 Golden Road, Yangon');
    expect(service.lastUpdate?.phone, '09123456789');
    expect(service.lastUpdate?.contactEmail, 'updated@example.com');
    expect(service.lastUpdate?.description, 'A verified company description.');
    expect(service.lastUpdate?.logoUrl, 'https://example.com/logo.png');
  });

  testWidgets('Employer can register a new company when none exists', (
    tester,
  ) async {
    final service = _FakeEmployerCompanyRepository()..companies = [];
    await _openManagement(tester, service);

    expect(find.byKey(const ValueKey('company-status-card')), findsNothing);
    expect(find.textContaining('Register company'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('company-name')),
      'New Test Systems Ltd',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-business-type')),
      'Technology services',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-address')),
      '88 Golden Road, Yangon',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-phone')),
      '09123456789',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-contact-email')),
      'newcompany@example.com',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-description')),
      'A new company description.',
    );

    await tester.ensureVisible(find.byKey(const ValueKey('company-save')));
    await tester.tap(find.byKey(const ValueKey('company-save')));
    await tester.pumpAndSettle();

    expect(service.createCalls, 1);
    expect(service.updateCalls, 0);
    expect(service.lastCreate?.name, 'New Test Systems Ltd');
    expect(service.lastCreate?.phone, '09123456789');
    expect(service.lastCreate?.contactEmail, 'newcompany@example.com');
    expect(find.textContaining('Waiting for Owner approval'), findsOneWidget);
    expect(find.textContaining('Pending Owner Review'), findsOneWidget);
  });

  testWidgets('invalid contact email prevents company creation', (
    tester,
  ) async {
    final service = _FakeEmployerCompanyRepository()..companies = [];
    await _openManagement(tester, service);

    await tester.enterText(
      find.byKey(const ValueKey('company-name')),
      'New Test Systems Ltd',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-business-type')),
      'Technology services',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-address')),
      '88 Golden Road, Yangon',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-phone')),
      '09123456789',
    );
    await tester.enterText(
      find.byKey(const ValueKey('company-contact-email')),
      'not-an-email',
    );

    await tester.ensureVisible(find.byKey(const ValueKey('company-save')));
    await tester.tap(find.byKey(const ValueKey('company-save')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Enter a valid contact email'), findsOneWidget);
    expect(service.createCalls, 0);
  });

  testWidgets('required field validation prevents API submission', (
    tester,
  ) async {
    final service = _FakeEmployerCompanyRepository();
    await _openManagement(tester, service);

    await tester.enterText(find.byKey(const ValueKey('company-name')), '   ');
    await tester.ensureVisible(find.byKey(const ValueKey('company-save')));
    await tester.tap(find.byKey(const ValueKey('company-save')));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Please enter at least 2 characters'),
      findsOneWidget,
    );
    expect(service.updateCalls, 0);
  });

  testWidgets('successful save refreshes status and explains publication', (
    tester,
  ) async {
    final service = _FakeEmployerCompanyRepository(
      initialCompany: _company(status: 'approved'),
    );
    await _openManagement(tester, service);

    await tester.enterText(
      find.byKey(const ValueKey('company-description')),
      'A corrected company description.',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('company-save')));
    await tester.tap(find.byKey(const ValueKey('company-save')));
    await tester.pumpAndSettle();

    expect(service.listCalls, 1);
    expect(find.textContaining('Pending Owner Review'), findsOneWidget);
    expect(
      find.textContaining('will be public after Owner approval'),
      findsOneWidget,
    );
  });

  testWidgets('pending, approved, and rejected statuses are shown', (
    tester,
  ) async {
    for (final entry in <(String, String)>[
      ('pending', 'Pending Owner Review'),
      ('approved', 'Publicly visible'),
      ('rejected', 'Correction needed'),
    ]) {
      final service = _FakeEmployerCompanyRepository(
        initialCompany: _company(
          status: entry.$1,
          rejectionReason: entry.$1 == 'rejected'
              ? 'Please provide verified details.'
              : null,
        ),
      );
      await _openManagement(tester, service);
      expect(find.textContaining(entry.$2), findsOneWidget);
      if (entry.$1 == 'rejected') {
        expect(
          find.textContaining('Please provide verified details.'),
          findsOneWidget,
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('API failure is displayed without losing the edit form', (
    tester,
  ) async {
    final service = _FakeEmployerCompanyRepository()
      ..updateError = const CompanyServiceException(
        500,
        'Network error. Check your connection and retry. / ပြန်ကြိုးစားပါ။',
      );
    await _openManagement(tester, service);

    await tester.ensureVisible(find.byKey(const ValueKey('company-save')));
    await tester.tap(find.byKey(const ValueKey('company-save')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Network error'), findsOneWidget);
    expect(find.byKey(const ValueKey('company-name')), findsOneWidget);
  });

  testWidgets('expired session offers sign-in instead of retrying a mutation', (
    tester,
  ) async {
    final service = _FakeEmployerCompanyRepository()
      ..updateError = const CompanyServiceException(
        401,
        'Session expired. Sign in again. / ပြန်ဝင်ပါ။',
      );
    await _openManagement(tester, service);

    await tester.ensureVisible(find.byKey(const ValueKey('company-save')));
    await tester.tap(find.byKey(const ValueKey('company-save')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('company-save-error')), findsOneWidget);

    await tester.tap(find.text('Sign in again / ပြန်လည်ဝင်ရောက်ရန်'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(service.updateCalls, 1);
  });
}

Future<void> _openManagement(
  WidgetTester tester,
  _FakeEmployerCompanyRepository service,
) async {
  _configureViewport(tester);
  await tester.pumpWidget(
    MaterialApp(
      home: EmployerCompanyManagementPage(
        companyService: service,
        mediaLoader: _emptyMediaLoader,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<List<MediaAsset>> _emptyMediaLoader() async => <MediaAsset>[];

void _configureViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Company _company({String status = 'pending', String? rejectionReason}) =>
    Company(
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
      rejectionReason: rejectionReason,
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
  Completer<List<Company>>? pendingLoad;
  CompanyServiceException? loadError;
  CompanyServiceException? updateError;
  CompanyServiceException? createError;
  int listCalls = 0;
  int createCalls = 0;
  int updateCalls = 0;
  CompanyCreateInput? lastCreate;
  String? updatedCompanyId;
  CompanyUpdateInput? lastUpdate;

  @override
  Future<List<Company>> listMine() async {
    listCalls++;
    if (loadError != null) throw loadError!;
    final completer = pendingLoad;
    if (completer != null) return completer.future;
    return List<Company>.of(companies);
  }

  @override
  Future<Company> createMine(CompanyCreateInput input) async {
    createCalls++;
    lastCreate = input;
    if (createError != null) throw createError!;
    final created = Company(
      id: 'company-created-1',
      name: input.name,
      businessType: input.businessType,
      address: input.address,
      phone: input.phone,
      contactEmail: input.contactEmail,
      description: input.description.isEmpty ? null : input.description,
      logoUrl: input.logoUrl.isEmpty ? null : input.logoUrl,
      createdAt: DateTime.utc(2026),
      status: 'pending',
    );
    companies = [...companies, created];
    return created;
  }

  @override
  Future<Company> updateMine(String companyId, CompanyUpdateInput input) async {
    updateCalls++;
    updatedCompanyId = companyId;
    lastUpdate = input;
    if (updateError != null) throw updateError!;

    final current = companies.firstWhere((company) => company.id == companyId);
    final updated = Company(
      id: current.id,
      name: input.name,
      businessType: input.businessType,
      address: input.address,
      phone: input.phone,
      contactEmail: input.contactEmail,
      description: input.description.isEmpty ? null : input.description,
      logoUrl: input.logoUrl.isEmpty ? null : input.logoUrl,
      createdAt: current.createdAt,
      status: 'pending',
      rejectionReason: null,
    );
    companies = [
      for (final company in companies)
        if (company.id == companyId) updated else company,
    ];
    return updated;
  }
}
