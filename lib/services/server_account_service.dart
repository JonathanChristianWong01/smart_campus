import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Tokens are memory-only; never written to preferences/logs. No offline authority.
class ServerAccountService {
  static const buildBase = String.fromEnvironment('CAMPUS_API_URL');
  static const allowLan = bool.fromEnvironment('CAMPUS_ALLOW_LAN_HTTP');
  String? _token;
  Map<String, dynamic>? user;
  Map<String, dynamic> draft = {};
  bool pending = false;
  bool _syncing = false;
  String get _key =>
      'campus_server_profile_v1:${Uri.encodeComponent(base)}:${user!['id']}';
  static const serverPreferenceKey = 'campus_selected_lan_api_v1';
  String _base = buildBase;
  String get base => _base;
  Future<void>? _initializing;
  bool _changingServer = false;
  int _requests = 0;
  Future<void> initialize() => _initializing ??= _loadServer();
  Future<void> _loadServer() async {
    final p = await SharedPreferences.getInstance();
    final saved = p.getString(serverPreferenceKey);
    if (saved != null) {
      // Keep invalid saved value visible for repair; every API call validates it and fails closed.
      _base = saved;
    }
  }

  static String normalizeLanAddress(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.path != '/api/v1' ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw Exception(
        'Alamat harus http(s)://IP-LAN:port/api/v1, tanpa slash akhir, akun, query atau fragment.',
      );
    }
    final parts = uri.host.split('.');
    final octets = parts.map(int.tryParse).toList();
    final valid =
        parts.length == 4 &&
            List.generate(
              parts.length,
                  (i) =>
              RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(parts[i]) &&
                  octets[i] != null &&
                  octets[i]! >= 0 &&
                  octets[i]! <= 255,
            ).every((v) => v);
    final private =
        valid &&
            (octets[0] == 10 ||
                (octets[0] == 172 && octets[1]! >= 16 && octets[1]! <= 31) ||
                (octets[0] == 192 && octets[1] == 168));
    if (!private)
      throw Exception(
        'Gunakan IPv4 LAN privat: 10.x.x.x, 172.16–31.x.x atau 192.168.x.x. Bukan localhost, 0.0.0.0, IP publik, atau nama domain.',
      );
    return uri.toString();
  }

  static Future<String> testLanServer(String input) async {
    final address = normalizeLanAddress(input);
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse('$address/health'));
      request.followRedirects = false;
      request.headers['Accept'] = 'application/json';
      // No Authorization, password, account data or cookies sent to candidate server.
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200)
        throw Exception(
          'Health HTTP ${response.statusCode}. Periksa proyek Laravel dan route /api/v1/health.',
        );
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 8),
      )) {
        if (bytes.length + chunk.length > 16384)
          throw Exception('Respons health terlalu besar.');
        bytes.addAll(chunk);
      }
      final data = jsonDecode(utf8.decode(bytes));
      if (data is! Map ||
          data['status'] != 'ok' ||
          data['service'] != 'Smart Campus API') {
        throw Exception(
          'Respons bukan health Smart Campus API yang diharapkan.',
        );
      }
      return address;
    } on TimeoutException {
      throw Exception(
        'Tes koneksi timeout. Periksa IP, Laravel --host=0.0.0.0, jaringan dan firewall privat.',
      );
    } finally {
      client.close();
    }
  }

  Future<void> selectLanServer(String input) async {
    await initialize();
    if (_changingServer ||
        _requests != 0 ||
        _syncing ||
        user != null ||
        _token != null) {
      throw Exception(
        'Tunggu proses selesai dan logout dahulu sebelum mengganti server.',
      );
    }
    _changingServer = true;
    try {
      final address = await testLanServer(input);
      final p = await SharedPreferences.getInstance();
      if (!await p.setString(serverPreferenceKey, address))
        throw Exception(
          'Alamat tidak berhasil disimpan. Server aktif tidak diganti.',
        );
      _base = address;
      _token = null;
      user = null;
      draft = {};
      pending = false;
      _libraryKeys.clear();
      // Old per-server profile drafts and downloads remain on device, not uploaded.
    } finally {
      _changingServer = false;
    }
  }

  void _check() {
    normalizeLanAddress(base);
  }

  Future<dynamic> call(
      String method,
      String path, [
        Map<String, dynamic>? body,
      ]) async {
    await initialize();
    if (_changingServer) throw Exception('Pergantian server sedang diproses.');
    _requests++;
    try {
      return await _callCurrent(method, path, body);
    } finally {
      _requests--;
    }
  }

  Future<dynamic> _callCurrent(
      String method,
      String path, [
        Map<String, dynamic>? body,
      ]) async {
    _check();
    final request = http.Request(method, Uri.parse('$base$path'));
    request.followRedirects = false;
    request.headers.addAll({
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (_token != null) 'Authorization': 'Bearer $_token',
    });
    if (body != null) request.body = jsonEncode(body);
    final client = http.Client();
    try {
      final streamed = await client
          .send(request)
          .timeout(const Duration(seconds: 20));
      final response = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 20));
      dynamic data;
      try {
        data = jsonDecode(response.body);
      } catch (_) {
        throw Exception('Respons server bukan JSON. Periksa alamat API.');
      }
      if (response.statusCode == 401) {
        if (_token != null) {
          _token = null;
          throw Exception(
            'Sesi berakhir/akses ditolak. Login ulang. Draf lokal tetap ada.',
          );
        }
      }
      if (response.statusCode >= 400) {
        final errors = data is Map ? data['errors'] : null;
        final details = errors is Map
            ? errors.values.expand((v) => v is List ? v : [v]).join(' ')
            : '';
        throw Exception(
          details.isNotEmpty
              ? details
              : 'Permintaan ditolak (${response.statusCode}). Periksa akun/status atau koneksi server.',
        );
      }
      return data;
    } on TimeoutException {
      throw Exception(
        'Server tidak merespons. Data lokal belum tentu tersinkron.',
      );
    } finally {
      client.close();
    }
  }

  Future<void> login(String login, String password) async {
    await initialize();
    if (_changingServer) throw Exception('Pergantian server sedang diproses.');
    _requests++;
    try {
      await _loginCurrent(login, password);
    } finally {
      _requests--;
    }
  }

  Future<void> _loginCurrent(String login, String password) async {
    final data = await call('POST', '/login', {
      'login': login.trim(),
      'password': password,
      'device_name': 'Smart Campus Flutter',
    });
    _token = data['token'] as String;
    user = Map<String, dynamic>.from(data['user'] as Map);
    try {
      final p = await SharedPreferences.getInstance();
      final saved = p.getString(_key);
      if (saved != null) {
        final local = jsonDecode(saved) as Map;
        draft = Map<String, dynamic>.from(local['draft'] as Map);
        pending = local['pending'] == true;
        if (!pending) {
          draft = _profile(user!);
          await _persist();
        }
      } else {
        draft = _profile(user!);
        pending = false;
        await _persist();
      }
    } catch (_) {
      _token = null;
      user = null;
      rethrow;
    }
  }

  // Laravel/PHP serializes an empty profile array as [], not {}.
  // Only empty lists are accepted as an empty object; other shapes fail closed.
  Map<String, dynamic> _profileObject(dynamic value) {
    if (value == null || (value is List && value.isEmpty)) {
      return <String, dynamic>{};
    }
    if (value is Map) return Map<String, dynamic>.from(value);
    throw Exception(
      'Format profil server tidak valid. Data lokal tidak dihapus.',
    );
  }

  Map<String, dynamic> _profile(Map<String, dynamic> u) => {
    'name': u['name'] ?? '',
    ..._profileObject(u['profile']),
  };
  Future<void> _persist() async {
    final p = await SharedPreferences.getInstance();
    if (!await p.setString(
      _key,
      jsonEncode({
        'draft': draft,
        'pending': pending,
        'saved_at': DateTime.now().toIso8601String(),
      }),
    ))
      throw Exception('Salinan lokal gagal disimpan.');
  }

  Future<void> saveLocal(Map<String, dynamic> value) async {
    if (user == null) throw Exception('Login server diperlukan.');
    if (_syncing)
      throw Exception('Sinkronisasi sedang berjalan; tunggu dahulu.');
    final old = draft;
    final oldPending = pending;
    draft = Map<String, dynamic>.from(value);
    pending = true;
    try {
      await _persist();
    } catch (_) {
      draft = old;
      pending = oldPending;
      rethrow;
    }
  }

  Future<void> sync() async {
    if (_syncing) throw Exception('Sinkronisasi sedang berjalan.');
    if (user == null || _token == null)
      throw Exception(
        'Login online diperlukan untuk sinkronisasi. Draf tetap disimpan.',
      );
    _syncing = true;
    try {
      if (pending) {
        final result = await call('PATCH', '/profile', {
          'name': draft['name'],
          'profile': {
            for (final k in ['nim', 'skills', 'bio']) k: draft[k] ?? '',
          },
        });
        user = Map<String, dynamic>.from(result['user'] as Map);
        draft = _profile(user!);
        pending = false;
        try {
          await _persist();
        } catch (_) {
          pending = true;
          rethrow;
        }
      } else {
        final result = await call('GET', '/me');
        user = Map<String, dynamic>.from(result['user'] as Map);
        draft = _profile(user!);
        await _persist();
      }
    } finally {
      _syncing = false;
    }
  }

  String get learningScope {
    if (user == null) throw Exception('Login diperlukan.');
    return 'learning_draft_v1:${Uri.encodeComponent(base)}:${user!['id']}';
  }

  Future<void> uploadLearning(
      int itemId,
      File file, {
        int? submissionId,
      }) async {
    _check();
    if (_token == null) throw Exception('Login ulang diperlukan.');
    if (await file.length() > 20 * 1024 * 1024)
      throw Exception('Berkas maksimal 20 MB.');
    final ext = file.path.split('.').last.toLowerCase();
    if (!['pdf', 'docx', 'pptx', 'txt', 'jpg', 'jpeg', 'png'].contains(ext))
      throw Exception('Format berkas tidak didukung.');
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$base/learning/items/$itemId/files'),
    );
    request.followRedirects = false;
    request.headers.addAll({
      'Accept': 'application/json',
      'Authorization': 'Bearer $_token',
    });
    if (submissionId != null) request.fields['submission_id'] = '$submissionId';
    request.files.add(await http.MultipartFile.fromPath('file', file.path));
    final client = http.Client();
    try {
      final stream = await client
          .send(request)
          .timeout(const Duration(seconds: 120));
      final response = await http.Response.fromStream(stream)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 201)
        throw Exception(
          'Upload ditolak (${response.statusCode}). Periksa izin, ukuran, tenggat dan batas lima lampiran. Jangan ulang terus: server mungkin sudah menerima jika koneksi terputus.',
        );
    } finally {
      client.close();
    }
  }

  Future<File> downloadLearning(Map<String, dynamic> metadata) async {
    _check();
    if (_token == null) throw Exception('Login ulang diperlukan.');
    final id = metadata['id'];
    final size = metadata['size'];
    final hash = metadata['sha256'];
    if (id is! int ||
        size is! int ||
        size < 0 ||
        size > 20 * 1024 * 1024 ||
        hash is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash))
      throw Exception('Metadata lampiran tidak valid.');
    final client = http.Client();
    try {
      final request = http.Request(
        'GET',
        Uri.parse('$base/learning/files/$id'),
      );
      request.followRedirects = false;
      request.headers.addAll({
        'Accept': 'application/octet-stream',
        'Authorization': 'Bearer $_token',
      });
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200)
        throw Exception('Unduh ditolak (${response.statusCode}).');
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 30),
      )) {
        if (bytes.length + chunk.length > 20 * 1024 * 1024)
          throw Exception('Ukuran unduhan melebihi batas.');
        bytes.addAll(chunk);
      }
      if (bytes.length != size || sha256.convert(bytes).toString() != hash)
        throw Exception(
          'Integritas lampiran tidak cocok. Berkas tidak disimpan.',
        );
      final raw = '${metadata['original_name'] ?? 'lampiran'}';
      final name = raw.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final dir = await getApplicationDocumentsDirectory();
      final namespace = sha256.convert(utf8.encode(learningScope)).toString();
      final folder = Directory('${dir.path}/server_learning/$namespace');
      await folder.create(recursive: true);
      final target = File('${folder.path}/${id}_$name');
      await target.writeAsBytes(bytes, flush: true);
      return target;
    } finally {
      client.close();
    }
  }

  final Map<String, String> _libraryKeys = {};
  String _libraryKey(String signature) => _libraryKeys.putIfAbsent(
    signature,
        () => List.generate(
      16,
          (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join(),
  );
  Future<dynamic> libraryWrite(
      String method,
      String path,
      Map<String, dynamic> body,
      ) async {
    final identity = learningScope;
    final sig = '$identity|$method|$path|${jsonEncode(body)}';
    final key = _libraryKey(sig);
    final result = await call(method, path, {...body, 'request_key': key});
    if (identity != learningScope) throw Exception('Akun berubah. Muat ulang.');
    _libraryKeys.remove(sig);
    return result;
  }

  Future<void> uploadLibrary(String kind, int target, File file) async {
    _check();
    if (_token == null) throw Exception('Login ulang diperlukan.');
    final identity = learningScope;
    final cover = kind == 'cover';
    if (!cover && kind != 'proof') throw Exception('Jenis berkas tidak valid.');
    final length = await file.length();
    final max = (cover ? 20 : 5) * 1024 * 1024;
    if (length <= 0 || length > max)
      throw Exception('Batas sampul 20 MB, bukti 5 MB.');
    final ext = file.path.split('.').last.toLowerCase();
    if (!(cover ? ['jpg', 'jpeg', 'png'] : ['jpg', 'jpeg', 'png', 'pdf'])
        .contains(ext))
      throw Exception('Format berkas tidak didukung.');
    final hash = sha256.convert(await file.readAsBytes()).toString();
    final sig = '$identity|$kind|$target|$hash';
    final key = _libraryKey(sig);
    final req = http.MultipartRequest('POST', Uri.parse('$base/library/files'));
    req.followRedirects = false;
    req.headers.addAll({
      'Accept': 'application/json',
      'Authorization': 'Bearer $_token',
    });
    req.fields.addAll({
      'request_key': key,
      'kind': kind,
      cover ? 'book_id' : 'loan_id': '$target',
    });
    req.files.add(await http.MultipartFile.fromPath('file', file.path));
    final client = http.Client();
    try {
      final stream = await client
          .send(req)
          .timeout(const Duration(seconds: 120));
      final response = await http.Response.fromStream(stream)
          .timeout(const Duration(seconds: 30));
      dynamic data;
      try {
        data = jsonDecode(response.body);
      } catch (_) {
        throw Exception(
          'Respons upload bukan JSON. Jangan ubah berkas saat retry.',
        );
      }
      if (response.statusCode != 200) {
        final errors = data is Map ? data['errors'] : null;
        throw Exception(
          errors is Map
              ? errors.values.expand((v) => v is List ? v : [v]).join(' ')
              : 'Upload ditolak (${response.statusCode}).',
        );
      }
      if (identity != learningScope)
        throw Exception('Akun berubah. Muat ulang.');
      _libraryKeys.remove(sig);
    } finally {
      client.close();
    }
  }

  Future<File> downloadLibrary(Map<String, dynamic> metadata) async {
    _check();
    final identity = learningScope;
    if (_token == null) throw Exception('Login ulang diperlukan.');
    final id = metadata['id'];
    final size = metadata['size'];
    final hash = metadata['sha256'];
    if (id is! int ||
        size is! int ||
        size < 0 ||
        size > 20 * 1024 * 1024 ||
        hash is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash))
      throw Exception('Metadata lampiran tidak valid.');
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse('$base/library/files/$id'));
      request.followRedirects = false;
      request.headers.addAll({
        'Accept': 'application/octet-stream',
        'Authorization': 'Bearer $_token',
      });
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200)
        throw Exception('Unduh ditolak (${response.statusCode}).');
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 30),
      )) {
        if (bytes.length + chunk.length > 20 * 1024 * 1024)
          throw Exception('Ukuran unduhan melebihi batas.');
        bytes.addAll(chunk);
      }
      if (bytes.length != size || sha256.convert(bytes).toString() != hash)
        throw Exception(
          'Integritas lampiran tidak cocok. Berkas tidak disimpan.',
        );
      if (identity != learningScope)
        throw Exception('Akun berubah. Unduhan tidak disimpan.');
      final raw =
          'pustaka.${metadata['mime'] == 'application/pdf'
          ? 'pdf'
          : metadata['mime'] == 'image/png'
          ? 'png'
          : 'jpg'}';
      final name = raw.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final dir = await getApplicationDocumentsDirectory();
      final namespace = sha256.convert(utf8.encode(identity)).toString();
      final folder = Directory('${dir.path}/server_library/$namespace');
      await folder.create(recursive: true);
      final target = File('${folder.path}/${id}_$name');
      await target.writeAsBytes(bytes, flush: true);
      return target;
    } finally {
      client.close();
    }
  }

  Future<void> logout() async {
    try {
      if (_token != null) await call('POST', '/logout');
    } finally {
      _token = null;
      user = null;
      draft = {};
      pending = false;
    }
  }
}
