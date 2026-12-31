import 'package:material_ui/material_ui.dart';

import 'services/auth_service.dart';
import 'pages/password_recovery_screen.dart';
import 'services/media_service.dart';
import 'services/job_service.dart';
import 'services/location_service.dart';

import 'package:url_launcher/url_launcher.dart';

import 'services/company_service.dart';
import 'services/application_service.dart';
import 'services/employer_job_service.dart';
import 'pages/job_review_page.dart';
import 'pages/owner_company_review_page.dart';
import 'services/owner_company_review_service.dart';
import 'services/job_review_service.dart';
import 'services/permission_service.dart';
import 'pages/application_pages.dart';
import 'pages/employer_job_management_page.dart';
import 'pages/smart_job_radar_page.dart';

import 'package:file_picker/file_picker.dart';

const gold = Color(0xFFD6A63C);
const brown = Color(0xFF49331F);
const cream = Color(0xFFFAF7F0);
const ink = Color(0xFF28231D);

Widget _mediaThumbnail(MediaAsset asset) {
  if (asset.mimeType == 'application/pdf') {
    return const Icon(Icons.picture_as_pdf, color: brown);
  }
  if (asset.mimeType == 'video/mp4') {
    return const Icon(Icons.video_library_outlined, color: brown);
  }
  return FutureBuilder<Uri>(
    future: MediaService.instance.previewUrl(asset.id),
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const SizedBox.square(
          dimension: 44,
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        );
      }
      if (snapshot.hasError || !snapshot.hasData) {
        return Tooltip(
          message: snapshot.hasError
              ? 'Preview failed: ${snapshot.error}'
              : 'Preview URL is unavailable',
          child: const Icon(Icons.broken_image_outlined, color: brown),
        );
      }
      return ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Image.network(
          snapshot.data.toString(),
          width: 48,
          height: 48,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) =>
              const Icon(Icons.broken_image_outlined, color: brown),
        ),
      );
    },
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SevenStarsApp());
}

class SevenStarsApp extends StatelessWidget {
  const SevenStarsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '7*Stars',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: cream,
        colorScheme: ColorScheme.fromSeed(
          seedColor: gold,
          primary: brown,
          secondary: gold,
          surface: Colors.white,
        ),
        fontFamily: 'Roboto',
        appBarTheme: const AppBarTheme(
          backgroundColor: cream,
          foregroundColor: brown,
          elevation: 0,
        ),
      ),
      navigatorObservers: [sevenStarsRouteObserver],
      home: const AppGate(),
    );
  }
}

class Brand extends StatelessWidget {
  const Brand({super.key, this.small = false});

  final bool small;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.auto_awesome, color: gold, size: small ? 25 : 38),
        const SizedBox(width: 8),
        Text(
          '7*Stars',
          style: TextStyle(
            color: brown,
            fontSize: small ? 23 : 32,
            fontWeight: FontWeight.w900,
            letterSpacing: 1,
          ),
        ),
      ],
    );
  }
}

class AppGate extends StatefulWidget {
  const AppGate({
    super.key,
    this.authService,
    this.jobService,
    this.companyService,
    this.applicationService,
  });

  final AuthGateway? authService;
  final JobRepository? jobService;
  final CompanyRepository? companyService;
  final ApplicationRepository? applicationService;

  @override
  State<AppGate> createState() => _AppGateState();
}

class _AppGateState extends State<AppGate> {
  late Future<AuthUser?> session;

  AuthGateway get _authService => widget.authService ?? AuthService.instance;

  @override
  void initState() {
    super.initState();
    session = _restore();
  }

  Future<AuthUser?> _restore() {
    return _authService.readToken().then((token) {
      if (token == null || token.isEmpty) return null;
      return _authService.restoreSession();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AuthUser?>(
      future: session,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator(color: gold)),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.wifi_off, size: 48, color: gold),
                    const SizedBox(height: 16),
                    const Text(
                      'Server ကို ချိတ်ဆက်၍ မရသေးပါ။',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () {
                        setState(() {
                          session = _restore();
                        });
                      },
                      child: const Text('ပြန်စစ်မည်'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pushReplacement(
                        MaterialPageRoute(builder: (_) => _guestHome()),
                      ),
                      child: const Text('Guest Mode ဖြင့် ဆက်လက်ကြည့်ရန်'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        if (snapshot.hasData) {
          return HomeShell(
            user: snapshot.data!,
            authService: widget.authService,
            jobService: widget.jobService,
            applicationService: widget.applicationService,
          );
        }

        return _guestHome();
      },
    );
  }

  Widget _guestHome() => GuestHomeShell(
    authService: widget.authService,
    jobService: widget.jobService,
    companyService: widget.companyService,
  );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.authService, this.recoveryService});

  final AuthGateway? authService;
  final PasswordRecoveryGateway? recoveryService;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  PasswordRecoveryGateway get _recoveryService =>
      widget.recoveryService ?? AuthService.instance;
  final email = TextEditingController();
  final fullName = TextEditingController();
  final password = TextEditingController();
  final confirmPassword = TextEditingController();

  bool isRegister = false;
  bool employerRegistration = false;
  bool obscure = true;
  bool loading = false;

  AuthGateway get _authService => widget.authService ?? AuthService.instance;

  @override
  void dispose() {
    email.dispose();
    fullName.dispose();
    password.dispose();
    confirmPassword.dispose();
    super.dispose();
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> enterApp() async {
    if (loading) return;

    final normalizedEmail = email.text.trim();
    final normalizedIdentifier = email.text.trim();
    final normalizedName = fullName.text.trim();

    if (!isRegister && normalizedIdentifier.isEmpty) {
      showMessage(
        'Enter your email or phone number. / Email သို့မဟုတ် ဖုန်းနံပါတ် ထည့်ပါ။',
      );
      return;
    }

    if (isRegister &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(normalizedEmail)) {
      showMessage('Enter a valid email address. / မှန်ကန်သော Email ထည့်ပါ။');
      return;
    }

    if (password.text.isEmpty) {
      showMessage('Enter your password. / Password ဖြည့်ပါ။');
      return;
    }

    if (isRegister &&
        (normalizedName.length < 2 || normalizedName.length > 150)) {
      showMessage(
        'Name must be 2–150 characters. / အမည်ကို စာလုံး ၂ မှ ၁၅၀ အတွင်း ထည့်ပါ။',
      );
      return;
    }

    if (isRegister &&
        (password.text.length < 12 || password.text.length > 128)) {
      showMessage(
        'Password must be 12–128 characters. / Password ကို စာလုံး ၁၂ မှ ၁၂၈ အတွင်း ထည့်ပါ။',
      );
      return;
    }

    if (isRegister && password.text != confirmPassword.text) {
      showMessage('Passwords do not match. / Password နှစ်ခု မတူပါ။');
      return;
    }

    setState(() => loading = true);

    try {
      if (isRegister) {
        if (employerRegistration) {
          final result = await _authService.registerEmployer(
            fullName: normalizedName,
            email: normalizedEmail,
            password: password.text,
          );

          if (!mounted) return;
          if (result.user.role.toLowerCase() != 'employer') {
            throw const AuthException(
              'Employer role could not be verified. Please sign in or contact support. / Employer အခန်းကဏ္ဍကို အတည်ပြု၍မရပါ။ ပြန်ဝင်ပါ သို့မဟုတ် အကူအညီကို ဆက်သွယ်ပါ။',
            );
          }
          if (result.authenticated) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => HomeShell(user: result.user)),
            );
          } else {
            setState(() => isRegister = false);
            showMessage(
              'Employer account created. Please sign in to continue. / Employer အကောင့်ဖွင့်ပြီးပါပြီ။ ဆက်လက်ရန် Login ဝင်ပါ။',
            );
          }
        } else {
          await _authService.register(
            fullName: normalizedName,
            email: normalizedEmail,
            password: password.text,
          );

          if (!mounted) return;

          setState(() => isRegister = false);
          showMessage(
            'Account created. Please sign in. / အကောင့်ဖွင့်ပြီးပါပြီ။ Login ဝင်ပါ။',
          );
        }
      } else {
        final user = await _authService.login(
          identifier: normalizedIdentifier,
          password: password.text,
        );

        if (!mounted) return;

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => HomeShell(user: user)),
        );
      }
    } on AuthException catch (e) {
      if (mounted) showMessage(e.message);
    } catch (_) {
      if (mounted) {
        showMessage(
          'Something went wrong. Please try again. / တစ်ခုခု မှားယွင်းနေပါသည်။ ပြန်ကြိုးစားပါ။',
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(25),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 24),
                const Center(child: Brand()),
                const SizedBox(height: 12),
                const Text(
                  'အလုပ်အကိုင် အခွင့်အလမ်းများကို\nတစ်နေရာတည်းမှာ ရှာဖွေလိုက်ပါ',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: brown,
                    fontSize: 19,
                    height: 1.6,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 32),
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: brown.withValues(alpha: 0.07),
                        blurRadius: 20,
                        offset: const Offset(0, 7),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        isRegister
                            ? 'အကောင့်အသစ်ဖွင့်ရန်'
                            : 'ပြန်လည်ဝင်ရောက်ရန်',
                        style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                          color: brown,
                        ),
                      ),
                      const SizedBox(height: 22),
                      if (isRegister) ...[
                        const Text(
                          'Account type / အကောင့်အမျိုးအစား',
                          style: TextStyle(
                            color: brown,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 10,
                          children: [
                            ChoiceChip(
                              key: const ValueKey('register-worker'),
                              label: const Text('Worker / အလုပ်သမား'),
                              selected: !employerRegistration,
                              onSelected: loading
                                  ? null
                                  : (_) => setState(
                                      () => employerRegistration = false,
                                    ),
                              selectedColor: gold.withValues(alpha: 0.28),
                            ),
                            ChoiceChip(
                              key: const ValueKey('register-employer'),
                              label: const Text('Employer / အလုပ်ရှင်'),
                              selected: employerRegistration,
                              onSelected: loading
                                  ? null
                                  : (_) => setState(
                                      () => employerRegistration = true,
                                    ),
                              selectedColor: gold.withValues(alpha: 0.28),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (isRegister && employerRegistration) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: gold.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'Create your Employer account first. Add genuine company details later in Company Management. / Employer အကောင့်ကို ဦးစွာဖွင့်ပါ။ ကုမ္ပဏီအချက်အလက်အစစ်များကို နောက်မှ Company Management တွင် ထည့်ပါ။',
                            style: TextStyle(color: brown),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (isRegister) ...[
                        TextField(
                          key: const ValueKey('register-full-name'),
                          controller: fullName,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Full name / အမည်အပြည့်အစုံ',
                            prefixIcon: Icon(Icons.person_outline),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 15),
                      ],
                      TextField(
                        key: const ValueKey('register-email'),
                        controller: email,
                        keyboardType: isRegister
                            ? TextInputType.emailAddress
                            : TextInputType.text,
                        autocorrect: false,
                        decoration: InputDecoration(
                          labelText: isRegister ? 'Email' : 'Email or Phone Number / Email သို့မဟုတ် ဖုန်းနံပါတ်',
                          prefixIcon: Icon(
                            isRegister
                                ? Icons.email_outlined
                                : Icons.person_outline,
                          ),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 15),
                      TextField(
                        key: const ValueKey('register-password'),
                        controller: password,
                        obscureText: obscure,
                        decoration: InputDecoration(
                          labelText: 'Password / စကားဝှက်',
                          helperText: isRegister
                              ? '12–128 characters / စာလုံး ၁၂–၁၂၈ လုံး'
                              : null,
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => obscure = !obscure),
                            icon: Icon(
                              obscure ? Icons.visibility : Icons.visibility_off,
                            ),
                          ),
                          border: const OutlineInputBorder(),
                        ),
                      ),
                      if (isRegister) ...[
                        const SizedBox(height: 15),
                        TextField(
                          key: const ValueKey('register-confirm-password'),
                          controller: confirmPassword,
                          obscureText: obscure,
                          decoration: const InputDecoration(
                            labelText: 'Confirm password / စကားဝှက်အတည်ပြုရန်',
                            prefixIcon: Icon(Icons.lock_outline),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      const SizedBox(height: 22),
                      FilledButton(
                        key: const ValueKey('submit-auth'),
                        onPressed: loading ? null : enterApp,
                        style: FilledButton.styleFrom(
                          backgroundColor: brown,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: loading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                isRegister
                                    ? 'Create account / အကောင့်ဖွင့်မည်'
                                    : 'Login / ဝင်မည်',
                                style: const TextStyle(fontSize: 16),
                              ),
                      ),
                      if (!isRegister)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            key: const ValueKey('forgot-password'),
                            onPressed: loading
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => PasswordRecoveryScreen(
                                        recoveryService: _recoveryService,
                                        initialIdentifier: email.text.trim(),
                                      ),
                                    ),
                                  ),
                            child: const Text(
                              'Forgot Password? / စကားဝှက်မေ့နေပါသလား။',
                              style: TextStyle(color: brown),
                            ),
                          ),
                        ),
                      TextButton(
                        onPressed: loading
                            ? null
                            : () => setState(() => isRegister = !isRegister),
                        child: Text(
                          isRegister
                              ? 'အကောင့်ရှိပြီးသားလား။ Login ဝင်ရန်'
                              : 'အကောင့်မရှိသေးဘူးလား။ Register လုပ်ရန်',
                          style: const TextStyle(color: brown),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  '7*STARS • API CONNECTED',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.grey,
                    fontSize: 11,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void openLogin(BuildContext context, {AuthGateway? authService}) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => LoginScreen(authService: authService)),
  );
}

class GuestHomeShell extends StatefulWidget {
  const GuestHomeShell({
    super.key,
    this.authService,
    this.jobService,
    this.companyService,
  });

  final AuthGateway? authService;
  final JobRepository? jobService;
  final CompanyRepository? companyService;

  @override
  State<GuestHomeShell> createState() => _GuestHomeShellState();
}

class _GuestHomeShellState extends State<GuestHomeShell> {
  int selected = 0;

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      DashboardPage(jobService: widget.jobService),
      JobsPage(jobService: widget.jobService, isVisible: selected == 1),
      CompaniesPage(companyService: widget.companyService),
      GuestAccountPage(authService: widget.authService),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Brand(small: true),
        actions: [
          TextButton(
            onPressed: () =>
                openLogin(context, authService: widget.authService),
            child: const Text('Login'),
          ),
        ],
      ),
      body: IndexedStack(index: selected, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (value) => setState(() => selected = value),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'ပင်မ',
          ),
          NavigationDestination(
            icon: Icon(Icons.work_outline),
            selectedIcon: Icon(Icons.work),
            label: 'အလုပ်များ',
          ),
          NavigationDestination(
            icon: Icon(Icons.business_outlined),
            selectedIcon: Icon(Icons.business),
            label: 'ကုမ္ပဏီများ',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.login),
            label: 'Account/Login',
          ),
        ],
      ),
    );
  }
}

class GuestAccountPage extends StatelessWidget {
  const GuestAccountPage({super.key, this.authService});

  final AuthGateway? authService;

  @override
  Widget build(BuildContext context) => Center(
    child: FilledButton.icon(
      onPressed: () => openLogin(context, authService: authService),
      icon: const Icon(Icons.login),
      label: const Text('Login / Register'),
    ),
  );
}

class CompaniesPage extends StatefulWidget {
  const CompaniesPage({super.key, this.companyService});

  final CompanyRepository? companyService;

  @override
  State<CompaniesPage> createState() => _CompaniesPageState();
}

class _CompaniesPageState extends State<CompaniesPage> {
  late Future<List<Company>> _companies;
  @override
  void initState() {
    super.initState();
    _companies = (widget.companyService ?? CompanyService.instance).list();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Company>>(
    future: _companies,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator(color: gold));
      }
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('ကုမ္ပဏီများကို ရယူ၍မရပါ။'),
              TextButton(
                onPressed: () => setState(
                  () => _companies =
                      (widget.companyService ?? CompanyService.instance).list(),
                ),
                child: const Text('ပြန်ကြိုးစားမည်'),
              ),
            ],
          ),
        );
      }
      final companies = snapshot.data ?? [];
      if (companies.isEmpty) {
        return const Center(child: Text('ကုမ္ပဏီ မရှိသေးပါ။'));
      }
      return ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text(
            'ကုမ္ပဏီများ',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 14),
          ...companies.map(
            (company) => Card(
              color: Colors.white,
              child: ListTile(
                leading: company.logoUrl == null
                    ? const CircleAvatar(child: Icon(Icons.business))
                    : CircleAvatar(
                        backgroundImage: NetworkImage(company.logoUrl!),
                      ),
                title: Text(
                  company.name,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '${company.businessType} · ${company.address}${company.description == null ? '' : '\n${company.description}'}',
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class EmployerCompanyManagementPage extends StatefulWidget {
  const EmployerCompanyManagementPage({
    super.key,
    this.companyService,
    this.mediaLoader,
  });

  final EmployerCompanyRepository? companyService;
  final Future<List<MediaAsset>> Function()? mediaLoader;

  @override
  State<EmployerCompanyManagementPage> createState() =>
      _EmployerCompanyManagementPageState();
}

class _EmployerCompanyManagementPageState
    extends State<EmployerCompanyManagementPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _businessType = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _contactEmail = TextEditingController();
  final _description = TextEditingController();
  final _logoUrl = TextEditingController();

  List<Company> _companies = [];
  Company? _company;
  bool _loading = true;
  bool _saving = false;
  bool _loadUnauthorized = false;
  bool _saveUnauthorized = false;
  bool _mediaLoading = false;
  bool _mediaBusy = false;
  List<MediaAsset> _companyMedia = [];
  String? _mediaError;
  String? _loadError;
  String? _saveError;
  String? _successMessage;

  EmployerCompanyRepository get _service =>
      widget.companyService ?? CompanyService.instance;

  @override
  void initState() {
    super.initState();
    _loadCompanies();
  }

  @override
  void dispose() {
    _name.dispose();
    _businessType.dispose();
    _address.dispose();
    _phone.dispose();
    _contactEmail.dispose();
    _description.dispose();
    _logoUrl.dispose();
    super.dispose();
  }

  void _fillForm(Company company) {
    _name.text = company.name;
    _businessType.text = company.businessType;
    _address.text = company.address;
    _phone.text = company.phone ?? '';
    _contactEmail.text = company.contactEmail ?? '';
    _description.text = company.description ?? '';
    _logoUrl.text = company.logoUrl ?? '';
  }

  String _errorText(Object error) {
    if (error is CompanyServiceException) return error.message;
    return 'Could not load company information. Retry. / ကုမ္ပဏီအချက်အလက် မရပါ။ ပြန်ကြိုးစားပါ။';
  }

  Future<void> _loadCompanies({String? preferredId}) async {
    setState(() {
      _loading = true;
      _loadError = null;
      _loadUnauthorized = false;
    });
    try {
      final companies = await _service.listMine();
      if (!mounted) return;
      Company? selected;
      for (final company in companies) {
        if (company.id == preferredId) {
          selected = company;
          break;
        }
      }
      selected ??= companies.isEmpty ? null : companies.first;
      setState(() {
        _companies = companies;
        _company = selected;
        _loading = false;
      });
      if (selected != null) _fillForm(selected);
      await _loadCompanyMedia();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = _errorText(error);
        _loadUnauthorized =
            error is CompanyServiceException && error.isUnauthorized;
      });
    }
  }

  Future<void> _loadCompanyMedia() async {
    final company = _company;
    if (company == null) {
      if (mounted) setState(() => _companyMedia = []);
      return;
    }
    if (mounted) {
      setState(() {
        _mediaLoading = true;
        _mediaError = null;
      });
    }
    try {
      final loader = widget.mediaLoader ?? MediaService.instance.listMine;
      final items = await loader();
      if (!mounted) return;
      setState(() {
        _companyMedia = items
            .where(
              (item) =>
                  item.companyId == company.id &&
                  (item.purpose == 'company_logo' ||
                      item.purpose == 'company_gallery'),
            )
            .toList();
        _mediaLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _mediaError = error.toString();
        _mediaLoading = false;
      });
    }
  }

  Future<void> _uploadCompanyMedia(String purpose) async {
    final company = _company;
    if (company == null || _mediaBusy) return;
    final result = await FilePicker.pickFiles(type: FileType.image);
    if (result.isEmpty || !mounted) return;
    setState(() => _mediaBusy = true);
    try {
      await MediaService.instance.upload(
        file: result.single,
        purpose: purpose,
        companyId: company.id,
      );
      await _loadCompanyMedia();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Upload failed: $error')));
      }
    } finally {
      if (mounted) setState(() => _mediaBusy = false);
    }
  }

  Future<void> _deleteCompanyMedia(MediaAsset asset) async {
    try {
      await MediaService.instance.delete(asset.id);
      await _loadCompanyMedia();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Delete failed: $error')));
      }
    }
  }

  Widget _companyMediaTile(MediaAsset asset) => Card(
    child: ListTile(
      leading: _mediaThumbnail(asset),
      title: Text(asset.filename, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${asset.purpose == 'company_logo' ? 'Company Logo' : 'Gallery'} • ${asset.status}',
      ),
      trailing: IconButton(
        tooltip: 'Delete media',
        icon: const Icon(Icons.delete_outline, color: Colors.red),
        onPressed: () => _deleteCompanyMedia(asset),
      ),
    ),
  );

  String? _requiredText(String? value, {required int minimumLength}) {
    if ((value ?? '').trim().length < minimumLength) {
      return 'Please enter at least $minimumLength characters. / အနည်းဆုံး စာလုံး $minimumLength လုံး ထည့်ပါ။';
    }
    return null;
  }

  String? _emailError(String? value) {
    final email = (value ?? '').trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return 'Enter a valid contact email. / မှန်ကန်သော Email ထည့်ပါ။';
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;

    final existing = _company;
    setState(() {
      _saving = true;
      _saveError = null;
      _saveUnauthorized = false;
      _successMessage = null;
    });

    Company? saved;
    try {
      if (existing == null) {
        saved = await _service.createMine(
          CompanyCreateInput(
            name: _name.text.trim(),
            businessType: _businessType.text.trim(),
            address: _address.text.trim(),
            phone: _phone.text.trim(),
            contactEmail: _contactEmail.text.trim(),
            description: _description.text.trim(),
            logoUrl: _logoUrl.text.trim(),
          ),
        );
      } else {
        saved = await _service.updateMine(
          existing.id,
          CompanyUpdateInput(
            name: _name.text.trim(),
            businessType: _businessType.text.trim(),
            address: _address.text.trim(),
            phone: _phone.text.trim(),
            contactEmail: _contactEmail.text.trim(),
            description: _description.text.trim(),
            logoUrl: _logoUrl.text.trim(),
          ),
        );
      }

      final savedCompany = saved;
      if (!mounted) return;
      setState(() {
        _company = savedCompany;
        if (!_companies.any((item) => item.id == savedCompany.id)) {
          _companies = [..._companies, savedCompany];
        } else {
          _companies = [
            for (final item in _companies)
              if (item.id == savedCompany.id) savedCompany else item,
          ];
        }
        _successMessage = existing == null
            ? 'Company registered. Waiting for Owner approval. / ကုမ္ပဏီမှတ်ပုံတင်ပြီးပါပြီ။ Owner အတည်ပြုချက်ကို စောင့်ဆိုင်းနေပါသည်။'
            : 'Saved. The updated company will be public after Owner approval. / သိမ်းပြီးပါပြီ။ Owner အတည်ပြုပြီးမှ အများပြည်သူ မြင်ရပါမည်။';
      });
      _fillForm(savedCompany);
      await _loadCompanyMedia();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (saved != null) {
          _company = saved;
          _successMessage = 'Saved. Refresh your company list later. / သိမ်းပြီးပါပြီ။ ကုမ္ပဏီစာရင်းကို နောက်မှ ပြန်စစ်ပါ။';
        }
        _saveError = _errorText(error);
        _saveUnauthorized =
            error is CompanyServiceException && error.isUnauthorized;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _statusCard(Company company) {
    final status = company.status?.toLowerCase();
    final (label, icon, color) = switch (status) {
      'pending' => (
        'Pending Owner Review · Waiting for Owner review / Owner စစ်ဆေးမှုကို စောင့်ဆိုင်းနေသည်',
        Icons.hourglass_top,
        const Color(0xFF8A641C),
      ),
      'approved' => (
        'Approved · Publicly visible / အများပြည်သူ မြင်နိုင်ရန် အတည်ပြုပြီး',
        Icons.verified_outlined,
        const Color(0xFF34744A),
      ),
      'rejected' => (
        'Rejected · Correction needed / ပယ်ချထားသည် · ပြင်ဆင်ရန်လိုသည်',
        Icons.info_outline,
        const Color(0xFF9D3434),
      ),
      _ => ('Status unavailable / အခြေအနေ မရရှိပါ', Icons.help_outline, brown),
    };

    return Container(
      key: const ValueKey('company-status-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        border: Border.all(color: color.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(color: color, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          if (status == 'rejected' &&
              (company.rejectionReason?.trim().isNotEmpty ?? false)) ...[
            const SizedBox(height: 8),
            Text(
              'Owner reason / Owner ၏ အကြောင်းပြချက်: ${company.rejectionReason}',
              style: const TextStyle(color: brown),
            ),
          ],
        ],
      ),
    );
  }

  Widget _loginAction() => OutlinedButton.icon(
    onPressed: () => openLogin(context),
    icon: const Icon(Icons.login),
    label: const Text('Sign in again / ပြန်လည်ဝင်ရောက်ရန်'),
  );

  Widget _loadErrorView() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_outlined, color: brown, size: 42),
          const SizedBox(height: 12),
          Text(_loadError ?? 'Could not load companies.'),
          const SizedBox(height: 12),
          if (_loadUnauthorized) _loginAction(),
          TextButton.icon(
            onPressed: _loading ? null : _loadCompanies,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry / ပြန်ကြိုးစားရန်'),
          ),
        ],
      ),
    ),
  );

  Widget _companySelector() {
    if (_companies.length <= 1) return const SizedBox.shrink();
    return DropdownButtonFormField<String>(
      key: const ValueKey('company-selector'),
      initialValue: _company?.id,
      decoration: const InputDecoration(
        labelText: 'Your company / သင့်ကုမ္ပဏီ',
        border: OutlineInputBorder(),
      ),
      items: _companies
          .map(
            (company) => DropdownMenuItem(
              value: company.id,
              child: Text(company.name, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: (id) {
        if (id == null) return;
        for (final company in _companies) {
          if (company.id == id) {
            setState(() {
              _company = company;
              _saveError = null;
              _successMessage = null;
            });
            _fillForm(company);
            _loadCompanyMedia();
            break;
          }
        }
      },
    );
  }

  AppBar _appBar() => AppBar(
    title: const Text('Company Management / ကုမ္ပဏီစီမံခန့်ခွဲမှု'),
    backgroundColor: Colors.white,
    foregroundColor: brown,
  );

  @override
  Widget build(BuildContext context) {
    if (_loading && _companies.isEmpty) {
      return Scaffold(
        appBar: _appBar(),
        body: const Center(child: CircularProgressIndicator(color: gold)),
      );
    }
    if (_loadError != null && _companies.isEmpty) {
      return Scaffold(appBar: _appBar(), body: _loadErrorView());
    }
    return Scaffold(
      appBar: _appBar(),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(
            'Company Management / ကုမ္ပဏီစီမံခန့်ခွဲမှု',
            style: const TextStyle(
              color: brown,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 14),
          _companySelector(),
          if (_companySelectorVisible) const SizedBox(height: 14),
          if (_company != null) _statusCard(_company!),
          if (_company != null) ...[
            const SizedBox(height: 16),
            const Text(
              'Company Media',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            OutlinedButton.icon(
              key: const ValueKey('company-logo-upload'),
              onPressed: _mediaBusy
                  ? null
                  : () => _uploadCompanyMedia('company_logo'),
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: const Text('Upload Company Logo'),
            ),
            OutlinedButton.icon(
              key: const ValueKey('company-gallery-upload'),
              onPressed: _mediaBusy
                  ? null
                  : () => _uploadCompanyMedia('company_gallery'),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Upload Gallery Image'),
            ),
            if (_mediaBusy) const LinearProgressIndicator(),
            if (_mediaLoading) const Text('Loading company media…'),
            if (_mediaError != null)
              Text(_mediaError!, style: const TextStyle(color: Colors.red)),
            if (!_mediaLoading && _companyMedia.isEmpty)
              const Text('No company media uploaded yet.'),
            ..._companyMedia.map(_companyMediaTile),
          ],
          if (_successMessage != null) ...[
            const SizedBox(height: 10),
            Text(
              _successMessage!,
              key: const ValueKey('company-save-success'),
              style: const TextStyle(color: Color(0xFF34744A)),
            ),
          ],
          if (_loadError != null || _saveError != null) ...[
            const SizedBox(height: 10),
            Text(
              _saveError ?? _loadError!,
              key: const ValueKey('company-save-error'),
              style: const TextStyle(color: Colors.red),
            ),
            if (_saveUnauthorized || _loadUnauthorized) _loginAction(),
            if (_loadError != null)
              TextButton.icon(
                onPressed: _loading
                    ? null
                    : () => _loadCompanies(preferredId: _company?.id),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry / ပြန်ကြိုးစားရန်'),
              ),
          ],
          const SizedBox(height: 16),
          Form(
            key: _formKey,
            child: Column(
              children: [
                TextFormField(
                  key: const ValueKey('company-name'),
                  controller: _name,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Company name / ကုမ္ပဏီအမည်',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => _requiredText(value, minimumLength: 2),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('company-business-type'),
                  controller: _businessType,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Business type / လုပ်ငန်းအမျိုးအစား',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => _requiredText(value, minimumLength: 2),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('company-address'),
                  controller: _address,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Address / လိပ်စာ',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => _requiredText(value, minimumLength: 5),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('company-phone'),
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Phone / ဖုန်းနံပါတ်',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => _requiredText(value, minimumLength: 6),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('company-contact-email'),
                  controller: _contactEmail,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Contact email / ဆက်သွယ်ရန် Email',
                    border: OutlineInputBorder(),
                  ),
                  validator: _emailError,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('company-description'),
                  controller: _description,
                  minLines: 3,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'Description / ကုမ္ပဏီအကြောင်း',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('company-logo-url'),
                  controller: _logoUrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Logo URL / လိုဂို URL',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('company-save'),
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(
                      _saving
                          ? 'Saving… / သိမ်းဆည်းနေသည်…'
                          : (_company == null
                                ? 'Register company / ကုမ္ပဏီမှတ်ပုံတင်ရန်'
                                : 'Save changes / ပြင်ဆင်ချက်များ သိမ်းရန်'),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: brown,
                      padding: const EdgeInsets.all(16),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_loading) const LinearProgressIndicator(color: gold),
        ],
      ),
    );
  }

  bool get _companySelectorVisible => _companies.length > 1;
}

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.user,
    this.authService,
    this.jobService,
    this.applicationService,
    this.employerJobService,
    this.permissionService,
    this.jobReviewService,
    this.ownerCompanyReviewService,
  });

  final AuthUser user;
  final AuthGateway? authService;
  final JobRepository? jobService;
  final ApplicationRepository? applicationService;
  final EmployerJobRepository? employerJobService;
  final PermissionRepository? permissionService;
  final JobReviewRepository? jobReviewService;
  final OwnerCompanyReviewRepository? ownerCompanyReviewService;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int selected = 0;
  late AuthUser _currentUser;
  bool _canApproveJobs = false;
  bool _permissionsLoading = false;

  bool get _isOwner => _currentUser.role.toLowerCase() == 'owner';

  bool get _needsPermissionCheck {
    final role = _currentUser.role.toLowerCase();
    return role == 'admin' || role == 'staff';
  }

  @override
  void initState() {
    super.initState();
    _currentUser = widget.user;

    if (_isOwner) {
      _canApproveJobs = true;
    } else if (_needsPermissionCheck) {
      _loadJobApprovalPermission();
    }
  }

  Future<void> _loadJobApprovalPermission() async {
    setState(() => _permissionsLoading = true);

    try {
      final permissions =
          await (widget.permissionService ?? PermissionService.instance)
              .loadMine();

      if (!mounted) return;

      final allowed =
          permissions.role.toLowerCase() == _currentUser.role.toLowerCase() &&
          permissions.canApproveJobs;

      setState(() {
        _canApproveJobs = allowed;
        _permissionsLoading = false;

        // Job Review is inserted at index 4, before Profile.
        if (allowed && selected >= 4) {
          selected++;
        }
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _canApproveJobs = false;
        _permissionsLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = _isOwner;
    final showJobReview = _canApproveJobs;

    final pages = <Widget>[
      DashboardPage(
        user: _currentUser,
        authService: widget.authService,
        jobService: widget.jobService,
        applicationService: widget.applicationService,
      ),
      JobsPage(
        user: _currentUser,
        authService: widget.authService,
        jobService: widget.jobService,
        applicationService: widget.applicationService,
        isVisible: selected == 1,
      ),
      const SavedPage(),
      const CompaniesPage(),
      if (isOwner)
        OwnerCompanyReviewPage(repository: widget.ownerCompanyReviewService),
      if (showJobReview) JobReviewPage(repository: widget.jobReviewService),
      if (isOwner) const OwnerMediaModerationPage(),
      ProfilePage(
        user: _currentUser,
        authService: widget.authService,
        onUserUpdated: (updated) {
          if (mounted) setState(() => _currentUser = updated);
        },
        applicationService: widget.applicationService,
        employerJobService: widget.employerJobService,
      ),
    ];

    final destinations = <NavigationDestination>[
      const NavigationDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home),
        label: 'ပင်မ',
      ),
      const NavigationDestination(
        icon: Icon(Icons.work_outline),
        selectedIcon: Icon(Icons.work),
        label: 'အလုပ်များ',
      ),
      const NavigationDestination(
        icon: Icon(Icons.bookmark_border),
        selectedIcon: Icon(Icons.bookmark),
        label: 'သိမ်းထား',
      ),
      const NavigationDestination(
        icon: Icon(Icons.business_outlined),
        selectedIcon: Icon(Icons.business),
        label: 'ကုမ္ပဏီများ',
      ),
      if (isOwner)
        const NavigationDestination(
          icon: Icon(Icons.business_center_outlined),
          selectedIcon: Icon(Icons.business_center),
          label: 'Company Review',
        ),
      if (showJobReview)
        const NavigationDestination(
          icon: Icon(Icons.fact_check_outlined),
          selectedIcon: Icon(Icons.fact_check),
          label: 'Job Review',
        ),
      if (isOwner)
        const NavigationDestination(
          icon: Icon(Icons.perm_media_outlined),
          selectedIcon: Icon(Icons.perm_media),
          label: 'Media Review',
        ),
      const NavigationDestination(
        icon: Icon(Icons.person_outline),
        selectedIcon: Icon(Icons.person),
        label: 'Profile',
      ),
    ];

    final safeSelected = selected.clamp(0, pages.length - 1);

    return Scaffold(
      appBar: AppBar(
        title: const Brand(small: true),
        actions: [
          if (_permissionsLoading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.notifications_none),
          ),
        ],
      ),
      body: IndexedStack(index: safeSelected, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: safeSelected,
        onDestinationSelected: (value) {
          setState(() => selected = value);
        },
        backgroundColor: Colors.white,
        indicatorColor: gold.withValues(alpha: 0.2),
        destinations: destinations,
      ),
    );
  }
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({
    super.key,
    this.jobService,
    this.user,
    this.authService,
    this.applicationService,
  });

  final JobRepository? jobService;
  final AuthUser? user;
  final AuthGateway? authService;
  final ApplicationRepository? applicationService;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      Text(
        'မင်္ဂလာပါ 👋',
        style: TextStyle(
          fontSize: 23,
          fontWeight: FontWeight.bold,
          color: brown,
        ),
      ),
      SizedBox(height: 8),
      Text('သင့်အနာဂတ်အလုပ်အကိုင် အခွင့်အလမ်းကို ရှာဖွေလိုက်ပါ'),
      SizedBox(height: 22),
      Text(
        'အကြံပြုထားသော အလုပ်များ',
        style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
      ),
      SizedBox(height: 12),
      JobFeed(
        showHeader: false,
        jobService: jobService,
        user: user,
        authService: authService,
        applicationService: applicationService,
      ),
    ],
  );
}

class CategoryChip extends StatelessWidget {
  const CategoryChip({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Chip(
      avatar: Icon(icon, size: 18, color: brown),
      label: Text(label),
      backgroundColor: Colors.white,
      side: BorderSide(color: gold.withValues(alpha: 0.35)),
      padding: const EdgeInsets.all(7),
    );
  }
}

class JobsPage extends StatelessWidget {
  const JobsPage({
    super.key,
    this.jobService,
    this.user,
    this.authService,
    this.applicationService,
    this.isVisible = true,
  });

  final JobRepository? jobService;
  final AuthUser? user;
  final AuthGateway? authService;
  final ApplicationRepository? applicationService;
  final bool isVisible;

  @override
  Widget build(BuildContext context) => SmartJobRadarPage(
    isVisible: isVisible,
    jobService: jobService,
    onJobSelected: (job) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => JobDetailsPage(
            jobId: job.id,
            jobService: jobService,
            authService: authService,
            user: user,
            applicationService: applicationService,
          ),
        ),
      );
    },
  );
}

class JobFeed extends StatefulWidget {
  const JobFeed({
    super.key,
    this.showHeader = true,
    this.jobService,
    this.user,
    this.authService,
    this.applicationService,
  });
  final bool showHeader;
  final JobRepository? jobService;
  final AuthUser? user;
  final AuthGateway? authService;
  final ApplicationRepository? applicationService;

  @override
  State<JobFeed> createState() => _JobFeedState();
}

class _JobFeedState extends State<JobFeed> {
  late Future<List<Job>> _jobs;
  bool _nearbyOnly = false;
  bool _searchingNearby = false;

  @override
  void initState() {
    super.initState();
    _jobs = (widget.jobService ?? JobService.instance).list();
  }

  void _retry() => setState(() {
    _nearbyOnly = false;
    _jobs = (widget.jobService ?? JobService.instance).list();
  });

  Widget _nearbyControls() {
    final repository = widget.jobService ?? JobService.instance;
    if (repository is! NearbyJobRepository) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            key: const ValueKey('jobs-nearby-search'),
            onPressed: _searchingNearby ? null : _searchNearby,
            icon: _searchingNearby
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location),
            label: Text(
              _searchingNearby
                  ? 'တည်နေရာ ရှာဖွေနေသည်...'
                  : 'အနီးအနားအလုပ်များ ရှာရန်',
            ),
          ),
          if (_nearbyOnly)
            TextButton.icon(
              key: const ValueKey('jobs-show-all'),
              onPressed: _showAllJobs,
              icon: const Icon(Icons.list),
              label: const Text('အလုပ်အားလုံး ပြရန်'),
            ),
        ],
      ),
    );
  }

  Future<void> _openLocationRecoverySettings(
    LocationRecoveryAction action,
  ) async {
    try {
      final opened =
          await LocationService.instance.openRecoverySettings(action);
      if (mounted && !opened) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Settings ဖွင့်မရပါ။ ဖုန်း Settings မှ ကိုယ်တိုင်ဖွင့်ပါ။'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Settings ဖွင့်မရပါ။ ဖုန်း Settings မှ ကိုယ်တိုင်ဖွင့်ပါ။'),
          ),
        );
      }
    }
  }

  Future<void> _searchNearby() async {
    final repository = widget.jobService ?? JobService.instance;
    if (repository is! NearbyJobRepository || _searchingNearby) return;

    setState(() => _searchingNearby = true);
    try {
      final coordinates =
          await LocationService.instance.getCurrentCoordinates();
      if (!mounted) return;

      final nearbyRepository = repository as NearbyJobRepository;
      final nearbyJobs = await nearbyRepository.listNearby(
        latitude: coordinates.latitude,
        longitude: coordinates.longitude,
        radiusKm: 25,
      );
      if (!mounted) return;

      setState(() {
        _nearbyOnly = true;
        _jobs = Future.value(nearbyJobs);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('အနီးအနားရှိ အလုပ် ${nearbyJobs.length} ခု တွေ့ရှိသည်။'),
        ),
      );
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
        const SnackBar(
          content: Text('အနီးအနားအလုပ် ရှာမရပါ။ GPS နှင့် အင်တာနက်ကို စစ်ဆေးပြီး ပြန်ကြိုးစားပါ။'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _searchingNearby = false);
      }
    }
  }

  void _showAllJobs() {
    setState(() {
      _nearbyOnly = false;
      _jobs = (widget.jobService ?? JobService.instance).list();
    });
  }

  String _salary(Job job) {
    if (job.salaryMin == null && job.salaryMax == null) return 'ညှိနှိုင်း';
    final low = job.salaryMin?.toStringAsFixed(0);
    final high = job.salaryMax?.toStringAsFixed(0);
    if (low != null && high != null) {
      return '$low - $high ${job.salaryCurrency}';
    }
    return '${low ?? high} ${job.salaryCurrency}';
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Job>>(
    future: _jobs,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.all(30),
          child: Center(child: CircularProgressIndicator(color: gold)),
        );
      }
      if (snapshot.hasError) {
        return Column(
          children: [
            const Text('အလုပ်များကို ရယူ၍မရပါ။'),
            TextButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh),
              label: const Text('ပြန်ကြိုးစားမည်'),
            ),
          ],
        );
      }
      final jobs = snapshot.data ?? [];
      if (jobs.isEmpty) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _nearbyControls(),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  _nearbyOnly
                      ? 'သတ်မှတ်ထားသော 25 km အတွင်း အလုပ်မရှိသေးပါ။'
                      : 'အလုပ်ကြော်ငြာ မရှိသေးပါ။',
                ),
              ),
            ),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.showHeader)
            const Padding(
              padding: EdgeInsets.only(bottom: 14),
              child: Text(
                'အလုပ်အကိုင်များ',
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
              ),
            ),
          _nearbyControls(),
          ...jobs.map(
            (job) => Card(
              color: Colors.white,
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0x2ED6A63C),
                  child: Icon(Icons.work_outline, color: brown),
                ),
                title: Text(
                  job.title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '${job.location} · ${job.employmentType}\n${_salary(job)}',
                ),
                isThreeLine: true,
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => JobDetailsPage(
                      jobId: job.id,
                      jobService: widget.jobService,
                      authService: widget.authService,
                      user: widget.user,
                      applicationService: widget.applicationService,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class JobDetailsPage extends StatefulWidget {
  const JobDetailsPage({
    super.key,
    required this.jobId,
    this.jobService,
    this.authService,
    this.user,
    this.applicationService,
    this.mediaLoader,
  });

  final String jobId;
  final JobRepository? jobService;
  final AuthGateway? authService;
  final AuthUser? user;
  final ApplicationRepository? applicationService;
  final Future<List<MediaAsset>> Function()? mediaLoader;

  @override
  State<JobDetailsPage> createState() => _JobDetailsPageState();
}

class _JobDetailsPageState extends State<JobDetailsPage> {
  late Future<Job> _job;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _job = (widget.jobService ?? JobService.instance).get(widget.jobId);
  }

  Future<void> _openMap(Job job) async {
    final latitude = job.latitude;
    final longitude = job.longitude;
    if (latitude == null || longitude == null) return;

    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&destination=$latitude,$longitude',
    );

    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Google Maps ကို ဖွင့်၍မရပါ။')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('မြေပုံဖွင့်၍မရပါ: $e')));
    }
  }

  Future<void> _apply(Job job) async {
    final user = widget.user;

    if (user == null) {
      openLogin(context, authService: widget.authService);
      return;
    }

    if (user.role.toLowerCase() != 'worker') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Worker account ဖြင့်သာ အလုပ်လျှောက်ထားနိုင်ပါသည်။'),
        ),
      );
      return;
    }

    if (_submitting) return;

    List<MediaAsset> resumes = [];
    try {
      final loader = widget.mediaLoader ?? MediaService.instance.listMine;
      final assets = await loader();
      resumes = assets
          .where(
            (asset) =>
                asset.purpose == 'resume' &&
                asset.mimeType.toLowerCase() == 'application/pdf' &&
                asset.status.toLowerCase() != 'deleted',
          )
          .toList();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'CV စာရင်းကို ရယူ၍မရပါ။ CV မပါဘဲလည်း လျှောက်ထားနိုင်ပါသည်။',
          ),
        ),
      );
    }

    if (!mounted) return;

    String coverLetter = '';
    String selectedResumeId = '';

    final form = await showDialog<Map<String, String?>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('အလုပ်လျှောက်ထားရန်'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  job.title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                const Text('CV / Resume (မဖြစ်မနေ မဟုတ်ပါ)'),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: selectedResumeId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'CV ရွေးချယ်ရန်',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('CV မထည့်ပါ'),
                    ),
                    ...resumes.map(
                      (asset) => DropdownMenuItem(
                        value: asset.id,
                        child: Text(
                          asset.filename,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (value) {
                    setDialogState(() {
                      selectedResumeId = value ?? '';
                    });
                  },
                ),
                const SizedBox(height: 16),
                const Text('Cover Letter (မဖြစ်မနေ မဟုတ်ပါ)'),
                const SizedBox(height: 8),
                TextField(
                  onChanged: (value) => coverLetter = value,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 10000,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'အလုပ်ရှင်ထံ ပေးပို့လိုသော စာ...',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('မလုပ်တော့ပါ'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext, {
                  'resumeMediaId': selectedResumeId.isEmpty
                      ? null
                      : selectedResumeId,
                  'coverLetter': coverLetter.trim(),
                });
              },
              child: const Text('လျှောက်ထားမည်'),
            ),
          ],
        ),
      ),
    );

    if (form == null || !mounted) return;

    setState(() => _submitting = true);

    try {
      await (widget.applicationService ?? ApplicationService.instance).apply(
        jobId: job.id,
        resumeMediaId: form['resumeMediaId'],
        coverLetter: form['coverLetter'],
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('အလုပ်လျှောက်လွှာ ပေးပို့ပြီးပါပြီ။')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('လျှောက်လွှာ ပေးပို့၍မရပါ: $e')));
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('အလုပ်အသေးစိတ်')),
    body: FutureBuilder<Job>(
      future: _job,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator(color: gold));
        }
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('အလုပ်အသေးစိတ်ကို ရယူ၍မရပါ။'),
                TextButton(
                  onPressed: () => setState(
                    () => _job = (widget.jobService ?? JobService.instance).get(
                      widget.jobId,
                    ),
                  ),
                  child: const Text('ပြန်ကြိုးစားမည်'),
                ),
              ],
            ),
          );
        }

        final job = snapshot.data!;
        final isGuest = widget.user == null;
        final isWorker = widget.user?.role.toLowerCase() == 'worker';

        return Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.work_outline, size: 48, color: gold),
              const SizedBox(height: 18),
              Text(
                job.title,
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${job.location} · ${job.employmentType}',
                style: const TextStyle(color: brown, fontSize: 16),
              ),
              Text(
                'လစာ - ${job.salaryMin ?? ''} ${job.salaryMax == null ? '' : '- ${job.salaryMax}'} ${job.salaryCurrency}',
              ),
              const Divider(height: 30),
              const Text(
                'အလုပ်ဖော်ပြချက်',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(
                  children: [
                    Text(job.description, style: const TextStyle(height: 1.6)),
                    if (job.requirements?.isNotEmpty == true) ...[
                      const SizedBox(height: 18),
                      const Text(
                        'လိုအပ်ချက်များ',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        job.requirements!,
                        style: const TextStyle(height: 1.6),
                      ),
                    ],
                  ],
                ),
              ),
              if (job.latitude != null && job.longitude != null)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('job-open-google-maps'),
                    onPressed: () => _openMap(job),
                    icon: const Icon(Icons.directions),
                    label: const Text('Google Maps ဖြင့် လမ်းညွှန်ရန်'),
                  ),
                ),
              if (isGuest || isWorker)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _submitting ? null : () => _apply(job),
                    style: FilledButton.styleFrom(
                      backgroundColor: brown,
                      padding: const EdgeInsets.all(16),
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('အလုပ်လျှောက်ထားမည်'),
                  ),
                )
              else
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'အလုပ်လျှောက်ထားရန် Worker account လိုအပ်ပါသည်။',
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}

class SavedPage extends StatelessWidget {
  const SavedPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.bookmark_border, size: 65, color: gold),
          SizedBox(height: 12),
          Text('သိမ်းထားသော အလုပ်များ မရှိသေးပါ'),
        ],
      ),
    );
  }
}

class OwnerMediaModerationPage extends StatefulWidget {
  const OwnerMediaModerationPage({super.key});

  @override
  State<OwnerMediaModerationPage> createState() =>
      _OwnerMediaModerationPageState();
}

class _OwnerMediaModerationPageState extends State<OwnerMediaModerationPage> {
  List<MediaAsset> _items = [];
  bool _loading = true;
  final Set<String> _busyIds = {};
  final Set<String> _previewingIds = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPending();
  }

  Future<void> _loadPending() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final items = await MediaService.instance.listOwnerPending();
      if (!mounted) return;
      setState(() {
        _items = items;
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

  String _purposeLabel(String purpose) {
    switch (purpose) {
      case 'worker_avatar':
        return 'Worker Profile Photo';
      case 'worker_portfolio':
        return 'Worker Portfolio';
      case 'resume':
        return 'CV / Resume';
      case 'company_logo':
        return 'Company Logo';
      case 'company_gallery':
        return 'Company Gallery';
      case 'job_image':
        return 'Job Image';
      case 'job_video':
        return 'Job Video';
      default:
        return purpose;
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _preview(MediaAsset asset) async {
    if (_previewingIds.contains(asset.id)) return;
    setState(() => _previewingIds.add(asset.id));

    try {
      await MediaService.instance.previewOwner(asset.id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Preview ဖွင့်၍မရပါ: $e')));
    } finally {
      if (mounted) {
        setState(() => _previewingIds.remove(asset.id));
      }
    }
  }

  Future<void> _review(MediaAsset asset, String status) async {
    String? reason;

    if (status == 'approved') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Approve လုပ်မည်'),
          content: Text('${asset.filename} ကို အတည်ပြုမှာ သေချာပါသလား။'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('မလုပ်ပါ'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Approve'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    } else {
      final controller = TextEditingController();
      reason = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Reject အကြောင်းပြချက်'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'အကြောင်းပြချက်',
              hintText: 'ပယ်ချရသည့် အကြောင်းရင်းကို ရေးပါ',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('မလုပ်ပါ'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Reject'),
            ),
          ],
        ),
      );
      controller.dispose();

      if (reason == null) return;
      if (reason.trim().isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reject အကြောင်းပြချက် ထည့်ပေးပါ။')),
        );
        return;
      }
    }

    if (!mounted || _busyIds.contains(asset.id)) return;
    setState(() => _busyIds.add(asset.id));

    try {
      await MediaService.instance.reviewOwner(
        mediaId: asset.id,
        status: status,
        rejectionReason: reason,
      );

      if (!mounted) return;
      setState(() {
        _items.removeWhere((item) => item.id == asset.id);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'approved'
                ? 'Media အတည်ပြုပြီးပါပြီ။'
                : 'Media ကို Reject လုပ်ပြီးပါပြီ။',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Review မအောင်မြင်ပါ: $e')));
    } finally {
      if (mounted) {
        setState(() => _busyIds.remove(asset.id));
      }
    }
  }

  Widget _mediaCard(MediaAsset asset) {
    final busy = _busyIds.contains(asset.id);
    final previewing = _previewingIds.contains(asset.id);
    final isPdf = asset.mimeType == 'application/pdf';

    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isPdf ? Icons.picture_as_pdf : Icons.image_outlined,
                  color: brown,
                  size: 32,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        asset.filename,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '${_purposeLabel(asset.purpose)} • '
                        '${_formatSize(asset.sizeBytes)}',
                        style: const TextStyle(color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                const Chip(
                  label: Text('PENDING'),
                  visualDensity: VisualDensity.compact,
                  backgroundColor: Color(0xFFFFF1D6),
                ),
              ],
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: previewing || busy ? null : () => _preview(asset),
              icon: previewing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.open_in_new),
              label: const Text('Preview ဖွင့်ကြည့်ရန်'),
            ),
            if (busy) const LinearProgressIndicator(),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : () => _review(asset, 'rejected'),
                    icon: const Icon(Icons.close, color: Colors.red),
                    label: const Text(
                      'Reject',
                      style: TextStyle(color: Colors.red),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: busy ? null : () => _review(asset, 'approved'),
                    icon: const Icon(Icons.check),
                    label: const Text('Approve'),
                  ),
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
    return RefreshIndicator(
      onRefresh: _loadPending,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Media Moderation',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                onPressed: _loading ? null : _loadPending,
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh',
              ),
            ],
          ),
          const Text(
            'အသုံးပြုသူများ တင်ထားသော Pending Media များကို စစ်ဆေးပါ။',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 16),
          if (_loading)
            const Text('Loading media…')
          else if (_error != null)
            Column(
              children: [
                Text(_error!, style: const TextStyle(color: Colors.red)),
                TextButton(
                  onPressed: _loadPending,
                  child: const Text('ပြန်ကြိုးစားရန်'),
                ),
              ],
            )
          else if (_items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 60),
              child: Column(
                children: [
                  Icon(Icons.task_alt, size: 55, color: gold),
                  SizedBox(height: 12),
                  Text('စစ်ဆေးရန် Pending Media မရှိပါ။'),
                ],
              ),
            )
          else ...[
            Text(
              'Pending: ${_items.length}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            ..._items.map(_mediaCard),
          ],
        ],
      ),
    );
  }
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.user,
    this.authService,
    this.onUserUpdated,
    this.companyService,
    this.applicationService,
    this.employerJobService,
  });

  final AuthUser user;
  final AuthGateway? authService;
  final ValueChanged<AuthUser>? onUserUpdated;
  final EmployerCompanyRepository? companyService;
  final ApplicationRepository? applicationService;
  final EmployerJobRepository? employerJobService;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final GlobalKey _resumeUploadKey = GlobalKey();
  List<MediaAsset> _media = [];
  bool _loading = true;
  bool _busy = false;
  final Set<String> _previewingMediaIds = {};
  String? _error;
  String? _profilePhotoId;

  bool get _isWorker => widget.user.role.toLowerCase() == 'worker';
  bool get _isEmployer => widget.user.role.toLowerCase() == 'employer';

  String get roleLabel {
    switch (widget.user.role.toLowerCase()) {
      case 'owner':
        return 'Owner';
      case 'admin':
        return 'Admin';
      case 'staff':
        return 'Staff';
      case 'employer':
        return 'Employer';
      case 'worker':
        return 'Worker';
      default:
        return widget.user.role;
    }
  }

  @override
  void initState() {
    super.initState();
    _profilePhotoId = widget.user.profilePhotoId;
    _loadMedia();
  }

  @override
  void didUpdateWidget(covariant ProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.profilePhotoId != widget.user.profilePhotoId) {
      _profilePhotoId = widget.user.profilePhotoId;
    }
  }

  Future<void> _loadMedia() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final items = await MediaService.instance.listMine();
      if (!mounted) return;
      setState(() {
        _media = items;
        _error = null;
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

  Future<void> _pickAndUpload({
    required String purpose,
    required bool imageOnly,
    bool videoOnly = false,
  }) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);

    try {
      final result = await FilePicker.pickFiles(
        type: imageOnly ? FileType.image : FileType.custom,
        allowedExtensions: videoOnly
            ? ['mp4']
            : imageOnly
            ? null
            : ['pdf'],
      );

      if (result.isEmpty || !mounted) return;

      final file = result.single;

      final fileSize = await file.length();

      if (fileSize == null || fileSize == 0) {
        messenger.showSnackBar(
          const SnackBar(content: Text('ဖိုင်ကို ဖတ်၍မရပါ။')),
        );
        return;
      }

      final maxBytes = videoOnly ? 150 * 1024 * 1024 : 10 * 1024 * 1024;
      if (fileSize > maxBytes) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              videoOnly
                  ? 'Video ဖိုင်အရွယ်အစား 150MB ထက် မကျော်ရပါ။'
                  : 'ဖိုင်အရွယ်အစား 10MB ထက် မကျော်ရပါ။',
            ),
          ),
        );
        return;
      }

      setState(() => _busy = true);

      final uploaded = await MediaService.instance.upload(
        file: file,
        purpose: purpose,
      );

      if (!mounted) return;

      setState(() {
        _media.insert(0, uploaded);
        _busy = false;
      });

      messenger.showSnackBar(
        const SnackBar(content: Text('ဖိုင် Upload အောင်မြင်ပါသည်။')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(
        SnackBar(content: Text('Upload မအောင်မြင်ပါ: $e')),
      );
    }
  }

  Future<void> _previewMedia(MediaAsset asset) async {
    if (_previewingMediaIds.contains(asset.id)) return;

    setState(() => _previewingMediaIds.add(asset.id));

    try {
      await MediaService.instance.preview(asset.id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('ဖိုင်ဖွင့်၍မရပါ: $e')));
    } finally {
      if (mounted) {
        setState(() => _previewingMediaIds.remove(asset.id));
      }
    }
  }

  Future<void> _selectProfilePhoto(MediaAsset asset) async {
    if (_busy ||
        asset.purpose != 'worker_avatar' ||
        asset.status != 'approved') {
      return;
    }

    setState(() => _busy = true);
    try {
      final updated = await MediaService.instance.selectProfilePhoto(asset.id);
      if (!mounted) return;

      setState(() {
        _profilePhotoId = updated.profilePhotoId;
        _busy = false;
      });
      widget.onUserUpdated?.call(updated);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile Photo ပြောင်းလဲပြီးပါပြီ။')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Profile Photo ရွေး၍မရပါ: $e')));
    }
  }

  Future<void> _deleteMedia(MediaAsset asset) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ဖိုင်ဖျက်မည်'),
        content: Text('${asset.filename} ကို ဖျက်မှာ သေချာပါသလား။'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('မဖျက်ပါ'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('ဖျက်မည်'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await MediaService.instance.delete(asset.id);
      if (!mounted) return;
      setState(() {
        _media.removeWhere((item) => item.id == asset.id);
        if (_profilePhotoId == asset.id) {
          _profilePhotoId = null;
        }
      });
      if (widget.user.profilePhotoId == asset.id) {
        final updated = await (widget.authService ?? AuthService.instance)
            .restoreSession();
        if (updated != null && mounted) {
          widget.onUserUpdated?.call(updated);
        }
      }
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('ဖိုင်ဖျက်ပြီးပါပြီ။')),
      );
    } catch (e) {
      if (!mounted) return;
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('ဖျက်၍မရပါ: $e')));
    }
  }

  String _purposeLabel(String purpose) {
    switch (purpose) {
      case 'worker_avatar':
        return 'Profile Photo';
      case 'worker_portfolio':
        return 'Portfolio';
      case 'worker_video':
        return 'Worker Video';
      case 'resume':
        return 'CV / Resume';
      default:
        return purpose;
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'pending':
        return 'စစ်ဆေးဆဲ';
      case 'approved':
        return 'အတည်ပြုပြီး';
      case 'rejected':
        return 'ပယ်ချထား';
      default:
        return status;
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _openPersonalInformation() async {
    final auth = widget.authService ?? AuthService.instance;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PersonalInformationPage(
          user: widget.user,
          authService: auth,
          onSaved: (updated) {
            widget.onUserUpdated?.call(updated);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(22),
      children: [
        FutureBuilder<Uri>(
          future: _profilePhotoId == null
              ? null
              : MediaService.instance.previewUrl(_profilePhotoId!),
          builder: (context, snapshot) {
            return Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 42,
                  backgroundColor: gold,
                  backgroundImage: snapshot.hasData
                      ? NetworkImage(snapshot.data.toString())
                      : null,
                  child: snapshot.hasData
                      ? null
                      : const Icon(Icons.person, size: 45, color: brown),
                ),
                Positioned(
                  right: -3,
                  bottom: -3,
                  child: Material(
                    color: brown,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _busy
                          ? null
                          : () => _pickAndUpload(
                              purpose: 'worker_avatar',
                              imageOnly: true,
                            ),
                      child: const Padding(
                        padding: EdgeInsets.all(9),
                        child: Icon(
                          Icons.camera_alt,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 15),
        Center(
          child: Text(
            widget.user.fullName,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
          ),
        ),
        Center(
          child: Text(
            widget.user.email,
            style: const TextStyle(color: Colors.grey),
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: Chip(
            avatar: const Icon(Icons.verified_user, size: 17, color: brown),
            label: Text(roleLabel),
            backgroundColor: gold.withValues(alpha: 0.18),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.assignment_ind_outlined, color: brown),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Profile Completion / ကိုယ်ရေးအချက်အလက်',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Text(
                      widget.user.profileComplete ? '100%' : 'Incomplete',
                      style: const TextStyle(
                        color: brown,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: widget.user.profileComplete
                      ? 1
                      : (widget.user.missingFields.isEmpty
                            ? 0
                            : (1 -
                                  widget.user.missingFields.length /
                                      (_isWorker ? 6 : 2))),
                  color: gold,
                  backgroundColor: Colors.black12,
                ),
                if (!widget.user.profileComplete) ...[
                  const SizedBox(height: 8),
                  Text(
                    'လိုအပ်နေသေးသောအချက်များ: '
                    '${widget.user.missingFields.join(', ')}',
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _openPersonalInformation,
                    icon: const Icon(Icons.edit),
                    label: const Text('Complete Profile / ဖြည့်သွင်းရန်'),
                  ),
                ] else
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('ကိုယ်ရေးအချက်အလက် ပြည့်စုံပါပြီ။'),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),

        if (_isEmployer) ...[
          Card(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: gold.withValues(alpha: 0.6)),
            ),
            child: ListTile(
              key: const ValueKey('employer-manage-company'),
              leading: const CircleAvatar(
                backgroundColor: gold,
                child: Icon(Icons.business, color: brown),
              ),
              title: const Text(
                'Manage company / ကုမ္ပဏီစီမံခန့်ခွဲရန်',
                style: TextStyle(fontWeight: FontWeight.bold, color: brown),
              ),
              subtitle: const Text(
                'Edit details and review status / အချက်အလက်နှင့် စစ်ဆေးမှုအခြေအနေ',
              ),
              trailing: const Icon(Icons.chevron_right, color: brown),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => EmployerCompanyManagementPage(
                    companyService: widget.companyService,
                  ),
                ),
              ),
            ),
          ),
          Card(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: gold.withValues(alpha: 0.6)),
            ),
            child: ListTile(
              key: const ValueKey('employer-manage-applications'),
              leading: const CircleAvatar(
                backgroundColor: gold,
                child: Icon(Icons.people_outline, color: brown),
              ),
              title: const Text(
                'Applications / အလုပ်လျှောက်ထားသူများ',
                style: TextStyle(fontWeight: FontWeight.bold, color: brown),
              ),
              subtitle: const Text(
                'View applicants and review applications / လျှောက်ထားမှုများ စစ်ဆေးရန်',
              ),
              trailing: const Icon(Icons.chevron_right, color: brown),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => EmployerApplicationsPage(
                    repository: widget.applicationService,
                  ),
                ),
              ),
            ),
          ),
          Card(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: gold.withValues(alpha: 0.6)),
            ),
            child: ListTile(
              key: const ValueKey('employer-manage-jobs'),
              leading: const CircleAvatar(
                backgroundColor: gold,
                child: Icon(Icons.work_outline, color: brown),
              ),
              title: const Text(
                'Job Management / အလုပ်ကြော်ငြာများ',
                style: TextStyle(fontWeight: FontWeight.bold, color: brown),
              ),
              subtitle: const Text(
                'Create, edit and manage your job posts / အလုပ်ကြော်ငြာများ စီမံရန်',
              ),
              trailing: const Icon(Icons.chevron_right, color: brown),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => EmployerJobManagementPage(
                    jobService: widget.employerJobService,
                    companyService: widget.companyService,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],

        ...[
          if (_isWorker)
            Card(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: gold.withValues(alpha: 0.6)),
              ),
              child: ListTile(
                key: const ValueKey('worker-my-applications'),
                leading: const CircleAvatar(
                  backgroundColor: gold,
                  child: Icon(Icons.assignment_outlined, color: brown),
                ),
                title: const Text(
                  'My Applications / ကျွန်ုပ်၏ လျှောက်ထားမှုများ',
                  style: TextStyle(fontWeight: FontWeight.bold, color: brown),
                ),
                subtitle: const Text(
                  'Track your job application status / လျှောက်ထားမှုအခြေအနေ ကြည့်ရန်',
                ),
                trailing: const Icon(Icons.chevron_right, color: brown),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MyApplicationsPage(
                      repository: widget.applicationService,
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 16),
          Text(
            _isWorker
                ? 'My Media'
                : _isEmployer
                ? 'Company Media'
                : 'Profile Media',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () =>
                      _pickAndUpload(purpose: 'worker_avatar', imageOnly: true),
            icon: const Icon(Icons.account_circle_outlined),
            label: const Text('Upload Profile Photo'),
          ),
          if (_isWorker)
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _pickAndUpload(
                      purpose: 'worker_portfolio',
                      imageOnly: true,
                    ),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Upload Portfolio Image'),
            ),
          if (_isWorker)
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _pickAndUpload(
                      purpose: 'worker_video',
                      imageOnly: false,
                      videoOnly: true,
                    ),
              icon: const Icon(Icons.video_library_outlined),
              label: const Text('Upload Work Video (MP4, max 150 MB)'),
            ),
          if (_isWorker)
            OutlinedButton.icon(
              key: _resumeUploadKey,
              onPressed: _busy
                  ? null
                  : () => _pickAndUpload(purpose: 'resume', imageOnly: false),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Upload CV / Resume PDF'),
            ),
          if (_busy) const LinearProgressIndicator(),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Uploaded Files',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                onPressed: _loading ? null : _loadMedia,
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh',
              ),
            ],
          ),
          if (_loading)
            const Text('Loading media…')
          else if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.red))
          else if (_media.isEmpty)
            const Text('တင်ထားသောဖိုင် မရှိသေးပါ။')
          else
            ..._media.map(
              (asset) => Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: _mediaThumbnail(asset),
                      title: Text(
                        asset.filename,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${_purposeLabel(asset.purpose)} • '
                        '${_statusLabel(asset.status)} • '
                        '${_formatSize(asset.sizeBytes)}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Preview / ဖွင့်ကြည့်ရန်',
                            onPressed: _previewingMediaIds.contains(asset.id)
                                ? null
                                : () => _previewMedia(asset),
                            icon: _previewingMediaIds.contains(asset.id)
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.open_in_new, color: brown),
                          ),
                          IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Colors.red,
                            ),
                            onPressed: () => _deleteMedia(asset),
                          ),
                        ],
                      ),
                    ),
                    if (asset.purpose == 'worker_avatar' &&
                        asset.status == 'approved')
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12, bottom: 8),
                          child: _profilePhotoId == asset.id
                              ? const Chip(
                                  avatar: Icon(
                                    Icons.check_circle,
                                    color: Colors.green,
                                    size: 18,
                                  ),
                                  label: Text('Current Profile Photo'),
                                )
                              : TextButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _selectProfilePhoto(asset),
                                  icon: const Icon(
                                    Icons.account_circle_outlined,
                                  ),
                                  label: const Text('Set as Profile Photo'),
                                ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const Divider(height: 30),
        ],

        ListTile(
          leading: const Icon(Icons.person_outline, color: brown),
          title: const Text('ကိုယ်ရေးအချက်အလက်'),
          trailing: const Icon(Icons.chevron_right),
          onTap: _openPersonalInformation,
        ),
        if (_isWorker)
          ListTile(
            leading: const Icon(Icons.description_outlined, color: brown),
            title: const Text('CV / Resume'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              final target = _resumeUploadKey.currentContext;
              if (target != null) {
                Scrollable.ensureVisible(
                  target,
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeInOut,
                );
              }
            },
          ),
        ListTile(
          leading: const Icon(Icons.settings_outlined, color: brown),
          title: const Text('Settings'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showDialog<void>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Settings'),
              content: const Text(
                'Settings features are not available yet. '
                'ဆက်တင်လုပ်ဆောင်ချက်များကို နောက်ပိုင်းတွင် ထည့်သွင်းပါမည်။',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.logout, color: Colors.red),
          title: const Text('Logout', style: TextStyle(color: Colors.red)),
          onTap: () async {
            await AuthService.instance.logout();
            if (!context.mounted) return;
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (_) => const LoginScreen()),
              (_) => false,
            );
          },
        ),
      ],
    );
  }
}

class PersonalInformationPage extends StatefulWidget {
  const PersonalInformationPage({
    super.key,
    required this.user,
    required this.authService,
    required this.onSaved,
  });

  final AuthUser user;
  final AuthGateway authService;
  final ValueChanged<AuthUser> onSaved;

  @override
  State<PersonalInformationPage> createState() =>
      _PersonalInformationPageState();
}

class _PersonalInformationPageState extends State<PersonalInformationPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  late final TextEditingController _skills;
  late final TextEditingController _experience;
  late final TextEditingController _education;
  bool _saving = false;

  bool get _isWorker => widget.user.role.toLowerCase() == 'worker';

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.user.fullName);
    _phone = TextEditingController(text: widget.user.phoneNumber ?? '');
    _address = TextEditingController(text: widget.user.address ?? '');
    _skills = TextEditingController(text: widget.user.skills ?? '');
    _experience = TextEditingController(text: widget.user.experience ?? '');
    _education = TextEditingController(text: widget.user.education ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _skills.dispose();
    _experience.dispose();
    _education.dispose();
    super.dispose();
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'မဖြစ်မနေ ဖြည့်သွင်းပါ။' : null;

  Widget _field(
    String label,
    TextEditingController controller, {
    int maxLines = 1,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        controller: controller,
        validator: _required,
        maxLines: maxLines,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    setState(() => _saving = true);

    try {
      final updated = await widget.authService.updateProfile(
        fullName: _name.text.trim(),
        phoneNumber: _phone.text.trim(),
        address: _isWorker ? _address.text.trim() : null,
        skills: _isWorker ? _skills.text.trim() : null,
        experience: _isWorker ? _experience.text.trim() : null,
        education: _isWorker ? _education.text.trim() : null,
      );

      if (!mounted) return;
      widget.onSaved(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ကိုယ်ရေးအချက်အလက် သိမ်းဆည်းပြီးပါပြီ။')),
      );
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('သိမ်းဆည်းမအောင်မြင်ပါ: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ကိုယ်ရေးအချက်အလက်')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            _field('အမည်အပြည့်အစုံ', _name),
            _field('ဖုန်းနံပါတ်', _phone, keyboardType: TextInputType.phone),
            if (_isWorker) ...[
              _field('နေရပ်လိပ်စာ', _address, maxLines: 2),
              _field('ကျွမ်းကျင်မှုများ', _skills, maxLines: 3),
              _field('လုပ်ငန်းအတွေ့အကြုံ', _experience, maxLines: 3),
              _field('ပညာအရည်အချင်း', _education, maxLines: 2),
            ],
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: brown,
                padding: const EdgeInsets.all(16),
              ),
              child: _saving
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text('Save / သိမ်းဆည်းရန်'),
            ),
          ],
        ),
      ),
    );
  }
}
