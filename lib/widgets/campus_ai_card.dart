import 'package:flutter/material.dart';
import '../screens/campus_ai_screen.dart';

class CampusAiCard extends StatelessWidget {
  const CampusAiCard({super.key});
  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: const CircleAvatar(
        backgroundColor: Color(0xFF102D50),
        child: Icon(Icons.auto_awesome, color: Color(0xFFFFD34E)),
      ),
      title: const Text('AI • Gemini & Claude',
          style: TextStyle(fontWeight: FontWeight.bold)),
      subtitle: const Text('Tanya materi, ringkas PDF/Word, dan bahas kode'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => const CampusAiScreen())),
    ),
  );
}
