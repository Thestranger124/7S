import 'package:flutter/material.dart';

const gold = Color(0xFFD6A63C);
const brown = Color(0xFF49331F);
const cream = Color(0xFFFAF7F0);
const ink = Color(0xFF28231D);

void main() {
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
      home: const LoginScreen(),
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

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool isRegister = false;
  bool obscure = true;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  void enterApp() {
    if (email.text.trim().isEmpty || password.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Email နှင့် Password ဖြည့်ပေးပါ')),
      );
      return;
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const HomeShell()),
    );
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
                      TextField(
                        controller: email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.email_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 15),
                      TextField(
                        controller: password,
                        obscureText: obscure,
                        decoration: InputDecoration(
                          labelText: 'Password',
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
                      const SizedBox(height: 22),
                      FilledButton(
                        onPressed: enterApp,
                        style: FilledButton.styleFrom(
                          backgroundColor: brown,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: Text(
                          isRegister ? 'အကောင့်ဖွင့်မည်' : 'Login ဝင်မည်',
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            setState(() => isRegister = !isRegister),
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
                  'TEST VERSION 0.1 • DEMO MODE',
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

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int selected = 0;

  final pages = const [DashboardPage(), JobsPage(), SavedPage(), ProfilePage()];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Brand(small: true),
        actions: [
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.notifications_none),
          ),
        ],
      ),
      body: pages[selected],
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (value) => setState(() => selected = value),
        backgroundColor: Colors.white,
        indicatorColor: gold.withValues(alpha: 0.2),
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
            icon: Icon(Icons.bookmark_border),
            selectedIcon: Icon(Icons.bookmark),
            label: 'သိမ်းထား',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [brown, Color(0xFF79552D)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'မင်္ဂလာပါ 👋',
                style: TextStyle(color: Colors.white70, fontSize: 16),
              ),
              SizedBox(height: 8),
              Text(
                'သင့်အနာဂတ်အလုပ်အကိုင်\nအခွင့်အလမ်းကို ရှာဖွေလိုက်ပါ',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  height: 1.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 15),
              Row(
                children: [
                  Icon(Icons.star, color: gold),
                  SizedBox(width: 6),
                  Text(
                    'Your Future, Our Priority',
                    style: TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const Text(
          'အလုပ်အကိုင် ရှာဖွေရန်',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        TextField(
          decoration: InputDecoration(
            hintText: 'အလုပ်အမည်၊ ကုမ္ပဏီ၊ နေရာ...',
            prefixIcon: const Icon(Icons.search),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 23),
        const Text(
          'အလုပ်အကိုင် အမျိုးအစားများ',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 13),
        const Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            CategoryChip(icon: Icons.computer, label: 'IT & နည်းပညာ'),
            CategoryChip(icon: Icons.store, label: 'အရောင်း'),
            CategoryChip(icon: Icons.business, label: 'ရုံးလုပ်ငန်း'),
            CategoryChip(icon: Icons.restaurant, label: 'ဝန်ဆောင်မှု'),
            CategoryChip(icon: Icons.local_shipping, label: 'ပို့ဆောင်ရေး'),
            CategoryChip(icon: Icons.more_horiz, label: 'အခြား'),
          ],
        ),
        const SizedBox(height: 24),
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'အကြံပြုထားသော အလုပ်များ',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            Text('DEMO', style: TextStyle(color: gold)),
          ],
        ),
        const SizedBox(height: 12),
        const JobCard(
          title: 'Sales & Marketing Executive',
          company: 'Golden Myanmar Co.',
          location: 'ရန်ကုန်',
          salary: 'ညှိနှိုင်း',
          icon: Icons.campaign_outlined,
        ),
        const JobCard(
          title: 'Junior Flutter Developer',
          company: 'Digital Solutions',
          location: 'ရန်ကုန် / Remote',
          salary: '500,000 - 800,000 MMK',
          icon: Icons.code,
        ),
        const JobCard(
          title: 'Office Administrator',
          company: 'Star Business Group',
          location: 'မန္တလေး',
          salary: '400,000 MMK',
          icon: Icons.business_center_outlined,
        ),
      ],
    );
  }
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

class JobCard extends StatelessWidget {
  const JobCard({
    super.key,
    required this.title,
    required this.company,
    required this.location,
    required this.salary,
    required this.icon,
  });

  final String title;
  final String company;
  final String location;
  final String salary;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: BorderSide(color: gold.withValues(alpha: 0.2)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.all(13),
        leading: CircleAvatar(
          backgroundColor: gold.withValues(alpha: 0.18),
          child: Icon(icon, color: brown),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Text('$company\n$location\n$salary'),
        ),
        isThreeLine: true,
        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => JobDetailsPage(
                title: title,
                company: company,
                location: location,
                salary: salary,
              ),
            ),
          );
        },
      ),
    );
  }
}

class JobsPage extends StatelessWidget {
  const JobsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: const [
        Text(
          'အလုပ်အကိုင်များ',
          style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
        ),
        SizedBox(height: 15),
        JobCard(
          title: 'Sales & Marketing Executive',
          company: 'Golden Myanmar Co.',
          location: 'ရန်ကုန်',
          salary: 'ညှိနှိုင်း',
          icon: Icons.campaign_outlined,
        ),
        JobCard(
          title: 'Junior Flutter Developer',
          company: 'Digital Solutions',
          location: 'ရန်ကုန် / Remote',
          salary: '500,000 - 800,000 MMK',
          icon: Icons.code,
        ),
        JobCard(
          title: 'Office Administrator',
          company: 'Star Business Group',
          location: 'မန္တလေး',
          salary: '400,000 MMK',
          icon: Icons.business_center_outlined,
        ),
      ],
    );
  }
}

class JobDetailsPage extends StatelessWidget {
  const JobDetailsPage({
    super.key,
    required this.title,
    required this.company,
    required this.location,
    required this.salary,
  });

  final String title;
  final String company;
  final String location;
  final String salary;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('အလုပ်အသေးစိတ်')),
      body: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.work_outline, size: 48, color: gold),
            const SizedBox(height: 18),
            Text(
              title,
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(company, style: const TextStyle(color: brown, fontSize: 17)),
            const Divider(height: 30),
            Text('တည်နေရာ - $location'),
            const SizedBox(height: 12),
            Text('လစာ - $salary'),
            const SizedBox(height: 25),
            const Text(
              'အလုပ်ဖော်ပြချက်',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            const SizedBox(height: 8),
            const Text(
              'ဤအလုပ်ကြော်ငြာသည် စမ်းသပ်ရန် ထည့်သွင်းထားသော Demo အချက်အလက်ဖြစ်ပါသည်။',
              style: TextStyle(height: 1.6),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: brown,
                  padding: const EdgeInsets.all(16),
                ),
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Demo: လျှောက်ထားမှု မပို့ရသေးပါ'),
                    ),
                  );
                },
                child: const Text('အလုပ်လျှောက်ထားမည်'),
              ),
            ),
          ],
        ),
      ),
    );
  }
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

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(22),
      children: [
        const CircleAvatar(
          radius: 42,
          backgroundColor: gold,
          child: Icon(Icons.person, size: 45, color: brown),
        ),
        const SizedBox(height: 15),
        const Center(
          child: Text(
            'Demo Worker',
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
          ),
        ),
        const Center(
          child: Text('Test Account', style: TextStyle(color: Colors.grey)),
        ),
        const SizedBox(height: 28),
        const ListTile(
          leading: Icon(Icons.person_outline, color: brown),
          title: Text('ကိုယ်ရေးအချက်အလက်'),
          trailing: Icon(Icons.chevron_right),
        ),
        const ListTile(
          leading: Icon(Icons.description_outlined, color: brown),
          title: Text('CV / Resume'),
          trailing: Icon(Icons.chevron_right),
        ),
        const ListTile(
          leading: Icon(Icons.settings_outlined, color: brown),
          title: Text('Settings'),
          trailing: Icon(Icons.chevron_right),
        ),
        ListTile(
          leading: const Icon(Icons.logout, color: Colors.red),
          title: const Text('Logout', style: TextStyle(color: Colors.red)),
          onTap: () {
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
