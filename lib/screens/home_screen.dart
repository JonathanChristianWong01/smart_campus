import 'campus_ai_screen.dart';
import '../widgets/baak_live_info.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';

import '../data/curriculum_data.dart';
import '../data/praktikum_data.dart';
import '../models/mata_kuliah.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import '../widgets/asset_webview.dart';
import '../widgets/common.dart';
import '../widgets/home_service_shortcuts.dart';
import 'matkul_detail_screen.dart';

/// Beranda akademik: pencarian, statistik, layanan ringkas, dan berita kampus.
class HomeScreen extends StatefulWidget {
  const HomeScreen(
      {super.key, required this.storage, required this.onGantiTab});

  final StorageService storage;
  final ValueChanged<int> onGantiTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _cari = TextEditingController();
  List<MataKuliah> _hasil = <MataKuliah>[];

  @override
  void dispose() {
    _cari.dispose();
    super.dispose();
  }

  void _cariMk(String q) {
    final String kata = q.trim().toLowerCase();
    if (kata.isEmpty) {
      setState(() => _hasil = <MataKuliah>[]);
      return;
    }
    setState(() {
      _hasil = kSemuaMataKuliah
          .where((MataKuliah m) =>
      m.nama.toLowerCase().contains(kata) ||
          m.kode.contains(kata) ||
          m.semester.toString() == kata ||
          (m.prasyarat.toLowerCase().contains(kata)) ||
          bahasaMk(m.kode).any((String b) => b.contains(kata)))
          .take(30)
          .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final int totalSks = kSemuaMataKuliah.fold<int>(
      0,
          (int a, MataKuliah m) => a + m.sks,
    );

    return ListView(
      padding: EdgeInsets.zero,
      children: <Widget>[
        HeroHeader(
          judul: 'Biro Akademik\n$kUniversitas',
          subjudul:
          'Pantau informasi terbaru akademik, kurikulum $kProgramStudi, tautan belajar Dicoding, '
              'kompiler daring (C++, JavaScript, PHP, Python), serta repositori GitHub dalam satu aplikasi.',
          anak: TextField(
            controller: _cari,
            onChanged: _cariMk,
            style: const TextStyle(fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'Cari mata kuliah, kode MK, semester, atau bahasa…',
              filled: true,
              fillColor: AppColors.white,
              prefixIcon: const Icon(Icons.search, color: AppColors.navy700),
              suffixIcon: _cari.text.isEmpty
                  ? null
                  : IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  _cari.clear();
                  _cariMk('');
                },
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  _Statistik(
                      angka: '${kSemuaMataKuliah.length}',
                      label: 'Mata Kuliah'),
                  const SizedBox(width: 10),
                  _Statistik(angka: '$totalSks', label: 'Total SKS'),
                  const SizedBox(width: 10),
                  const _Statistik(angka: '8', label: 'Semester'),
                  const SizedBox(width: 10),
                  const _Statistik(angka: '4', label: 'Bahasa Kode'),
                ],
              ),
              if (_cari.text.trim().isNotEmpty) ...<Widget>[
                const JudulBagian('Hasil Pencarian', ikon: Icons.search),
                if (_hasil.isEmpty)
                  const KotakCatatan(
                    Text('Mata kuliah tidak ditemukan. Coba kata kunci lain, '
                        'misalnya "struktur", "web", "110100", atau angka semester.'),
                  )
                else
                  for (final MataKuliah mk in _hasil) ...<Widget>[
                    _KartuMkRingkas(mk: mk, storage: widget.storage),
                    const SizedBox(height: 10),
                  ],
              ] else ...<Widget>[
                const JudulBagian('Layanan Kampus', ikon: Icons.apps_outlined),
                HomeServiceShortcuts(
                  onWeb: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const HalamanWeb(
                      aset: 'assets/web/index.html', judul: 'Web Biro Akademik',
                    )),
                  ),
                  onDicoding: () async {
                    bool ok = false;
                    try {
                      ok = await launchUrl(Uri.parse('https://www.dicoding.com/'),
                          mode: LaunchMode.externalApplication);
                    } catch (_) { ok = false; }
                    if (!context.mounted || ok) return;
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Tidak dapat membuka Dicoding. Buka https://www.dicoding.com/ di browser.'),
                    ));
                  },
                  onAssistant: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const CampusAiScreen()),
                  ),
                ),
                const JudulBagian('Info Terbaru', ikon: Icons.campaign),
                const BaakLiveInfo(),
                const JudulBagian('Mata Kuliah Unggulan', ikon: Icons.star),
                const Text(
                  'Mata kuliah inti yang dilengkapi detail pembelajaran, praktikum kompiler, dan repositori GitHub.',
                  style: TextStyle(fontSize: 12.3, color: AppColors.muted),
                ),
                const SizedBox(height: 10),
                for (final MataKuliah mk in kMataKuliahUnggulan) ...<Widget>[
                  _KartuMkRingkas(mk: mk, storage: widget.storage),
                  const SizedBox(height: 10),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Statistik extends StatelessWidget {
  const _Statistik({required this.angka, required this.label});

  final String angka;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          children: <Widget>[
            Text(
              angka,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w900,
                color: AppColors.navy700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 10.4, color: AppColors.muted, height: 1.25),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kartu ringkas mata kuliah (dipakai Beranda & hasil pencarian).
class _KartuMkRingkas extends StatelessWidget {
  const _KartuMkRingkas({required this.mk, required this.storage});

  final MataKuliah mk;
  final StorageService storage;

  @override
  Widget build(BuildContext context) {
    return KartuPutih(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext c) => DetailMataKuliahScreen(
            mk: mk,
            storage: storage,
          ),
        ),
      ),
      anak: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              LabelChip(mk.kode),
              LabelChip.emas('Semester ${mk.semester}'),
              LabelChip.hijau('${mk.sks} SKS'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            mk.nama,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppColors.navy800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            mk.deskripsi,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 12.2, color: AppColors.muted, height: 1.45),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              const Icon(Icons.arrow_forward,
                  size: 14, color: AppColors.navy600),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Lihat detail mata kuliah ${mk.kode}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.6,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
