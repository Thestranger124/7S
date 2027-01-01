import 'package:material_ui/material_ui.dart';

import 'package:maplibre/maplibre.dart';

import '../services/location_service.dart';
import 'job_location_picker_page.dart';

import '../services/company_service.dart';
import '../services/employer_job_service.dart';

class EmployerJobManagementPage extends StatefulWidget {
  const EmployerJobManagementPage({
    super.key,
    this.jobService,
    this.companyService,
  });

  final EmployerJobRepository? jobService;
  final EmployerCompanyRepository? companyService;

  @override
  State<EmployerJobManagementPage> createState() =>
      _EmployerJobManagementPageState();
}

class _EmployerJobManagementPageState extends State<EmployerJobManagementPage> {
  late final EmployerJobRepository _jobs;
  late final EmployerCompanyRepository _companies;

  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _location = TextEditingController();
  final _employmentType = TextEditingController();
  final _requirements = TextEditingController();
  final _salaryMin = TextEditingController();
  final _salaryMax = TextEditingController();

  double? _latitude;
  double? _longitude;
  bool _clearCoordinates = false;
  bool _gettingLocation = false;

  List<EmployerJob> _jobList = [];
  List<Company> _companyList = [];
  String? _companyId;
  String _currency = 'MMK';
  String? _editingId;
  bool _loading = true;
  bool _saving = false;
  bool _showForm = false;
  String? _error;

  List<Company> get _approvedCompanies =>
      _companyList.where((c) => c.status == 'approved').toList();

  @override
  void initState() {
    super.initState();
    _jobs = widget.jobService ?? EmployerJobService.instance;
    _companies = widget.companyService ?? CompanyService.instance;
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _location.dispose();
    _employmentType.dispose();
    _requirements.dispose();
    _salaryMin.dispose();
    _salaryMax.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        _jobs.listMine(),
        _companies.listMine(),
      ]);

      if (!mounted) return;
      setState(() {
        _jobList = results[0] as List<EmployerJob>;
        _companyList = results[1] as List<Company>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _clearForm() {
    _title.clear();
    _description.clear();
    _location.clear();
    _employmentType.clear();
    _requirements.clear();
    _salaryMin.clear();
    _salaryMax.clear();
    _latitude = null;
    _longitude = null;
    _clearCoordinates = false;
    _editingId = null;
    _currency = 'MMK';
    _companyId = _approvedCompanies.isEmpty
        ? null
        : _approvedCompanies.first.id;
  }

  void _startCreate() {
    _clearForm();
    setState(() => _showForm = true);
  }

  void _startEdit(EmployerJob job) {
    _title.text = job.title;
    _description.text = job.description;
    _location.text = job.location;
    _latitude = job.latitude;
    _longitude = job.longitude;
    _clearCoordinates = false;
    _employmentType.text = job.employmentType;
    _requirements.text = job.requirements ?? '';
    _salaryMin.text = job.salaryMin?.toString() ?? '';
    _salaryMax.text = job.salaryMax?.toString() ?? '';
    _editingId = job.id;
    _currency = job.salaryCurrency;
    setState(() => _showForm = true);
  }

  Future<void> _openLocationRecoverySettings(
    LocationRecoveryAction action,
  ) async {
    try {
      final opened = await LocationService.instance.openRecoverySettings(
        action,
      );
      if (mounted && !opened) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Settings ဖွင့်မရပါ။ ဖုန်း Settings မှ ကိုယ်တိုင်ဖွင့်ပါ။',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Settings ဖွင့်မရပါ။ ဖုန်း Settings မှ ကိုယ်တိုင်ဖွင့်ပါ။',
            ),
          ),
        );
      }
    }
  }

  Future<void> _useCurrentLocation() async {
    if (_gettingLocation) return;

    setState(() => _gettingLocation = true);
    try {
      final coordinates = await LocationService.instance
          .getCurrentCoordinates();

      if (!mounted) return;

      setState(() {
        _latitude = coordinates.latitude;
        _longitude = coordinates.longitude;
        _clearCoordinates = false;
      });

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('GPS တည်နေရာ ရရှိပါပြီ။')));
    } on LocationServiceException catch (e) {
      if (!mounted) return;
      final action = e.recoveryAction;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          action: action == null
              ? null
              : SnackBarAction(
                  label: 'Settings',
                  onPressed: () => _openLocationRecoverySettings(action),
                ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('GPS တည်နေရာ ရယူ၍မရပါ။ ပြန်ကြိုးစားပါ။')),
      );
    } finally {
      if (mounted) {
        setState(() => _gettingLocation = false);
      }
    }
  }

  void _removeCoordinates() {
    setState(() {
      _latitude = null;
      _longitude = null;
      _clearCoordinates = true;
    });
  }

  Future<void> _chooseMapLocation() async {
    final selected = await Navigator.of(context).push<Geographic>(
      MaterialPageRoute(
        builder: (_) => JobLocationPickerPage(
          initialLatitude: _latitude,
          initialLongitude: _longitude,
        ),
      ),
    );

    if (!mounted || selected == null) return;

    setState(() {
      _latitude = selected.lat;
      _longitude = selected.lon;
      _clearCoordinates = false;
    });
  }

  num? _parseSalary(String value) {
    final cleaned = value.trim().replaceAll(',', '');
    if (cleaned.isEmpty) return null;
    return num.tryParse(cleaned);
  }

  String? _validateSalary(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    if (_parseSalary(value) == null || _parseSalary(value)! < 0) {
      return 'Enter a valid non-negative amount';
    }
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final min = _parseSalary(_salaryMin.text);
    final max = _parseSalary(_salaryMax.text);

    if (min != null && max != null && max < min) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Maximum salary must be at least the minimum salary.'),
        ),
      );
      return;
    }

    if (_editingId == null && _companyId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select an approved company first.')),
      );
      return;
    }

    setState(() => _saving = true);

    try {
      if (_editingId == null) {
        await _jobs.create(
          EmployerJobCreateInput(
            companyId: _companyId!,
            title: _title.text,
            description: _description.text,
            location: _location.text,
            employmentType: _employmentType.text,
            requirements: _requirements.text,
            salaryMin: min,
            salaryMax: max,
            salaryCurrency: _currency,
            latitude: _latitude,
            longitude: _longitude,
          ),
        );
      } else {
        await _jobs.update(
          _editingId!,
          EmployerJobUpdateInput(
            title: _title.text,
            description: _description.text,
            location: _location.text,
            employmentType: _employmentType.text,
            requirements: _requirements.text,
            salaryMin: min,
            salaryMax: max,
            salaryCurrency: _currency,
            latitude: _latitude,
            longitude: _longitude,
            clearCoordinates: _clearCoordinates,
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        _saving = false;
        _showForm = false;
      });
      _clearForm();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Job saved. It may require Owner approval.'),
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save job: $e')));
    }
  }

  Future<void> _toggleActive(EmployerJob job, bool value) async {
    try {
      await _jobs.update(job.id, EmployerJobUpdateInput(isActive: value));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(value ? 'Job activated.' : 'Job deactivated.')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not update job: $e')));
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'approved':
        return 'Approved / အတည်ပြုပြီး';
      case 'rejected':
        return 'Rejected / ပယ်ချထား';
      default:
        return 'Pending Owner Review / စစ်ဆေးဆဲ';
    }
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    required String keyName,
    int maxLines = 1,
    String? Function(String?)? validator,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        key: ValueKey(keyName),
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        validator: validator,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          alignLabelWithHint: maxLines > 1,
        ),
      ),
    );
  }

  Widget _buildForm() {
    final editing = _editingId != null;

    return Card(
      key: const ValueKey('employer-job-form'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                editing
                    ? 'Edit Job / အလုပ်ပြင်ဆင်ရန်'
                    : 'Create Job / အလုပ်အသစ်တင်ရန်',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              if (!editing)
                DropdownButtonFormField<String>(
                  key: const ValueKey('job-company'),
                  initialValue: _companyId,
                  decoration: const InputDecoration(
                    labelText: 'Approved Company',
                    border: OutlineInputBorder(),
                  ),
                  items: _approvedCompanies
                      .map(
                        (company) => DropdownMenuItem(
                          value: company.id,
                          child: Text(company.name),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _companyId = value),
                  validator: (value) =>
                      value == null ? 'Select a company' : null,
                ),
              if (!editing) const SizedBox(height: 14),
              _field(
                'Job title',
                _title,
                keyName: 'job-title',
                validator: (v) => v == null || v.trim().length < 3
                    ? 'Enter at least 3 characters'
                    : null,
              ),
              _field(
                'Description',
                _description,
                keyName: 'job-description',
                maxLines: 4,
                validator: (v) => v == null || v.trim().length < 20
                    ? 'Enter at least 20 characters'
                    : null,
              ),
              _field(
                'Location',
                _location,
                keyName: 'job-location',
                validator: (v) => v == null || v.trim().length < 2
                    ? 'Enter a location'
                    : null,
              ),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                key: const ValueKey('job-choose-map-location'),
                onPressed: _chooseMapLocation,
                icon: const Icon(Icons.map_outlined),
                label: const Text('Choose location on map'),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                key: const ValueKey('job-use-current-location'),
                onPressed: _gettingLocation ? null : _useCurrentLocation,
                icon: _gettingLocation
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location),
                label: Text(
                  _gettingLocation
                      ? 'Getting GPS location...'
                      : 'Use current GPS location',
                ),
              ),
              if (_latitude != null && _longitude != null) ...[
                const SizedBox(height: 8),
                Text(
                  'GPS: ${_latitude!.toStringAsFixed(6)}, '
                  '${_longitude!.toStringAsFixed(6)}',
                  key: const ValueKey('job-gps-coordinates'),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const ValueKey('job-clear-gps-location'),
                    onPressed: _removeCoordinates,
                    icon: const Icon(Icons.location_off),
                    label: const Text('Remove GPS location'),
                  ),
                ),
              ] else
                const Text(
                  'GPS မသုံးလိုပါက အပေါ်ရှိ Location နေရာတွင် '
                  'ကိုယ်တိုင်ဖြည့်နိုင်ပါသည်။',
                ),
              const SizedBox(height: 14),
              _field(
                'Employment type',
                _employmentType,
                keyName: 'job-employment-type',
                validator: (v) => v == null || v.trim().length < 2
                    ? 'Enter employment type'
                    : null,
              ),
              _field(
                'Requirements (optional)',
                _requirements,
                keyName: 'job-requirements',
                maxLines: 3,
              ),
              Row(
                children: [
                  Expanded(
                    child: _field(
                      'Minimum salary',
                      _salaryMin,
                      keyName: 'job-salary-min',
                      keyboardType: TextInputType.number,
                      validator: _validateSalary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _field(
                      'Maximum salary',
                      _salaryMax,
                      keyName: 'job-salary-max',
                      keyboardType: TextInputType.number,
                      validator: _validateSalary,
                    ),
                  ),
                ],
              ),
              DropdownButtonFormField<String>(
                key: const ValueKey('job-currency'),
                initialValue: _currency,
                decoration: const InputDecoration(
                  labelText: 'Salary currency',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'MMK', child: Text('MMK')),
                  DropdownMenuItem(value: 'USD', child: Text('USD')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _currency = value);
                },
              ),
              const SizedBox(height: 16),
              if (editing)
                const Text(
                  'Editing job content will send it back for Owner approval.',
                ),
              const SizedBox(height: 10),
              FilledButton(
                key: const ValueKey('job-save'),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const CircularProgressIndicator()
                    : Text(editing ? 'Save Changes' : 'Submit Job'),
              ),
              TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                        _showForm = false;
                        _clearForm();
                      }),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _jobCard(EmployerJob job) {
    return Card(
      key: ValueKey('employer-job-${job.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              job.title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 5),
            Text('${job.location} • ${job.employmentType}'),
            const SizedBox(height: 5),
            Text(_statusLabel(job.status)),
            if (job.rejectionReason != null &&
                job.rejectionReason!.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Reason: ${job.rejectionReason}',
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            SwitchListTile(
              key: ValueKey('job-active-${job.id}'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Active'),
              value: job.isActive,
              onChanged: (value) => _toggleActive(job, value),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                key: ValueKey('job-edit-${job.id}'),
                onPressed: () => _startEdit(job),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit'),
              ),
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
        title: const Text('Job Management / အလုပ်စီမံခန့်ခွဲမှု'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_error != null) ...[
                    Text(
                      _error!,
                      key: const ValueKey('job-load-error'),
                      style: const TextStyle(color: Colors.red),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: _load,
                      child: const Text('Retry'),
                    ),
                  ],
                  if (_showForm) _buildForm(),
                  if (!_showForm)
                    FilledButton.icon(
                      key: const ValueKey('job-create'),
                      onPressed: _approvedCompanies.isEmpty
                          ? null
                          : _startCreate,
                      icon: const Icon(Icons.add),
                      label: const Text('Create Job / အလုပ်အသစ်တင်ရန်'),
                    ),
                  if (_approvedCompanies.isEmpty && !_showForm)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'You need an Owner-approved company before posting a job. '
                        'Please complete Company Management first.',
                        key: ValueKey('job-no-approved-company'),
                      ),
                    ),
                  const SizedBox(height: 16),
                  const Text(
                    'My Jobs / ကျွန်ုပ်၏ အလုပ်ကြော်ငြာများ',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  if (_jobList.isEmpty)
                    const Text('No jobs posted yet.')
                  else
                    ..._jobList.map(_jobCard),
                ],
              ),
            ),
    );
  }
}
