import 'package:material_ui/material_ui.dart';

import '../services/application_service.dart';

String _statusLabel(String status) {
  switch (status) {
    case 'pending':
      return 'စောင့်ဆိုင်းဆဲ';
    case 'reviewing':
      return 'စိစစ်နေသည်';
    case 'shortlisted':
      return 'ရွေးချယ်ထားသည်';
    case 'rejected':
      return 'ပယ်ချထားသည်';
    case 'hired':
      return 'အလုပ်ခန့်ထားသည်';
    default:
      return status;
  }
}

String _dateLabel(DateTime date) {
  final local = date.toLocal();
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
}

class MyApplicationsPage extends StatefulWidget {
  const MyApplicationsPage({super.key, this.repository});

  final ApplicationRepository? repository;

  @override
  State<MyApplicationsPage> createState() => _MyApplicationsPageState();
}

class _MyApplicationsPageState extends State<MyApplicationsPage> {
  late Future<List<JobApplication>> _future;

  ApplicationRepository get _repository =>
      widget.repository ?? ApplicationService.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _future = _repository.listMine();
  }

  Future<void> _refresh() async {
    final future = _repository.listMine();
    setState(() {
      _future = future;
    });
    try {
      await future;
    } catch (_) {
      // FutureBuilder displays the loading error.
    }
  }

  void _retry() {
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Applications / လျှောက်ထားမှုများ'),
        actions: [
          IconButton(onPressed: _retry, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: FutureBuilder<List<JobApplication>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('လျှောက်ထားမှုများ ရယူ၍မရပါ။'),
                  TextButton(
                    onPressed: _retry,
                    child: const Text('ပြန်ကြိုးစားမည်'),
                  ),
                ],
              ),
            );
          }

          final applications = snapshot.data ?? [];
          if (applications.isEmpty) {
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 220),
                  Center(child: Text('အလုပ်လျှောက်ထားမှု မရှိသေးပါ။')),
                ],
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: applications.length,
              itemBuilder: (context, index) {
                final application = applications[index];
                return Card(
                  color: Colors.white,
                  child: ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.work_outline),
                    ),
                    title: Text(
                      application.jobTitle?.trim().isNotEmpty == true
                          ? application.jobTitle!
                          : 'Job ID: ${application.jobId}',
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('အခြေအနေ: ${_statusLabel(application.status)}'),
                        Text(
                          'လျှောက်ထားသည့်နေ့: '
                          '${_dateLabel(application.createdAt)}',
                        ),
                        if (application.coverLetter?.isNotEmpty == true)
                          Text(
                            application.coverLetter!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        if (application.employerNote?.isNotEmpty == true)
                          Text(
                            'Employer မှတ်ချက်: ${application.employerNote}',
                          ),
                      ],
                    ),
                    isThreeLine: true,
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class EmployerApplicationsPage extends StatefulWidget {
  const EmployerApplicationsPage({super.key, this.repository});

  final ApplicationRepository? repository;

  @override
  State<EmployerApplicationsPage> createState() =>
      _EmployerApplicationsPageState();
}

class _EmployerApplicationsPageState extends State<EmployerApplicationsPage> {
  late Future<List<JobApplication>> _future;
  bool _busy = false;
  String _selectedStatus = 'all';

  ApplicationRepository get _repository =>
      widget.repository ?? ApplicationService.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _future = _repository.listEmployerApplications();
  }

  Future<void> _refresh() async {
    final future = _repository.listEmployerApplications();
    setState(() {
      _future = future;
    });
    try {
      await future;
    } catch (_) {
      // FutureBuilder displays the loading error.
    }
  }

  void _retry() {
    _refresh();
  }

  Future<void> _review(JobApplication application) async {
    if (application.status == 'hired' || application.status == 'rejected') {
      return;
    }

    String status = 'reviewing';
    String employerNote = '';

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Application စိစစ်ရန်'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: status,
                  decoration: const InputDecoration(labelText: 'အခြေအနေ'),
                  items: const [
                    DropdownMenuItem(
                      value: 'reviewing',
                      child: Text('စိစစ်နေသည်'),
                    ),
                    DropdownMenuItem(
                      value: 'shortlisted',
                      child: Text('ရွေးချယ်ထားသည်'),
                    ),
                    DropdownMenuItem(
                      value: 'rejected',
                      child: Text('ပယ်ချသည်'),
                    ),
                    DropdownMenuItem(
                      value: 'hired',
                      child: Text('အလုပ်ခန့်သည်'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => status = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  maxLines: 3,
                  onChanged: (value) => employerNote = value,
                  decoration: const InputDecoration(
                    labelText: 'မှတ်ချက် (ရွေးချယ်နိုင်သည်)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('မလုပ်တော့ပါ'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('သိမ်းမည်'),
            ),
          ],
        ),
      ),
    );

    if (result != true || !mounted) {
      return;
    }

    setState(() => _busy = true);
    try {
      await _repository.review(
        applicationId: application.id,
        status: status,
        employerNote: employerNote,
      );
      if (!mounted) return;
      await _refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Application အခြေအနေ ပြောင်းပြီးပါပြီ။')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('ပြောင်းလဲ၍မရပါ: $error')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _previewResume(JobApplication application) async {
    try {
      await _repository.previewResume(application.id);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('CV ဖွင့်၍မရပါ: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Manage Applicants / လျှောက်ထားသူများ'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _retry,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<JobApplication>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('လျှောက်ထားသူများ ရယူ၍မရပါ။'),
                  TextButton(
                    onPressed: _retry,
                    child: const Text('ပြန်ကြိုးစားမည်'),
                  ),
                ],
              ),
            );
          }

          final applications = snapshot.data ?? [];
          if (applications.isEmpty) {
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 220),
                  Center(child: Text('လျှောက်ထားသူ မရှိသေးပါ။')),
                ],
              ),
            );
          }

          final filteredApplications = _selectedStatus == 'all'
              ? applications
              : applications
                    .where((item) => item.status == _selectedStatus)
                    .toList();

          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: filteredApplications.isEmpty
                  ? 2
                  : filteredApplications.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: DropdownButtonFormField<String>(
                      initialValue: _selectedStatus,
                      decoration: const InputDecoration(
                        labelText: 'အခြေအနေအလိုက် စစ်ထုတ်ရန်',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('အားလုံး')),
                        DropdownMenuItem(
                          value: 'pending',
                          child: Text('စောင့်ဆိုင်းဆဲ'),
                        ),
                        DropdownMenuItem(
                          value: 'reviewing',
                          child: Text('စိစစ်နေသည်'),
                        ),
                        DropdownMenuItem(
                          value: 'shortlisted',
                          child: Text('ရွေးချယ်ထားသည်'),
                        ),
                        DropdownMenuItem(
                          value: 'rejected',
                          child: Text('ပယ်ချထားသည်'),
                        ),
                        DropdownMenuItem(
                          value: 'hired',
                          child: Text('အလုပ်ခန့်ထားသည်'),
                        ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setState(() => _selectedStatus = value);
                        }
                      },
                    ),
                  );
                }

                if (filteredApplications.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: Text('ဒီအခြေအနေအတွက် လျှောက်ထားသူမရှိပါ။'),
                    ),
                  );
                }

                final application = filteredApplications[index - 1];
                final finalized =
                    application.status == 'hired' ||
                    application.status == 'rejected';

                return Card(
                  color: Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          application.workerFullName ?? 'Worker',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          application.jobTitle?.trim().isNotEmpty == true
                              ? application.jobTitle!
                              : 'Job ID: ${application.jobId}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text('Job ID: ${application.jobId}'),
                        Text(
                          'လျှောက်ထားသည့်နေ့: '
                          '${_dateLabel(application.createdAt)}',
                        ),
                        Text('အခြေအနေ: ${_statusLabel(application.status)}'),
                        if (application.coverLetter?.isNotEmpty == true) ...[
                          const SizedBox(height: 8),
                          const Text(
                            'Cover Letter',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(application.coverLetter!),
                        ],
                        if (application.resumeText?.isNotEmpty == true) ...[
                          const SizedBox(height: 8),
                          const Text(
                            'Resume Text',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(application.resumeText!),
                        ],
                        if (application.employerNote?.isNotEmpty == true)
                          Text('မှတ်ချက်: ${application.employerNote}'),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (application.resumeMediaId != null)
                              OutlinedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _previewResume(application),
                                icon: const Icon(Icons.picture_as_pdf),
                                label: const Text('CV ကြည့်ရန်'),
                              ),
                            if (!finalized)
                              FilledButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _review(application),
                                icon: const Icon(Icons.rate_review_outlined),
                                label: const Text('စိစစ် / အခြေအနေပြောင်းရန်'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
