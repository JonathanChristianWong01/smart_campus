import 'dart:io';
import 'package:flutter/material.dart';

/// Same photo rendering for all roles. Never reads/changes role permissions.
class CampusProfileAvatar extends StatelessWidget {
  const CampusProfileAvatar(
      {super.key, required this.name, this.photoPath, this.size = 40});
  final String name;
  final String? photoPath;
  final double size;
  String get initials {
    final words =
    name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    return words.take(2).map((w) => w.characters.first).join().toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    Widget fallback() => Container(
      key: const ValueKey('profile-avatar-initials'),
      alignment: Alignment.center,
      color: const Color(0xffe8eef6),
      child: Text(initials,
          style: TextStyle(
              fontSize: size * .32,
              fontWeight: FontWeight.w700,
              color: const Color(0xff143259))),
    );
    final path = photoPath?.trim() ?? '';
    return Semantics(
      label: 'Foto profil $name',
      image: true,
      child: SizedBox(
        width: size,
        height: size,
        child: ClipOval(
            child: path.isEmpty
                ? fallback()
                : Image.file(
              File(path),
              key: ValueKey('profile-photo-$path'),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, error, stack) => fallback(),
            )),
      ),
    );
  }
}

class AccountIdentityHeader extends StatefulWidget {
  const AccountIdentityHeader(
      {super.key,
        required this.user,
        required this.loadProfile,
        required this.onOpen});
  final Map<String, dynamic> user;
  final Future<Map<String, dynamic>> Function() loadProfile;
  final Future<void> Function() onOpen;
  @override
  State<AccountIdentityHeader> createState() => _AccountIdentityHeaderState();
}

class _AccountIdentityHeaderState extends State<AccountIdentityHeader>
    with WidgetsBindingObserver {
  Map<String, dynamic> _profile = {};
  int _request = 0;
  bool _opening = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    _request++;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AccountIdentityHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user['id'] != widget.user['id']) {
      _profile = {};
      _refresh();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final request = ++_request;
    try {
      final profile = await widget.loadProfile();
      if (!mounted || request != _request) return;
      final path = profile['photo']?.toString().trim() ?? '';
      // Profile edits can replace the bytes at the same local filename.
      if (path.isNotEmpty) await FileImage(File(path)).evict();
      if (mounted && request == _request) setState(() => _profile = profile);
    } catch (_) {
      // Account name/role remain usable even if profile storage cannot be read.
    }
  }

  Future<void> _open() async {
    if (_opening) return;
    _opening = true;
    try {
      await widget.onOpen();
    } finally {
      _opening = false;
      if (mounted) await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileName = (_profile['name'] ?? '').toString().trim();
    final name = profileName.isEmpty
        ? '${widget.user['username'] ?? 'Akun'}'
        : profileName;
    final role = widget.user['role'] == 'admin'
        ? 'Admin'
        : '${widget.user['role'] ?? ''}';
    return Tooltip(
      message: 'Buka Profil & akademik',
      child: InkWell(
        onTap: _open,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            CampusProfileAvatar(
                name: name, photoPath: _profile['photo']?.toString(), size: 36),
            const SizedBox(width: 9),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                      const SizedBox(height: 2),
                      Text('$role • Profil',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 10,
                              height: 1.2,
                              fontWeight: FontWeight.w400,
                              color: Color(0xffc3d1e8))),
                    ])),
          ]),
        ),
      ),
    );
  }
}
