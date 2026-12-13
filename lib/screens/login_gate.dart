import 'package:flutter/material.dart';

import '../services/storage_service.dart';
import '../services/campus_auth_api.dart';
import '../services/server_account_service.dart';
import 'legacy_local_login_gate.dart';
import 'home_shell.dart';
import 'server_lan_settings_screen.dart';

String _error(Object e) => e.toString().replaceFirst('Exception: ', '');

class LoginGate extends StatefulWidget {
  const LoginGate({super.key, required this.storage, this.api});
  final StorageService storage;
  final CampusAuthApi? api;
  @override
  State<LoginGate> createState() => _LoginGateState();
}

class _LoginGateState extends State<LoginGate> with WidgetsBindingObserver {
  final service = ServerAccountService();
  final login = TextEditingController(), password = TextEditingController();
  final fields = {
    for (final k in ['name', 'nim', 'skills', 'bio'])
      k: TextEditingController(),
  };
  bool busy = false;
  bool hidePassword = true;
  bool? needsAdmin;
  bool checkingSetup = false;
  String message = '';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    startServerSettings();
  }

  Future<void> startServerSettings() async {
    try {
      await service.initialize();
      await refreshSetup();
    } catch (e) {
      if (mounted) setState(() => message = _error(e));
    }
  }

  Future<void> configureServer() async {
    if (busy || checkingSetup) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ServerLanSettingsScreen(service: service),
      ),
    );
    if (!mounted) return;
    if (changed == true) {
      password.clear();
      needsAdmin = null;
      setState(
            () => message = 'Alamat server tersimpan. Login dengan akun pada server yang dipilih. Data lokal lama tetap terpisah.',
      );
      await refreshSetup();
    } else {
      setState(() {});
    }
  }

  Future<void> refreshSetup() async {
    if (checkingSetup) return;
    setState(() => checkingSetup = true);
    try {
      final result = await service.call('GET', '/setup/status');
      if (mounted) setState(() => needsAdmin = result['needs_admin'] == true);
    } catch (_) {
      if (mounted) setState(() => needsAdmin = null);
    } finally {
      if (mounted) setState(() => checkingSetup = false);
    }
  }

  Future<void> setupAdmin() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _Register(service: service, setup: true),
      ),
    );
    await refreshSetup();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    login.dispose();
    password.dispose();
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void populate() {
    for (final e in fields.entries) {
      e.value.text = '${service.draft[e.key] ?? ''}';
    }
  }

  Future<void> action(Future<void> Function() run) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await run();
    } catch (e) {
      if (mounted) setState(() => message = _error(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // Resume retries only the saved draft, never unsaved editor contents.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        service.user != null &&
        service.pending &&
        !busy) {
      action(() async {
        await service.sync();
        message = 'Draf profil tersinkron. Isi editor yang belum disimpan tidak diubah.';
      });
    }
  }

  Future<void> openServerHome() async {
    if (!mounted || service.user == null || service.pending) return;
    // Only called after a successful server response, never from a failed sync.
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HomeShell(
          storage: widget.storage,
          serverUser: Map<String, dynamic>.from(service.user!),
          serverApi: service,
        ),
      ),
    );
  }

  Future<void> register() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => _Register(service: service)),
    );
  }

  Future<void> pendingUsers() async {
    final result = await service.call('GET', '/admin/users?status=pending');
    final rows = (result['data'] as List).cast<Map>();
    if (!mounted) return;
    final selected = await showDialog<int>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Akun pending — halaman pertama'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (rows.isEmpty)
                  const Text('Tidak ada akun pending pada halaman ini.'),
                for (final u in rows)
                  ListTile(
                    title: Text('${u['name']} (${u['username']})'),
                    subtitle: Text('${u['role']}'),
                    trailing: TextButton(
                      child: const Text('Setujui'),
                      onPressed: () => Navigator.pop(dialog, u['id'] as int),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
    if (selected != null) {
      await service.call('PATCH', '/admin/users/$selected/status', {
        'status': 'active',
      });
      message = 'Persetujuan tersimpan di server. Buka daftar lagi untuk akun berikutnya.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = service.user;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          user == null ? 'SMART CAMPUS' : 'Akun server — ${user['role']}',
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (user == null) ...[
                    const Icon(
                      Icons.school,
                      size: 64,
                      color: Color(0xff143259),
                    ),
                    const SizedBox(height: 24),
                  ],
                  if (user == null) ...[
                    const Text(
                      'Selamat datang',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text('Masuk untuk mengakses akun kampus Anda.'),
                    const SizedBox(height: 28),
                    AutofillGroup(
                      child: Column(
                        children: [
                          TextField(
                            controller: login,
                            enabled: !busy,
                            autofillHints: const [AutofillHints.username],
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Username atau email',
                              floatingLabelBehavior:
                              FloatingLabelBehavior.always,
                              prefixIcon: Icon(Icons.person_outline),
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 20,
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          TextField(
                            controller: password,
                            enabled: !busy,
                            obscureText: hidePassword,
                            enableSuggestions: false,
                            autocorrect: false,
                            autofillHints: const [AutofillHints.password],
                            decoration: InputDecoration(
                              labelText: 'Password',
                              floatingLabelBehavior:
                              FloatingLabelBehavior.always,
                              prefixIcon: const Icon(Icons.lock_outline),
                              border: const OutlineInputBorder(),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 20,
                              ),
                              suffixIcon: IconButton(
                                tooltip: hidePassword
                                    ? 'Tampilkan password'
                                    : 'Sembunyikan password',
                                onPressed: () => setState(
                                      () => hidePassword = !hidePassword,
                                ),
                                icon: Icon(
                                  hidePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () => action(() async {
                        if (login.text.trim().isEmpty ||
                            password.text.isEmpty) {
                          throw Exception(
                            'Isi username/email dan password.',
                          );
                        }
                        await service.login(login.text, password.text);
                        password.clear();
                        populate();
                        message = service.pending
                            ? 'Ada draf lokal menunggu sinkronisasi.'
                            : 'Berhasil masuk ke akun server.';
                      }),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                      ),
                      child: Text(busy ? 'Memproses…' : 'Masuk'),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: busy ? null : register,
                      child: const Text('Daftar Mahasiswa / Dosen'),
                    ),
                    if (needsAdmin == true) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: busy ? null : setupAdmin,
                        icon: const Icon(Icons.admin_panel_settings_outlined),
                        label: const Text('Siapkan Admin pertama'),
                      ),
                      const Text(
                        'Memerlukan kode rahasia dari pengelola server.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 20),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Info koneksi & penyimpanan'),
                      children: [
                        SelectableText(
                          'API aktif: ${service.base.isEmpty ? 'Belum diatur' : service.base}',
                        ),
                        FilledButton.icon(
                          onPressed: busy || checkingSetup
                              ? null
                              : configureServer,
                          icon: const Icon(Icons.settings_ethernet),
                          label: const Text('Atur server LAN'),
                        ),
                        TextButton(
                          onPressed: checkingSetup ? null : refreshSetup,
                          child: Text(
                            checkingSetup
                                ? 'Memeriksa…'
                                : 'Periksa status server',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => LegacyLocalLoginGate(
                            storage: widget.storage,
                            api: widget.api,
                          ),
                        ),
                      ),
                      child: const Text('Buka data lokal lama'),
                    ),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xffe8eef6),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.account_circle_outlined,
                            size: 40,
                            color: Color(0xff143259),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '${user['name']}',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '@${user['username']}',
                            style: const TextStyle(fontSize: 15, height: 1.4),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              Chip(
                                label: Text('${user['role']}'),
                                visualDensity: VisualDensity.compact,
                              ),
                              Chip(
                                avatar: Icon(
                                  service.pending
                                      ? Icons.schedule
                                      : Icons.cloud_done_outlined,
                                  size: 18,
                                ),
                                label: Text(
                                  service.pending
                                      ? 'Menunggu sinkronisasi'
                                      : 'Salinan profil tersedia',
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),
                    const Text(
                      'Profil saya',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Perbarui informasi, lalu simpan perubahan.',
                      style: TextStyle(height: 1.5),
                    ),
                    const SizedBox(height: 24),
                    for (final e in fields.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              {
                                'name': 'Nama lengkap',
                                'nim': 'NIM',
                                'skills': 'Skill',
                                'bio': 'Bio',
                              }[e.key]!,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: e.value,
                              enabled: !busy,
                              maxLength: e.key == 'bio'
                                  ? 2000
                                  : e.key == 'skills'
                                  ? 1000
                                  : e.key == 'nim'
                                  ? 40
                                  : 160,
                              minLines: e.key == 'bio' ? 4 : 1,
                              maxLines: e.key == 'bio' ? 8 : 1,
                              textCapitalization: e.key == 'name'
                                  ? TextCapitalization.words
                                  : TextCapitalization.sentences,
                              decoration: InputDecoration(
                                // External labels avoid theme floating-label overlap.
                                filled: true,
                                fillColor: Colors.white,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 18,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: const BorderSide(
                                    color: Color(0xffd6dfeb),
                                  ),
                                ),
                                counterStyle: const TextStyle(
                                  fontSize: 12,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () => action(() async {
                        if (fields['name']!.text.trim().isEmpty) {
                          throw Exception('Nama wajib diisi.');
                        }
                        await service.saveLocal({
                          for (final e in fields.entries)
                            e.key: e.value.text.trim(),
                        });
                        message =
                        'Tersimpan lokal. Menunggu sinkronisasi.';
                        try {
                          await service.sync();
                          message = 'Profil tersimpan lokal dan diterima server MySQL.';
                          await openServerHome();
                        } catch (e) {
                          message =
                          'Draf tersimpan lokal, BELUM tersinkron: ${_error(e)}';
                        }
                      }),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                      ),
                      child: const Text('Simpan & lanjut ke Beranda'),
                    ),
                    const SizedBox(height: 18),
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => action(() async {
                        await service.sync();
                        populate();
                        message = 'Sinkronisasi profil selesai.';
                        await openServerHome();
                      }),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: const Text('Sinkronkan / periksa server'),
                    ),
                    const SizedBox(height: 20),
                    const Divider(),
                    const SizedBox(height: 8),
                    if (user['role'] == 'admin')
                      TextButton(
                        onPressed: busy ? null : () => action(pendingUsers),
                        child: const Text('Persetujuan akun server'),
                      ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => action(() async {
                        await service.logout();
                        password.clear();
                        message = 'Sesi lokal dibuang. Draf profil tetap tersimpan per akun.';
                      }),
                      child: const Text('Keluar akun server'),
                    ),
                    const SizedBox(height: 16),
                    const ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text('Tentang penyimpanan profil'),
                      children: [
                        Padding(
                          padding: EdgeInsets.only(bottom: 16),
                          child: Text(
                            'Nama, NIM, skill, dan bio memiliki salinan lokal dan dapat disinkronkan ke server. Status salinan tersedia mengacu pada respons terakhir, bukan koneksi real-time. KRS, Presensi, Nilai, foto dan materi belum disinkronkan. Fitur lama tetap terpisah di mode lokal.',
                            style: TextStyle(height: 1.5),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (busy) const LinearProgressIndicator(),
                  if (message.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: SelectableText(message),
                    ),
                  const SizedBox(height: 12),
                  if (user != null)
                    const Text(
                      'Token hanya di memori; login ulang setelah aplikasi ditutup. Draf profil lokal bukan cadangan terenkripsi.',
                      style: TextStyle(fontSize: 12),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Register extends StatefulWidget {
  const _Register({required this.service, this.setup = false});
  final bool setup;
  final ServerAccountService service;
  @override
  State<_Register> createState() => _RegisterState();
}

class _RegisterState extends State<_Register> {
  final values = {
    for (final k in [
      'name',
      'email',
      'username',
      'password',
      'password_confirmation',
      'setup_code',
    ])
      k: TextEditingController(),
  };
  String role = 'Mahasiswa', message = '';
  bool busy = false, done = false;
  final formKey = GlobalKey<FormState>();
  final shown = <String, bool>{};
  @override
  void dispose() {
    for (final c in values.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !(formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await widget.service.call(
        'POST',
        widget.setup ? '/setup/admin' : '/register',
        {
          if (!widget.setup) 'role': role,
          for (final e in values.entries)
            if (widget.setup || e.key != 'setup_code')
              e.key: e.key.startsWith('password')
                  ? e.value.text
                  : e.value.text.trim(),
        },
      );
      values['password']!.clear();
      values['password_confirmation']!.clear();
      values['setup_code']!.clear();
      if (mounted)
        setState(() {
          done = true;
          message = widget.setup
              ? 'Admin pertama tersimpan di database. Kembali dan login.'
              : 'Akun tersimpan di database server. Menunggu persetujuan Admin.';
        });
    } catch (e) {
      if (mounted) setState(() => message = _error(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  static const labels = {
    'name': 'Nama lengkap',
    'email': 'Email',
    'username': 'Username',
    'password': 'Password',
    'password_confirmation': 'Konfirmasi password',
    'setup_code': 'Kode penyiapan server',
  };
  static const icons = {
    'name': Icons.badge_outlined,
    'email': Icons.mail_outline,
    'username': Icons.person_outline,
    'password': Icons.lock_outline,
    'password_confirmation': Icons.lock_outline,
    'setup_code': Icons.key_outlined,
  };
  String? validate(String key, String? input) {
    final value = input ?? '';
    if (value.trim().isEmpty) return '${labels[key]} wajib diisi.';
    if (key == 'email' &&
        (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim()) ||
            value.trim().length > 254))
      return 'Masukkan alamat email yang valid.';
    if (key == 'username' &&
        !RegExp(r'^[a-zA-Z0-9_.-]{3,40}$').hasMatch(value.trim()))
      return 'Gunakan 3–40 huruf, angka, titik, _ atau -.';
    if (key == 'name' && value.trim().length > 160)
      return 'Nama maksimal 160 karakter.';
    if (key.startsWith('password') && (value.length < 8 || value.length > 128))
      return 'Password harus 8–128 karakter.';
    if (key == 'password_confirmation' && value != values['password']!.text)
      return 'Konfirmasi password tidak sama.';
    if (key == 'setup_code' && value.trim().length > 256)
      return 'Kode penyiapan tidak valid.';
    return null;
  }

  Widget field(String key) {
    final secret = key.startsWith('password') || key == 'setup_code';
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            labels[key]!,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 9),
          TextFormField(
            controller: values[key],
            enabled: !busy,
            validator: (v) => validate(key, v),
            obscureText: secret && !(shown[key] ?? false),
            enableSuggestions: !secret,
            autocorrect: false,
            keyboardType: key == 'email'
                ? TextInputType.emailAddress
                : TextInputType.text,
            textCapitalization: key == 'name'
                ? TextCapitalization.words
                : TextCapitalization.none,
            textInputAction: key == 'password_confirmation' && !widget.setup
                ? TextInputAction.done
                : TextInputAction.next,
            autofillHints: key == 'name'
                ? [AutofillHints.name]
                : key == 'email'
                ? [AutofillHints.email]
                : key == 'username'
                ? [AutofillHints.newUsername]
                : key.startsWith('password')
                ? [AutofillHints.newPassword]
                : null,
            decoration: InputDecoration(
              hintText: key == 'password'
                  ? 'Minimal 8 karakter'
                  : key == 'password_confirmation'
                  ? 'Ketik ulang password'
                  : null,
              filled: true,
              fillColor: Colors.white,
              prefixIcon: Icon(icons[key], size: 22),
              suffixIcon: secret
                  ? IconButton(
                tooltip: (shown[key] ?? false)
                    ? 'Sembunyikan'
                    : 'Tampilkan',
                onPressed: busy
                    ? null
                    : () => setState(
                      () => shown[key] = !(shown[key] ?? false),
                ),
                icon: Icon(
                  (shown[key] ?? false)
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 22,
                ),
              )
                  : null,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 18,
              ),
              errorMaxLines: 3,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xffd6dfeb)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.setup ? 'Admin pertama' : 'Buat akun')),
    body: SafeArea(
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Form(
              key: formKey,
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (done) ...[
                      const SizedBox(height: 24),
                      const Icon(
                        Icons.check_circle_outline,
                        size: 64,
                        color: Color(0xff23734b),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        widget.setup
                            ? 'Admin berhasil dibuat'
                            : 'Pendaftaran terkirim',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(height: 1.5),
                      ),
                      const SizedBox(height: 28),
                      FilledButton(
                        onPressed: () => Navigator.pop(context),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                        ),
                        child: const Text('Kembali ke login'),
                      ),
                    ] else ...[
                      Container(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xffe8eef6),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(
                            widget.setup
                                ? Icons.admin_panel_settings_outlined
                                : Icons.person_add_alt_outlined,
                            size: 32,
                            color: const Color(0xff143259),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        widget.setup
                            ? 'Siapkan Admin pertama'
                            : 'Daftar Smart Campus',
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        widget.setup
                            ? 'Khusus pengelola server yang belum memiliki Admin. Siapkan kode penyiapan rahasia.'
                            : 'Lengkapi data Anda. Akun Mahasiswa dan Dosen memerlukan persetujuan Admin.',
                        style: const TextStyle(height: 1.5),
                      ),
                      const SizedBox(height: 28),
                      for (final key in values.keys.where(
                            (k) => widget.setup || k != 'setup_code',
                      ))
                        field(key),
                      if (!widget.setup) ...[
                        const Text(
                          'Daftar sebagai',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 9),
                        DropdownButtonFormField<String>(
                          initialValue: role,
                          isExpanded: true,
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: Colors.white,
                            prefixIcon: const Icon(Icons.school_outlined),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 18,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(
                                color: Color(0xffd6dfeb),
                              ),
                            ),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'Mahasiswa',
                              child: Text('Mahasiswa'),
                            ),
                            DropdownMenuItem(
                              value: 'Dosen',
                              child: Text('Dosen'),
                            ),
                          ],
                          onChanged: busy
                              ? null
                              : (v) => setState(() => role = v!),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Role dan status akun akan diverifikasi oleh server.',
                          style: TextStyle(fontSize: 12, height: 1.4),
                        ),
                      ],
                      const SizedBox(height: 28),
                      FilledButton(
                        onPressed: busy ? null : submit,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          busy
                              ? 'Mengirim…'
                              : widget.setup
                              ? 'Buat Admin pertama'
                              : 'Daftar akun',
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (busy) const LinearProgressIndicator(),
                      if (message.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: SelectableText(
                            message,
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onErrorContainer,
                              height: 1.4,
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: busy ? null : () => Navigator.pop(context),
                        child: const Text('Sudah punya akun? Masuk'),
                      ),
                      const SizedBox(height: 12),
                      const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.lock_outline, size: 16),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Memerlukan koneksi server. Password tidak disimpan dalam draf lokal.',
                              style: TextStyle(fontSize: 12, height: 1.5),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
