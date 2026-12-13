import 'package:flutter/material.dart';

import '../data/curriculum_data.dart';
import '../services/storage_service.dart';
import '../services/campus_auth_api.dart';
import '../theme/app_theme.dart';
import 'about_screen.dart';
import 'compiler_screen.dart';
import 'home_screen.dart';
import 'kurikulum_screen.dart';
import 'repository_screen.dart';
import 'pustaka_screen.dart';
import 'server_learning_screen.dart';
import 'server_library_screen.dart';
import '../services/server_account_service.dart';

/// Kerangka utama aplikasi dengan 6 menu bawah:
/// Beranda, Kurikulum, Kompiler, Repositori, Pustaka, dan Info.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.storage,
    this.api,
    this.serverUser,
    this.serverApi,
  });

  final StorageService storage;
  final CampusAuthApi? api;
  // Non-null only for the server account route. Never injected into local auth.
  final Map<String, dynamic>? serverUser;
  final ServerAccountService? serverApi;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final List<Widget> halaman = <Widget>[
      HomeScreen(
        storage: widget.storage,
        onGantiTab: (int i) => setState(() => _tab = i),
      ),
      KurikulumScreen(storage: widget.storage),
      CompilerScreen(storage: widget.storage),
      RepositoryScreen(storage: widget.storage),
      if (widget.serverUser == null)
        PustakaScreen(api: widget.api)
      else if (widget.serverApi != null)
        ServerLibraryScreen(api: widget.serverApi!)
      else
        const Center(
          child: Text('Sesi server tidak tersedia. Silakan login ulang.'),
        ),
      const AboutScreen(),
    ];

    return Scaffold(
      // Akun lokal sudah memiliki AppBar pada LegacyLocalLoginGate.
      // Pertahankan satu header akun; mode server tetap memakai header sendiri.
      appBar: widget.api != null && widget.serverUser == null
          ? null
          : AppBar(
        title: widget.serverUser != null
            ? Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('SMART CAMPUS', style: TextStyle(fontSize: 14)),
            Text(
              '${widget.serverUser!['name']}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        )
            : Row(
          children: <Widget>[
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: AppColors.gold,
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: const Text(
                'M',
                style: TextStyle(
                  color: AppColors.navy900,
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'SMART CAMPUS',
                  style: TextStyle(fontSize: 14, height: 1.1),
                ),
                Text(
                  kUniversitas,
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.3,
                    color: Color(0xFFA9C0DD),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: <Widget>[
          if (widget.serverApi != null)
            IconButton(
              tooltip: 'Materi & Tugas server',
              icon: const Icon(Icons.assignment_outlined),
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => ServerLearningScreen(api: widget.serverApi!),
                ),
              ),
            ),
          if (widget.serverUser != null)
            IconButton(
              tooltip: 'Kembali ke profil akun server',
              icon: const Icon(Icons.account_circle_outlined),
              onPressed: () => Navigator.of(context).pop(),
            ),
          IconButton(
            tooltip: 'Web Biro Akademik (halaman lengkap)',
            icon: const Icon(Icons.public),
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Buka tab Beranda → Layanan → Web Biro Akademik',
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (widget.serverUser != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: const Color(0xffe8eef6),
              child: const Text(
                'Mode akun server • profil tersinkron. Progres belajar/fitur lokal di Beranda masih tersimpan pada perangkat, bukan per akun server.',
                style: TextStyle(fontSize: 12, height: 1.4),
              ),
            ),
          Expanded(
            child: IndexedStack(index: _tab, children: halaman),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBarTheme(
        data: const NavigationBarThemeData(
          labelTextStyle: WidgetStatePropertyAll(
            TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _tab,
          height: 72,
          onDestinationSelected: (int i) => setState(() => _tab = i),
          destinations: const <NavigationDestination>[
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Beranda',
            ),
            NavigationDestination(
              icon: Icon(Icons.menu_book_outlined),
              selectedIcon: Icon(Icons.menu_book),
              label: 'Kurikulum',
            ),
            NavigationDestination(
              icon: Icon(Icons.terminal_outlined),
              selectedIcon: Icon(Icons.terminal),
              label: 'Kompiler',
            ),
            NavigationDestination(
              icon: Icon(Icons.hub_outlined),
              selectedIcon: Icon(Icons.hub),
              label: 'Repositori',
            ),
            NavigationDestination(
              icon: Icon(Icons.local_library_outlined),
              selectedIcon: Icon(Icons.local_library),
              label: 'Pustaka',
            ),
            NavigationDestination(
              icon: Icon(Icons.info_outline),
              selectedIcon: Icon(Icons.info),
              label: 'Info',
            ),
          ],
        ),
      ),
    );
  }
}
