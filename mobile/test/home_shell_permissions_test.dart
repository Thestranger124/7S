import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:seven_stars/main.dart';
import 'package:seven_stars/services/auth_service.dart';
import 'package:seven_stars/services/permission_service.dart';
import 'package:seven_stars/services/job_review_service.dart';

class FakePermissionRepository implements PermissionRepository {
  FakePermissionRepository({
    required this.role,
    this.permissions = const {},
    this.shouldFail = false,
  });

  final String role;
  final Set<String> permissions;
  final bool shouldFail;
  int calls = 0;

  @override
  Future<MyPermissions> loadMine() async {
    calls++;

    if (shouldFail) {
      throw Exception('Permission request failed');
    }

    return MyPermissions(
      userId: 'test-user',
      role: role,
      permissions: permissions,
    );
  }
}

class FakeJobReviewRepository implements JobReviewRepository {
  @override
  Future<List<ReviewJob>> listPending() async => [];

  @override
  Future<void> review(
    String jobId,
    String status, {
    String? rejectionReason,
  }) async {}
}

AuthUser testUser(String role) => AuthUser(
  id: 'test-user',
  email: 'test@example.com',
  fullName: 'Test User',
  role: role,
  isActive: true,
);

Future<void> pumpHomeShell(
  WidgetTester tester, {
  required String role,
  PermissionRepository? permissionRepository,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: HomeShell(
        user: testUser(role),
        permissionService: permissionRepository,
        jobReviewService: FakeJobReviewRepository(),
      ),
    ),
  );

  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('HomeShell review permissions', () {
    testWidgets('Owner sees Company Review, Job Review and Media Review', (tester) async {
      await pumpHomeShell(tester, role: 'owner');

      expect(find.text('Company Review'), findsOneWidget);
      expect(find.text('Job Review'), findsOneWidget);
      expect(find.text('Media Review'), findsOneWidget);
    });

    testWidgets('Admin with jobs.approve sees Job Review only', (tester) async {
      final permissions = FakePermissionRepository(
        role: 'admin',
        permissions: {'jobs.approve'},
      );

      await pumpHomeShell(
        tester,
        role: 'admin',
        permissionRepository: permissions,
      );

      expect(find.text('Company Review'), findsNothing);
      expect(find.text('Job Review'), findsOneWidget);
      expect(find.text('Media Review'), findsNothing);
      expect(permissions.calls, 1);
    });

    testWidgets('Staff without jobs.approve cannot see review menus', (
      tester,
    ) async {
      final permissions = FakePermissionRepository(role: 'staff');

      await pumpHomeShell(
        tester,
        role: 'staff',
        permissionRepository: permissions,
      );

      expect(find.text('Job Review'), findsNothing);
      expect(find.text('Media Review'), findsNothing);
    });

    testWidgets('Worker does not request permissions or see review menus', (
      tester,
    ) async {
      final permissions = FakePermissionRepository(
        role: 'worker',
        permissions: {'jobs.approve'},
      );

      await pumpHomeShell(
        tester,
        role: 'worker',
        permissionRepository: permissions,
      );

      expect(permissions.calls, 0);
      expect(find.text('Job Review'), findsNothing);
      expect(find.text('Media Review'), findsNothing);
    });

    testWidgets('Permission API failure hides review menus', (tester) async {
      final permissions = FakePermissionRepository(
        role: 'admin',
        shouldFail: true,
      );

      await pumpHomeShell(
        tester,
        role: 'admin',
        permissionRepository: permissions,
      );

      expect(find.text('Job Review'), findsNothing);
      expect(find.text('Media Review'), findsNothing);
    });

    testWidgets('Permission role mismatch hides Job Review', (tester) async {
      final permissions = FakePermissionRepository(
        role: 'worker',
        permissions: {'jobs.approve'},
      );

      await pumpHomeShell(
        tester,
        role: 'admin',
        permissionRepository: permissions,
      );

      expect(find.text('Job Review'), findsNothing);
    });
  });
}
