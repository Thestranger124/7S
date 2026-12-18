import 'package:material_ui/material_ui.dart';

import '../services/job_review_service.dart';

class JobReviewPage extends StatefulWidget {
  const JobReviewPage({super.key, this.repository});

  final JobReviewRepository? repository;

  @override
  State<JobReviewPage> createState() => _JobReviewPageState();
}

class _JobReviewPageState extends State<JobReviewPage> {
  late final JobReviewRepository _repository;

  List<ReviewJob> _jobs = [];
  bool _loading = true;
  String? _error;
  final Set<String> _processing = {};

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? JobReviewService.instance;
    _loadJobs();
  }

  Future<void> _loadJobs() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final jobs = await _repository.listPending();

      if (!mounted) return;

      setState(() {
        _jobs = jobs;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _error = error is JobReviewServiceException
            ? error.message
            : 'Job များရယူရာတွင် အမှားဖြစ်ပွားခဲ့ပါသည်။';
        _loading = false;
      });
    }
  }

  Future<bool> _confirmApproval(ReviewJob job) async {
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Job Approval အတည်ပြုရန်'),
            content: Text(
              '"${job.title}" ကို အများပြည်သူကြည့်ရှုနိုင်ရန် '
              'Approve လုပ်မှာ သေချာပါသလား။',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('မလုပ်တော့ပါ'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Approve'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<String?> _askRejectionReason() async {
    String reasonText = '';
    String? validationError;

    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              scrollable: true,
              title: const Text('Reject အကြောင်းပြချက်'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Employer ကို ပြသမည့် Reject အကြောင်းပြချက်ကို ရေးပါ။',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('job-rejection-reason'),
                    maxLines: 4,
                    maxLength: 2000,
                    onChanged: (value) {
                      reasonText = value;
                    },
                    decoration: InputDecoration(
                      hintText: 'Reject အကြောင်းပြချက်',
                      border: const OutlineInputBorder(),
                      errorText: validationError,
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('မလုပ်တော့ပါ'),
                ),
                FilledButton(
                  onPressed: () {
                    final reason = reasonText.trim();

                    if (reason.length < 3) {
                      setDialogState(() {
                        validationError =
                            'အကြောင်းပြချက် အနည်းဆုံး ၃ လုံး ရေးပေးပါ။';
                      });
                      return;
                    }

                    Navigator.pop(dialogContext, reason);
                  },
                  child: const Text('Reject'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _review(ReviewJob job, String status) async {
    if (_processing.contains(job.id)) return;

    if (status == 'approved') {
      final confirmed = await _confirmApproval(job);
      if (!confirmed || !mounted) return;
    }

    String? reason;

    if (status == 'rejected') {
      reason = await _askRejectionReason();
      if (reason == null || !mounted) return;
    }

    setState(() {
      _processing.add(job.id);
    });

    try {
      await _repository.review(job.id, status, rejectionReason: reason);

      if (!mounted) return;

      setState(() {
        _jobs.removeWhere((item) => item.id == job.id);
        _processing.remove(job.id);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'approved'
                ? 'Job ကို Approve လုပ်ပြီးပါပြီ။'
                : 'Job ကို Reject လုပ်ပြီးပါပြီ။',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _processing.remove(job.id);
      });

      final message = error is JobReviewServiceException
          ? error.message
          : 'လုပ်ဆောင်မှု မအောင်မြင်ပါ။ ပြန်ကြိုးစားပါ။';

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  String _salaryText(ReviewJob job) {
    if (job.salaryMin == null && job.salaryMax == null) {
      return 'လစာ - ညှိနှိုင်းရန်';
    }

    final min = job.salaryMin;
    final max = job.salaryMax;

    if (min != null && max != null) {
      return 'လစာ - $min - $max ${job.salaryCurrency}';
    }

    if (min != null) {
      return 'လစာ - $min ${job.salaryCurrency} မှစ';
    }

    return 'လစာ - $max ${job.salaryCurrency} အထိ';
  }

  Widget _buildJobCard(ReviewJob job) {
    final processing = _processing.contains(job.id);

    return Card(
      key: ValueKey('review-job-${job.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              job.title,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text('တည်နေရာ - ${job.location}'),
            Text('အလုပ်အမျိုးအစား - ${job.employmentType}'),
            Text(_salaryText(job)),
            const SizedBox(height: 10),
            Text(job.description, maxLines: 5, overflow: TextOverflow.ellipsis),
            if (job.requirements != null &&
                job.requirements!.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'လိုအပ်ချက် - ${job.requirements}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 14),
            if (processing)
              const Center(child: CircularProgressIndicator())
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: ValueKey('approve-${job.id}'),
                    onPressed: () => _review(job, 'approved'),
                    icon: const Icon(Icons.check),
                    label: const Text('Approve'),
                  ),
                  OutlinedButton.icon(
                    key: ValueKey('reject-${job.id}'),
                    onPressed: () => _review(job, 'rejected'),
                    icon: const Icon(Icons.close),
                    label: const Text('Reject'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Job Approval'),
        actions: [
          IconButton(
            key: const ValueKey('refresh-job-review'),
            onPressed: _loading ? null : _loadJobs,
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 42),
                    const SizedBox(height: 12),
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _loadJobs,
                      icon: const Icon(Icons.refresh),
                      label: const Text('ပြန်ကြိုးစားရန်'),
                    ),
                  ],
                ),
              ),
            )
          : _jobs.isEmpty
          ? RefreshIndicator(
              onRefresh: _loadJobs,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 150),
                  Icon(Icons.task_alt, size: 52, color: Colors.green),
                  SizedBox(height: 12),
                  Center(child: Text('စစ်ဆေးရန် Job မရှိသေးပါ။')),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _loadJobs,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(12),
                itemCount: _jobs.length,
                itemBuilder: (context, index) {
                  return _buildJobCard(_jobs[index]);
                },
              ),
            ),
    );
  }
}
