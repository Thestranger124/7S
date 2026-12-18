import 'package:material_ui/material_ui.dart';

import '../services/company_service.dart';
import '../services/owner_company_review_service.dart';

class OwnerCompanyReviewPage extends StatefulWidget {
  const OwnerCompanyReviewPage({super.key, this.repository});

  final OwnerCompanyReviewRepository? repository;

  @override
  State<OwnerCompanyReviewPage> createState() =>
      _OwnerCompanyReviewPageState();
}

class _OwnerCompanyReviewPageState extends State<OwnerCompanyReviewPage> {
  late final OwnerCompanyReviewRepository _repository;
  List<Company> _companies = [];
  final Set<String> _processing = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repository =
        widget.repository ?? OwnerCompanyReviewService.instance;
    _loadCompanies();
  }

  Future<void> _loadCompanies() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _repository.listPending();
      if (!mounted) return;
      setState(() {
        _companies = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is OwnerCompanyReviewException
            ? error.message
            : 'ကုမ္ပဏီစာရင်းရယူရာတွင် အမှားဖြစ်ပွားခဲ့ပါသည်။';
        _loading = false;
      });
    }
  }

  Future<bool> _confirmApproval(Company company) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Company Approval အတည်ပြုရန်'),
            content: Text(
              '"${company.name}" ကို Approve လုပ်မှာ သေချာပါသလား။',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('မလုပ်တော့ပါ'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Approve'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<String?> _askRejectionReason() async {
    String reason = '';
    String? validationError;

    return showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          scrollable: true,
          title: const Text('Reject အကြောင်းပြချက်'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Employer ကို ပြသမည့် အကြောင်းပြချက်ကို ရေးပါ။'),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('company-rejection-reason'),
                maxLines: 4,
                maxLength: 2000,
                onChanged: (value) => reason = value,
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
                if (reason.trim().length < 3) {
                  setDialogState(() {
                    validationError = 'အနည်းဆုံး ၃ လုံး ရေးပေးပါ။';
                  });
                  return;
                }
                Navigator.pop(dialogContext, reason.trim());
              },
              child: const Text('Reject'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _review(Company company, String status) async {
    if (_processing.contains(company.id)) return;

    if (status == 'approved') {
      final confirmed = await _confirmApproval(company);
      if (!confirmed || !mounted) return;
    }

    String? reason;
    if (status == 'rejected') {
      reason = await _askRejectionReason();
      if (reason == null || !mounted) return;
    }

    setState(() => _processing.add(company.id));
    try {
      await _repository.review(
        company.id,
        status,
        rejectionReason: reason,
      );
      if (!mounted) return;

      setState(() {
        _companies.removeWhere((item) => item.id == company.id);
        _processing.remove(company.id);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'approved'
                ? 'ကုမ္ပဏီကို Approve လုပ်ပြီးပါပြီ။'
                : 'ကုမ္ပဏီကို Reject လုပ်ပြီးပါပြီ။',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _processing.remove(company.id));
      final message = error is OwnerCompanyReviewException
          ? error.message
          : 'လုပ်ဆောင်မှု မအောင်မြင်ပါ။ ပြန်ကြိုးစားပါ။';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  Widget _companyCard(Company company) {
    final processing = _processing.contains(company.id);
    return Card(
      key: ValueKey('review-company-${company.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              company.name,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            Text('လုပ်ငန်းအမျိုးအစား - ${company.businessType}'),
            Text('လိပ်စာ - ${company.address}'),
            if (company.phone?.isNotEmpty == true)
              Text('ဖုန်း - ${company.phone}'),
            if (company.contactEmail?.isNotEmpty == true)
              Text('Email - ${company.contactEmail}'),
            if (company.description?.trim().isNotEmpty == true) ...[
              const SizedBox(height: 8),
              Text(company.description!),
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
                    key: ValueKey('approve-company-${company.id}'),
                    onPressed: () => _review(company, 'approved'),
                    icon: const Icon(Icons.check),
                    label: const Text('Approve'),
                  ),
                  OutlinedButton.icon(
                    key: ValueKey('reject-company-${company.id}'),
                    onPressed: () => _review(company, 'rejected'),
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
        title: const Text('Company Review'),
        actions: [
          IconButton(
            key: const ValueKey('refresh-company-review'),
            onPressed: _loading ? null : _loadCompanies,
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
                          onPressed: _loadCompanies,
                          icon: const Icon(Icons.refresh),
                          label: const Text('ပြန်ကြိုးစားရန်'),
                        ),
                      ],
                    ),
                  ),
                )
              : _companies.isEmpty
                  ? RefreshIndicator(
                      onRefresh: _loadCompanies,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 150),
                          Icon(Icons.business_center_outlined, size: 52),
                          SizedBox(height: 12),
                          Center(child: Text('စစ်ဆေးရန် ကုမ္ပဏီမရှိသေးပါ။')),
                        ],
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadCompanies,
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(12),
                        itemCount: _companies.length,
                        itemBuilder: (context, index) =>
                            _companyCard(_companies[index]),
                      ),
                    ),
    );
  }
}
