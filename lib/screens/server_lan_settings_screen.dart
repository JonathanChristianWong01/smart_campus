import 'package:flutter/material.dart';

import '../services/server_account_service.dart';

class ServerLanSettingsScreen extends StatefulWidget {
  const ServerLanSettingsScreen({super.key, required this.service});
  final ServerAccountService service;
  @override
  State<ServerLanSettingsScreen> createState() =>
      _ServerLanSettingsScreenState();
}

class _ServerLanSettingsScreenState extends State<ServerLanSettingsScreen> {
  late final TextEditingController address;
  bool busy = false, confirmed = false;
  String message = '';
  String? tested;
  @override
  void initState() {
    super.initState();
    address = TextEditingController(text: widget.service.base);
  }

  @override
  void dispose() {
    address.dispose();
    super.dispose();
  }

  Future<void> execute(bool save) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    final candidate = address.text.trim();
    setState(() {
      busy = true;
      message = '';
    });
    try {
      if (save) {
        if (!confirmed || tested != candidate)
          throw Exception(
            'Tes alamat ini dan konfirmasi server tepercaya dahulu.',
          );
        await widget.service.selectLanServer(candidate);
        if (mounted) Navigator.of(context).pop(true);
      } else {
        final result = await ServerAccountService.testLanServer(candidate);
        if (mounted)
          setState(() {
            tested = result;
            message = 'Health API sesuai. Ini membuktikan koneksi, bukan identitas atau keamanan server. Anda boleh menyimpan setelah memastikan alamat milik server tepercaya.';
          });
      }
    } catch (e) {
      if (mounted)
        setState(() {
          tested = null;
          message = e.toString().replaceFirst('Exception: ', '');
        });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Atur server LAN'),
        automaticallyImplyLeading: !busy,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Alamat API laptop',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 22),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: address,
                    enabled: !busy,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Alamat API LAN lengkap',
                      hintText: 'http://192.168.1.5:8000/api/v1',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {
                      tested = null;
                      confirmed = false;
                      message = '';
                    }),
                  ),
                  const SizedBox(height: 16),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: confirmed,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => confirmed = v ?? false),
                    title: const Text(
                      'Saya memastikan ini alamat server yang saya percaya dan memahami risiko HTTP LAN.',
                    ),
                  ),
                  if (busy) const LinearProgressIndicator(),
                  if (message.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: SelectableText(message),
                    ),
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => execute(false),
                    icon: const Icon(Icons.network_check),
                    label: const Text('Tes koneksi'),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed:
                    busy || !confirmed || tested != address.text.trim()
                        ? null
                        : () => execute(true),
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Simpan alamat server'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
