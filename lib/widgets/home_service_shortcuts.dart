import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Home-only shortcuts. Main bottom navigation is deliberately not modified.
class HomeServiceShortcuts extends StatelessWidget {
  const HomeServiceShortcuts({super.key, required this.onWeb,
    required this.onDicoding, required this.onAssistant});
  final VoidCallback onWeb;
  final VoidCallback onDicoding;
  final VoidCallback onAssistant;
  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.white,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.line)),
    clipBehavior: Clip.antiAlias,
    child: Column(children: [
      _entry('Web Akademik', 'Informasi dan layanan BAAK', Icons.language_outlined,
          onWeb, 'home-service-web'),
      const Divider(height: 1, indent: 62, color: AppColors.line),
      _entry('Dicoding', 'Kelas dan jalur belajar daring', Icons.school_outlined,
          onDicoding, 'home-service-dicoding'),
      const Divider(height: 1, indent: 62, color: AppColors.line),
      _entry('Asisten Kampus', 'AI lokal dan referensi online', Icons.chat_bubble_outline,
          onAssistant, 'home-service-assistant'),
    ]),
  );
  Widget _entry(String title, String subtitle, IconData icon, VoidCallback onTap, String key) =>
      InkWell(key: ValueKey(key), onTap: onTap,
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(children: [
              Container(width: 36, height: 36,
                  decoration: BoxDecoration(color: const Color(0xffeef2f7), borderRadius: BorderRadius.circular(9)),
                  child: Icon(icon, size: 21, color: AppColors.navy700)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink)),
                const SizedBox(height: 3),
                Text(subtitle, style: const TextStyle(fontSize: 12, height: 1.35, color: AppColors.muted)),
              ])),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right, color: AppColors.muted, size: 20),
            ])),
      );
}
