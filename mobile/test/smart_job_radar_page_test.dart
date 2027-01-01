import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as mui;
import 'package:seven_stars/pages/smart_job_radar_page.dart';
import 'package:seven_stars/services/job_service.dart';

class _FakeJobRepository implements JobRepository {
  _FakeJobRepository({List<Job>? jobs}) : jobs = jobs ?? _sampleJobs;

  final List<Job> jobs;
  int listCalls = 0;

  @override
  Future<List<Job>> list() async {
    listCalls++;
    return jobs;
  }

  @override
  Future<Job> get(String id) async => jobs.firstWhere((job) => job.id == id);
}

final _sampleJobs = <Job>[
  Job(
    id: 'job-1',
    companyId: 'company-1',
    title: 'Flutter Developer',
    description: 'Build Flutter applications.',
    location: 'Yangon',
    employmentType: 'Full-time',
    requirements: 'Flutter and Dart',
    salaryMin: 500000,
    salaryMax: 1000000,
    salaryCurrency: 'MMK',
    createdAt: DateTime.utc(2026, 12, 15),
    latitude: 16.8661,
    longitude: 96.1951,
  ),
  Job(
    id: 'job-2',
    companyId: 'company-2',
    title: 'Backend Engineer',
    description: 'Build backend APIs.',
    location: 'Mandalay',
    employmentType: 'Full-time',
    requirements: 'Python and FastAPI',
    salaryMin: 700000,
    salaryMax: 1200000,
    salaryCurrency: 'MMK',
    createdAt: DateTime.utc(2026, 12, 16),
    latitude: 21.9588,
    longitude: 96.0891,
  ),
  Job(
    id: 'job-3',
    companyId: 'company-3',
    title: 'Office Assistant',
    description: 'Support office operations.',
    location: 'Naypyidaw',
    employmentType: 'Part-time',
    requirements: 'Communication skills',
    salaryMin: 300000,
    salaryMax: 400000,
    salaryCurrency: 'MMK',
    createdAt: DateTime.utc(2026, 12, 17),
  ),
];

Future<void> _showRadar(
  WidgetTester tester, {
  required JobRepository repository,
  required ValueChanged<Job> onJobSelected,
}) async {
  tester.view.physicalSize = const Size(1200, 2000);
  tester.view.devicePixelRatio = 1;

  await tester.pumpWidget(
    mui.MaterialApp(
      home: mui.Scaffold(
        body: SmartJobRadarPage(
          jobService: repository,
          initialMapMode: false,
          onJobSelected: onJobSelected,
        ),
      ),
    ),
  );

  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  tearDown(() {});

  testWidgets('shows all public jobs and correct map pin count', (
    tester,
  ) async {
    final repository = _FakeJobRepository();
    Job? selectedJob;

    await _showRadar(
      tester,
      repository: repository,
      onJobSelected: (job) => selectedJob = job,
    );

    expect(repository.listCalls, 1);
    expect(find.text('Flutter Developer'), findsOneWidget);
    expect(find.text('Backend Engineer'), findsOneWidget);
    expect(find.text('Office Assistant'), findsOneWidget);
    expect(find.text('3 jobs · 2 map pins'), findsOneWidget);

    await tester.tap(find.text('Flutter Developer'));
    await tester.pump();

    expect(selectedJob?.id, 'job-1');
  });

  testWidgets('shows empty state when there are no public jobs', (
    tester,
  ) async {
    final repository = _FakeJobRepository(jobs: []);

    await _showRadar(tester, repository: repository, onJobSelected: (_) {});

    expect(find.text('0 jobs · 0 map pins'), findsOneWidget);
    expect(find.text('အလုပ်မရှိသေးပါ။'), findsOneWidget);
  });

  testWidgets('shows error and retries loading jobs', (tester) async {
    var shouldFail = true;
    var listCalls = 0;

    final repository = _RetryJobRepository(
      onList: () async {
        listCalls++;
        if (shouldFail) {
          throw Exception('Test network error');
        }
        return _sampleJobs;
      },
    );

    tester.view.physicalSize = const Size(1200, 2000);
    tester.view.devicePixelRatio = 1;

    await tester.pumpWidget(
      mui.MaterialApp(
        home: mui.Scaffold(
          body: SmartJobRadarPage(
            jobService: repository,
            initialMapMode: false,
            onJobSelected: (_) {},
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('အလုပ်များကို ရယူ၍မရပါ။'), findsOneWidget);
    expect(listCalls, 1);

    shouldFail = false;
    await tester.tap(find.text('ပြန်ကြိုးစားမည်'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(listCalls, 2);
    expect(find.text('အလုပ်များကို ရယူ၍မရပါ။'), findsNothing);
    expect(find.text('Flutter Developer'), findsOneWidget);
  });
}

class _RetryJobRepository implements JobRepository {
  _RetryJobRepository({required this.onList});

  final Future<List<Job>> Function() onList;

  @override
  Future<List<Job>> list() => onList();

  @override
  Future<Job> get(String id) async =>
      _sampleJobs.firstWhere((job) => job.id == id);
}
