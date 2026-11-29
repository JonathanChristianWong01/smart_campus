import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import '../data/curriculum_data.dart';
import '../services/campus_auth_api.dart';
import '../services/local_academic_store.dart';
import '../utils/presensi_room_groups.dart';
import '../widgets/account_identity_header.dart';
import '../utils/academic_gpa.dart';

class ProfileAcademicScreen extends StatefulWidget {
  const ProfileAcademicScreen(
      {super.key, required this.api, this.initialSection, this.store});
  final CampusAuthApi api;
  final String? initialSection;

  /// Optional test dependency; normal screens use the local account service.
  final LocalAcademicStore? store;
  @override
  State<ProfileAcademicScreen> createState() => _ProfileAcademicScreenState();
}

class _ProfileAcademicScreenState extends State<ProfileAcademicScreen> {
  late final LocalAcademicStore store;
  Map<String, dynamic>? data;
  String section = 'Dashboard';
  bool busy = false;
  DateTime attendanceDate = DateUtils.dateOnly(DateTime.now());
  String? error;
  Map get actor => data!['actor'] as Map;
  bool get admin => actor['role'] == 'admin';
  bool get teacher => actor['role'] == 'Dosen';
  List<Map<String, dynamic>> rows(String key) => (data![key] as List)
      .map((r) => Map<String, dynamic>.from(r as Map))
      .toList();
  String user(dynamic id) {
    final users = rows('users').where((u) => u['id'] == id);
    if (users.isEmpty) return 'Akun dihapus/nonaktif';
    final p = data!['profiles']['$id'] as Map?;
    return '${p?['name'] ?? users.first['username']} (${users.first['username']})';
  }

  String studentLabel(int id) {
    final profile = data!['profiles']['$id'] as Map?;
    return '${user(id)} • NIM ${profile?['nim'] ?? 'belum diisi'}';
  }

  int rosterCount(Map c) => rosterIds(c, section == 'Presensi').length;
  List<int> rosterIds(Map c, bool attendance) => ((attendance
      ? (data!['attendanceRosters'] ?? data!['rosters'])
      : data!['rosters'])[c['id']] as List? ??
      [])
      .cast<int>();
  List<Map<String, dynamic>> actionableClasses(bool attendance) =>
      rows('classes')
          .where((c) =>
      admin ||
          c['teacher'] == actor['id'] ||
          (attendance && rosterIds(c, true).isNotEmpty))
          .toList();
  dynamic targetOf(Map r) =>
      (data!['reviewTargets'] as Map?)?[r['id']] ??
          r['requestedTeacher'] ??
          data!['pa']['${r['student']}'];
  bool canReview(Map r) => teacher && targetOf(r) == actor['id'];
  Future<int?> chooseReviewer() async {
    final id = await choose('Pilih Dosen tujuan ACC', {
      for (final u in rows('users').where((u) => u['role'] == 'Dosen'))
        '${u['id']}': user(u['id'])
    });
    return id == null ? null : int.parse(id);
  }

  Future<void> redirect(Map r) async {
    final id = await chooseReviewer();
    if (id != null && mounted)
      await act(() => store.redirectKrs(r['id'] as String, id));
  }

  String course(dynamic code) {
    final mk = kSemuaMataKuliah.where((m) => m.kode == code);
    return mk.isEmpty
        ? '$code'
        : '$code — ${mk.first.nama} (${mk.first.sks} SKS)';
  }

  String classLabel(Map c) =>
      '${course(c['code'])} • ${c['label']} • ${c['term']}';
  String schedule(Map c) {
    const days = [
      '',
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
      'Minggu'
    ];
    final day = int.tryParse('${c['day'] ?? ''}');
    final label =
    day != null && day >= 1 && day <= 7 ? days[day] : 'Hari belum diatur';
    String value(String key, String fallback) {
      final text = '${c[key] ?? ''}'.trim();
      return text.isEmpty ? fallback : text;
    }

    return '$label ${value('start', '—')}–${value('end', '—')} • ${value('room', 'Ruang belum diatur')}';
  }

  @override
  void initState() {
    super.initState();
    section = widget.initialSection == 'Absensi'
        ? 'Presensi'
        : widget.initialSection ?? 'Dashboard';
    store = widget.store ?? LocalAcademicStore(widget.api);
    load();
  }

  Future<void> load() async {
    if (!mounted) return;
    setState(() => busy = true);
    try {
      final d = await store.view();
      if (mounted)
        setState(() {
          data = d;
          error = null;
        });
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> act(Future<void> Function() fn) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await fn();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Data tersimpan lokal.')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
    }
    if (mounted) {
      setState(() => busy = false);
      await load();
    }
  }

  Future<Map<String, String>?> form(
      String title, List<AcademicField> fields) async {
    return Navigator.push<Map<String, String>>(
        context,
        MaterialPageRoute(
            builder: (_) => AcademicForm(title: title, fields: fields)));
  }

  Future<String?> choose(String title, Map<String, String> options) async {
    if (options.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Belum ada pilihan yang tersedia.')));
      return null;
    }
    return showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (c) => SafeArea(
            child: SizedBox(
                height: MediaQuery.sizeOf(c).height * .65,
                child: Column(children: [
                  Padding(
                      padding: const EdgeInsets.all(16),
                      child:
                      Text(title, style: Theme.of(c).textTheme.titleLarge)),
                  Expanded(
                      child: ListView(children: [
                        for (final e in options.entries)
                          ListTile(
                              title: Text(e.value),
                              onTap: () => Navigator.pop(c, e.key))
                      ]))
                ]))));
  }

  Future<void> editProfile(Map u) async {
    final id = u['id'] as int;
    final p = Map<String, dynamic>.from(data!['profiles']['$id'] as Map? ?? {});
    final own = id == actor['id'];
    final personal = own || admin;
    if (!personal) return;
    final fields = <AcademicField>[
      if (personal) ...[
        AcademicField('name',
            u['role'] == 'Dosen' ? 'Nama lengkap & gelar' : 'Nama lengkap',
            initial: p['name'] ?? ''),
        if (u['role'] == 'Mahasiswa') ...[
          AcademicField('nim', 'NIM (wajib)', initial: p['nim'] ?? ''),
          AcademicField('semester', 'Semester (1–14)',
              initial: '${p['semester'] ?? 1}', numeric: true),
          AcademicField(
              'position', 'Jabatan kelas/organisasi (bukan hak akses)',
              initial: p['position'] ?? 'Mahasiswa',
              choices: const {
                'Mahasiswa': 'Mahasiswa',
                'Ketua kelas': 'Ketua kelas',
                'Ketua organisasi': 'Ketua organisasi',
                'Pengurus organisasi': 'Pengurus organisasi',
                'Anggota organisasi': 'Anggota organisasi',
                'Lainnya': 'Lainnya'
              }),
        ],
        if (u['role'] == 'Dosen')
          AcademicField('lecturerId', 'NIDN/NIP/identitas Dosen',
              initial: p['lecturerId'] ?? ''),
        AcademicField('faculty', 'Prodi / fakultas',
            initial: p['faculty'] ?? 'S1 Informatika'),
        AcademicField('skills', 'Skill / keahlian',
            initial: p['skills'] ?? '', lines: 3),
        AcademicField('bio', 'Deskripsi / profil singkat',
            initial: p['bio'] ?? '', lines: 4),
        AcademicField('email', 'Email', initial: p['email'] ?? ''),
        AcademicField('phone', 'Telepon (opsional)', initial: p['phone'] ?? ''),
      ],
    ];
    final values = await form('Edit profil', fields);
    if (values != null && mounted) await act(() => store.profile(id, values));
  }

  Future<void> photo(Map u, bool camera) async {
    try {
      final f = await ImagePicker().pickImage(
          source: camera ? ImageSource.camera : ImageSource.gallery,
          imageQuality: 85,
          maxWidth: 1200);
      if (f == null || !mounted) return;
      final old = Map<String, dynamic>.from(
          data!['profiles']['${u['id']}'] as Map? ?? {});
      if ('${old['name'] ?? ''}'.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Lengkapi profil terlebih dahulu.')));
        return;
      }
      await act(() => store.profile(u['id'] as int, old, photoPath: f.path));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> assignPa() async {
    final student = await choose('Mahasiswa', {
      for (final u in rows('users').where((u) => u['role'] == 'Mahasiswa'))
        '${u['id']}': user(u['id'])
    });
    if (student == null || !mounted) return;
    final lecturer = await choose('Dosen PA', {
      for (final u in rows('users').where((u) => u['role'] == 'Dosen'))
        '${u['id']}': user(u['id'])
    });
    if (lecturer != null && mounted)
      await act(() => store.assignPa(int.parse(student), int.parse(lecturer)));
  }

  Future<void> editClass([Map<String, dynamic>? c]) async {
    if (!admin) return;
    final editable = admin;
    final values =
    await form(c == null ? 'Buat kelas mengajar' : 'Edit kelas / jadwal', [
      if (editable) ...[
        AcademicField('code', 'Mata kuliah kurikulum',
            initial: c?['code'] ?? kSemuaMataKuliah.first.kode,
            choices: {
              for (final m in kSemuaMataKuliah)
                m.kode: 'Semester ${m.semester} • ${m.kode} — ${m.nama}'
            }),
        if (admin)
          AcademicField('teacher', 'Dosen pengampu',
              initial: '${c?['teacher'] ?? ''}',
              choices: {
                for (final u
                in rows('users').where((u) => u['role'] == 'Dosen'))
                  '${u['id']}': user(u['id'])
              }),
        AcademicField('term', 'Periode (contoh 2026/2027 Ganjil)',
            initial: c?['term'] ?? '2026/2027 Ganjil'),
      ],
      AcademicField('label', 'Nama kelas', initial: c?['label'] ?? 'A'),
      AcademicField('day', 'Hari',
          initial: '${c?['day'] ?? 1}',
          choices: const {
            '1': 'Senin',
            '2': 'Selasa',
            '3': 'Rabu',
            '4': 'Kamis',
            '5': 'Jumat',
            '6': 'Sabtu',
            '7': 'Minggu'
          }),
      AcademicField('start', 'Jam mulai HH:mm',
          initial: c?['start'] ?? '08:00'),
      AcademicField('end', 'Jam selesai HH:mm', initial: c?['end'] ?? '09:40'),
      AcademicField('room', 'Ruang / lokasi', initial: c?['room'] ?? ''),
    ]);
    if (values == null || !mounted) return;
    await act(() =>
        store.saveClass({...?c, ...values, if (c != null) 'id': c['id']}));
  }

  Future<void> submitKrs() async {
    final profile = data!['profiles']['${actor['id']}'] as Map? ?? {};
    final semester = int.tryParse('${profile['semester']}');
    if (semester == null || semester < 1 || semester > 14) {
      await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
              title: const Text('Lengkapi semester profil'),
              content: const Text(
                  'Isi semester yang benar pada Profil sebelum memilih KRS.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Mengerti'))
              ]));
      return;
    }
    final classes = rows('classes')
        .where((c) => kSemuaMataKuliah
        .any((m) => m.kode == c['code'] && m.semester == semester))
        .toList();
    if (classes.isEmpty) {
      await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
              title: Text('Belum ada kelas semester $semester'),
              content: Text(
                  'Admin perlu membuat kelas untuk mata kuliah semester $semester terlebih dahulu. Kelas dari semester lain tidak dapat dipilih. IPK bukan syarat mengajukan KRS.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Mengerti'))
              ]));
      return;
    }
    final term = await choose('Pilih periode',
        {for (final c in classes) c['term'] as String: c['term'] as String});
    if (term == null || !mounted) return;
    final reviewer = await chooseReviewer();
    if (reviewer == null || !mounted) return;
    final candidates = classes.where((c) => c['term'] == term).toList();
    final selected = <String>{};
    final yes = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (c, update) => AlertDialog(
                title: Text('KRS semester $semester • $term'),
                content: SizedBox(
                    width: 500,
                    height: 400,
                    child: Column(children: [
                      Text(
                          'Hanya MK semester $semester sesuai profil Anda. Pilih satu kelas per MK. Belum ada IPK tetap diperbolehkan; pengajuan tetap ditinjau Dosen tujuan ACC.'),
                      Expanded(
                          child: ListView(children: [
                            for (final k in candidates)
                              CheckboxListTile(
                                  value: selected.contains(k['id']),
                                  onChanged: (v) => update(() {
                                    if (v == true) {
                                      selected.add(k['id'] as String);
                                    } else {
                                      selected.remove(k['id']);
                                    }
                                  }),
                                  title: Text(classLabel(k)),
                                  subtitle: Text(
                                      '${schedule(k)}\n${user(k['teacher'])}'))
                          ])),
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Batal')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Kirim permintaan ACC'))
                ])));
    if (yes == true && mounted)
      await act(
              () => store.submitKrs(term, selected.toList(), reviewer: reviewer));
  }

  Future<void> review(Map r, bool approve) async {
    final result = await form(approve ? 'Setujui KRS' : 'Minta revisi KRS', [
      AcademicField(
          'note', approve ? 'Catatan (opsional)' : 'Alasan revisi (wajib)',
          lines: 4)
    ]);
    if (result != null && mounted)
      await act(
              () => store.reviewKrs(r['id'] as String, approve, result['note']!));
  }

  Future<void> classRoster(Map c, bool attendance) async {
    final ids = rosterIds(c, attendance);
    if (ids.isEmpty) {
      await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
              title: const Text('Belum ada peserta dengan KRS disetujui'),
              content: const Text(
                  'Mahasiswa harus mengajukan KRS untuk kelas ini, memilih Dosen tujuan ACC, lalu Dosen itu menyetujuinya. Setelah itu tekan muat ulang. Admin tidak melakukan ACC KRS. Dosen pilihan hanya dapat mengabsen peserta yang disetujuinya pada kelas tersebut.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Mengerti'))
              ]));
      return;
    }
    final selected = await choose(
        attendance
            ? 'Pilih Mahasiswa untuk presensi'
            : 'Pilih Mahasiswa untuk nilai',
        {for (final id in ids) '$id': studentLabel(id)});
    if (selected == null || !mounted) return;
    final student = int.parse(selected);
    if (attendance) {
      final date = await showDatePicker(
          context: context,
          initialDate: DateTime.now(),
          firstDate: DateTime(2020),
          lastDate: DateTime(DateTime.now().year + 2));
      if (date == null || !mounted) return;
      final status = await choose('Status kehadiran', const {
        'Hadir': 'Hadir',
        'Izin': 'Izin',
        'Sakit': 'Sakit',
        'Alpa': 'Alpa'
      });
      if (status != null && mounted)
        await act(() => store.attendance(c['id'] as String, student,
            date.toIso8601String().substring(0, 10), status));
    } else {
      final old = rows('grades')
          .where((r) => r['class'] == c['id'] && r['student'] == student);
      final grade = old.isEmpty ? <String, dynamic>{} : old.first;
      final v = await form('Nilai ${user(student)}', [
        AcademicField('score', 'Nilai angka 0–100',
            initial: '${grade['score'] ?? ''}', numeric: true),
        AcademicField('letter', 'Nilai huruf (manual, opsional)',
            initial: grade['letter'] ?? ''),
        AcademicField(
            'note', admin ? 'Sumber nilai / catatan dari Dosen' : 'Catatan',
            initial: grade['note'] ?? '', lines: 3)
      ]);
      if (v != null && mounted)
        await act(() => store.grade(
            c['id'] as String, student, v['score']!, v['letter']!, v['note']!));
    }
  }

  String get attendanceDay => attendanceDate.toIso8601String().substring(0, 10);
  Map<String, dynamic>? attendanceRecord(Map c, int id) {
    final found = rows('attendance').where((r) =>
    r['class'] == c['id'] &&
        r['student'] == id &&
        r['date'] == attendanceDay);
    return found.isEmpty ? null : found.last;
  }

  Future<void> changeAttendanceDate() async {
    final date = await showDatePicker(
        context: context,
        initialDate: attendanceDate,
        firstDate: DateTime(2020),
        lastDate: DateTime(DateTime.now().year + 2));
    if (date != null && mounted)
      setState(() => attendanceDate = DateUtils.dateOnly(date));
  }

  Widget attendanceToolbar() => Card(
      child: Padding(
          padding: const EdgeInsets.all(18),
          child:
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Tanggal presensi',
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Color(0xff143259),
                    fontSize: 16)),
            const SizedBox(height: 10),
            OutlinedButton.icon(
                onPressed: busy ? null : changeAttendanceDate,
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text(
                    '${attendanceDate.day.toString().padLeft(2, '0')}/${attendanceDate.month.toString().padLeft(2, '0')}/${attendanceDate.year} • Ganti tanggal')),
            const SizedBox(height: 10),
            Text(
                teacher
                    ? 'Pilih status di sisi kanan baris Mahasiswa. Setiap pilihan langsung disimpan untuk tanggal ini; tidak ada status otomatis.'
                    : 'Mode pemantauan. Status dicatat oleh Dosen yang berhak.',
                style: const TextStyle(
                    fontSize: 13, color: Color(0xff64748b), height: 1.5)),
          ])));
  List<Widget> attendanceByRoom() {
    final groups = groupPresensiByRoom(actionableClasses(true));
    return [
      for (final group in groups) ...[
        Container(
          key: ValueKey('presence-room-${group.key}'),
          margin: const EdgeInsets.fromLTRB(0, 16, 0, 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
              color: const Color(0xff143259),
              borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            const Icon(Icons.meeting_room_outlined,
                color: Color(0xffffcf40), size: 20),
            const SizedBox(width: 8),
            Expanded(
                child: Text(group.label,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800))),
            Text('${group.classes.length} kelas',
                style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ]),
        ),
        for (final c in group.classes) attendanceClassCard(c),
      ]
    ];
  }

  Widget attendanceStudentRow(Map c, int id) {
    const statuses = {
      'Hadir': 'Hadir',
      'Izin': 'Izin',
      'Sakit': 'Sakit',
      'Alpa': 'Alpha'
    };
    final record = attendanceRecord(c, id);
    final status = record?['status']?.toString();
    final label = statuses[status] ?? 'Pilih';
    final color = status == 'Hadir'
        ? const Color(0xff087e60)
        : status == 'Alpa'
        ? const Color(0xffb42318)
        : const Color(0xff143259);
    final nim = '${data!['profiles']['$id']?['nim'] ?? 'belum diisi'}';
    final name = displayNameForId(id);
    return Container(
      key: ValueKey('presence-${c['id']}-$id'),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xffe2e8f0)))),
      child: Row(children: [
        Expanded(
            child: Tooltip(
              message: '$name • NIM $nim • @${usernameForId(id)}',
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xff143259))),
                    const SizedBox(height: 3),
                    Text('NIM $nim',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xff64748b))),
                  ]),
            )),
        const SizedBox(width: 8),
        if (teacher)
          PopupMenuButton<String>(
            key: ValueKey('presence-status-${c['id']}-$id'),
            tooltip: record == null
                ? 'Pilih status presensi $name'
                : 'Ubah presensi $name: $label',
            enabled: !busy,
            initialValue: status,
            onSelected: (value) => act(() =>
                store.attendance(c['id'] as String, id, attendanceDay, value)),
            itemBuilder: (_) => [
              for (final entry in statuses.entries)
                PopupMenuItem<String>(
                    value: entry.key,
                    key: ValueKey('presence-${c['id']}-$id-${entry.key}'),
                    child: Text(entry.value)),
            ],
            child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 88),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (record != null) ...[
                    Icon(Icons.check_circle_outline, size: 14, color: color),
                    const SizedBox(width: 4)
                  ],
                  Text(label,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: color)),
                  const SizedBox(width: 3),
                  const Icon(Icons.arrow_drop_down,
                      size: 20, color: Color(0xff143259)),
                ])),
          )
        else
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(record == null ? 'Belum dicatat' : label,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: color))),
      ]),
    );
  }

  Widget attendanceClassCard(Map c) {
    final ids = rosterIds(c, true).toSet().toList()
      ..sort((a, b) => displayNameForId(a)
          .toLowerCase()
          .compareTo(displayNameForId(b).toLowerCase()));
    final recorded = ids.where((id) => attendanceRecord(c, id) != null).length;
    return Card(
      key: ValueKey('presence-class-${c['id']}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
          padding: const EdgeInsets.all(12),
          child:
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(classLabel(c),
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xff143259),
                    height: 1.4)),
            const SizedBox(height: 4),
            Text(schedule(c),
                style: const TextStyle(fontSize: 11, color: Color(0xff64748b))),
            const SizedBox(height: 4),
            Text(
                '${ids.length} Mahasiswa • $recorded tercatat • ${ids.length - recorded} belum dicatat',
                style: const TextStyle(fontSize: 11, color: Color(0xff64748b))),
            if (teacher && c['teacher'] != actor['id'])
              const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('Hanya peserta pada pengajuan yang Anda ACC.',
                      style:
                      TextStyle(fontSize: 11, color: Color(0xff64748b)))),
            const SizedBox(height: 6),
            if (ids.isEmpty)
              const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('Belum ada peserta aktif dengan KRS disetujui.',
                      style: TextStyle(fontSize: 12))),
            for (final id in ids) attendanceStudentRow(c, id),
          ])),
    );
  }

  String displayNameForId(int id) {
    final found = rows('users').where((u) => u['id'] == id);
    return found.isEmpty ? 'Akun tidak aktif' : displayName(found.first);
  }

  String usernameForId(int id) {
    final found = rows('users').where((u) => u['id'] == id);
    return found.isEmpty ? 'tidak aktif' : '${found.first['username']}';
  }

  Future<void> addGuidance() async {
    final student = await choose('Mahasiswa bimbingan PA', {
      for (final u in rows('users').where((u) =>
      u['role'] == 'Mahasiswa' && data!['pa']['${u['id']}'] == actor['id']))
        '${u['id']}': user(u['id'])
    });
    if (student == null || !mounted) return;
    final v = await form('Catatan bimbingan (dibaca Mahasiswa)', [
      AcademicField('topic', 'Topik'),
      AcademicField('note', 'Catatan bimbingan', lines: 6)
    ]);
    if (v != null && mounted)
      await act(
              () => store.guidance(int.parse(student), v['topic']!, v['note']!));
  }

  Future<void> openSection(String name) async {
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) => ProfileAcademicScreen(
                api: widget.api, initialSection: name, store: widget.store)));
    if (mounted) await load();
  }

  String displayName(Map u) {
    final p = data!['profiles']['${u['id']}'] as Map?;
    final n = p?['name']?.toString().trim() ?? '';
    return n.isEmpty ? u['username'] as String : n;
  }

  Widget avatar(Map u, {double radius = 34}) => CampusProfileAvatar(
    name: displayName(u),
    photoPath:
    (data!['profiles']['${u['id']}'] as Map?)?['photo']?.toString(),
    size: radius * 2,
  );
  Widget pill(String text,
      {Color color = const Color(0xff143259),
        Color background = const Color(0xffeaf0fa)}) =>
      Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
              color: background, borderRadius: BorderRadius.circular(30)),
          child: Text(text,
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, color: color)));
  Widget panelTitle(String title, String subtitle) => Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: const TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w800,
                color: Color(0xff0b1b32))),
        const SizedBox(height: 6),
        Text(subtitle,
            style: const TextStyle(
                fontSize: 13, color: Color(0xff64748b), height: 1.5)),
      ]));
  Widget infoRow(IconData icon, String label, dynamic value) {
    final text = value?.toString().trim() ?? '';
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                  color: const Color(0xfff0f4fa),
                  borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 18, color: const Color(0xff143259))),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xff64748b))),
                    const SizedBox(height: 3),
                    Text(text.isEmpty ? 'Belum diisi' : text,
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: Color(0xff172d4c),
                            height: 1.4))
                  ])),
        ]));
  }

  Widget metric(String value, String label, IconData icon) => Expanded(
      child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
          decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: const Color(0xffe2e8f0)),
              borderRadius: BorderRadius.circular(18)),
          child: Column(children: [
            Icon(icon, size: 19, color: const Color(0xff607da6)),
            const SizedBox(height: 8),
            Text(value,
                style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Color(0xff143259))),
            const SizedBox(height: 4),
            Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: Color(0xff64748b)))
          ])));
  Widget dashboard() {
    final profile = data!['profiles']['${actor['id']}'] as Map? ?? {};
    final student = actor['role'] == 'Mahasiswa';
    final ownClasses = teacher
        ? rows('classes').where((c) => c['teacher'] == actor['id']).length
        : rows('classes').length;
    final pending = rows('krs')
        .where((r) => r['status'] == 'pending' && (!teacher || canReview(r)))
        .length;
    final menu = <Map<String, dynamic>>[
      {
        'name': 'Profil',
        'icon': Icons.person_outline,
        'sub': 'Biodata, foto & keahlian',
        'color': const Color(0xff2563eb)
      },
      {
        'name': 'Jadwal',
        'icon': Icons.calendar_month_outlined,
        'sub': student
            ? 'Penawaran kelas & waktu kuliah'
            : 'Kelas & jadwal mengajar',
        'color': const Color(0xff7c3aed)
      },
      {
        'name': 'KRS',
        'icon': Icons.assignment_outlined,
        'sub': student
            ? 'Ajukan & pantau persetujuan'
            : teacher
            ? 'Permintaan ACC untuk Anda'
            : 'Pantau pengajuan KRS',
        'color': const Color(0xffd49a09)
      },
      {
        'name': 'Presensi',
        'icon': Icons.fact_check_outlined,
        'sub': teacher ? 'Catat kehadiran kelas' : 'Rekap kehadiran',
        'color': const Color(0xff08916f)
      },
      {
        'name': 'Nilai',
        'icon': Icons.insights_outlined,
        'sub': admin
            ? 'Masukkan nilai dari Dosen'
            : teacher
            ? 'Input & tinjau nilai'
            : 'Hasil akademik manual',
        'color': const Color(0xffe06c35)
      },
      {
        'name': 'Bimbingan',
        'icon': Icons.forum_outlined,
        'sub': teacher ? 'Catatan Mahasiswa PA' : 'Riwayat bimbingan akademik',
        'color': const Color(0xff087ea4)
      },
      if (admin)
        {
          'name': 'Pengelolaan',
          'icon': Icons.admin_panel_settings_outlined,
          'sub': 'Profil, Dosen PA & kelas',
          'color': const Color(0xff143259)
        },
    ];
    final firstMetric = student
        ? 'IPK otomatis: ${gpaText(actor['id'] as int)}'
        : '$ownClasses ${teacher ? 'kelas mengajar' : 'kelas tersedia'}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: const Color(0xffe2e8f0)),
            borderRadius: BorderRadius.circular(12)),
        child:
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            avatar(actor, radius: 34),
            const SizedBox(width: 14),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(displayName(actor),
                          style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: Color(0xff143259))),
                      const SizedBox(height: 4),
                      Text(
                          '${actor['role'] == 'admin' ? 'Admin' : actor['role']} • @${actor['username']}',
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xff64748b))),
                      const SizedBox(height: 3),
                      Text(
                          student
                              ? 'NIM ${profile['nim'] ?? 'belum diisi'}'
                              : 'Universitas Mulia',
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xff64748b))),
                      if (student && profile['semester'] != null)
                        Text('Semester ${profile['semester']}',
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xff64748b))),
                    ])),
          ]),
          const SizedBox(height: 12),
          Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const ValueKey('dashboard-edit-profile'),
                onPressed: busy ? null : () => openSection('Profil'),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Lihat / edit profil'),
              )),
        ]),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
            color: const Color(0xffeaf0f7),
            borderRadius: BorderRadius.circular(8)),
        child: Wrap(spacing: 12, runSpacing: 6, children: [
          Text(firstMetric,
              style: const TextStyle(fontSize: 12, color: Color(0xff143259))),
          Text('$pending KRS menunggu',
              style: const TextStyle(fontSize: 12, color: Color(0xff143259))),
          Text(
              admin
                  ? '${rows('users').length} akun aktif'
                  : '${rows('guidance').length} catatan PA',
              style: const TextStyle(fontSize: 12, color: Color(0xff143259))),
        ]),
      ),
      const Padding(
          padding: EdgeInsets.fromLTRB(0, 20, 0, 10),
          child: Text('Layanan akademik',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xff143259)))),
      Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xffe2e8f0))),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (int i = 0; i < menu.length; i++) ...[
            if (i > 0)
              const Divider(height: 1, indent: 52, color: Color(0xffe2e8f0)),
            InkWell(
              key: ValueKey('academic-menu-${menu[i]['name']}'),
              onTap: busy ? null : () => openSection(menu[i]['name'] as String),
              child: Padding(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  child: Row(children: [
                    Icon(menu[i]['icon'] as IconData,
                        size: 22, color: const Color(0xff143259)),
                    const SizedBox(width: 14),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(menu[i]['name'] as String,
                                  style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xff143259))),
                              const SizedBox(height: 3),
                              Text(menu[i]['sub'] as String,
                                  style: const TextStyle(
                                      fontSize: 12,
                                      height: 1.4,
                                      color: Color(0xff64748b))),
                            ])),
                    const SizedBox(width: 8),
                    const Icon(Icons.chevron_right,
                        size: 20, color: Color(0xff64748b)),
                  ])),
            ),
          ]
        ]),
      ),
      const SizedBox(height: 14),
      const Text(
          'Data akademik tersimpan di HP ini. Nilai akhir diisi Dosen/Admin; IPK dihitung dari nilai yang tersedia dan tidak tersinkron ke SIAM resmi.',
          style:
          TextStyle(fontSize: 11, height: 1.5, color: Color(0xff64748b))),
    ]);
  }

  String scheduleDay(Map c, {bool short = false}) {
    final day = int.tryParse('${c['day']}') ?? 0;
    const days = [
      '',
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
      'Minggu'
    ];
    if (day < 1 || day > 7) return '—';
    return short ? days[day].substring(0, 3) : days[day];
  }

  Future<void> scheduleDetails(Map<String, dynamic> c) async {
    await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(course(c['code']),
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Color(0xff143259))),
                    const SizedBox(height: 14),
                    Text('Hari: ${scheduleDay(c)}'),
                    const SizedBox(height: 8),
                    Text('Waktu: ${c['start'] ?? '—'}–${c['end'] ?? '—'}'),
                    const SizedBox(height: 8),
                    Text(
                        'Ruang: ${(c['room'] ?? '').toString().trim().isEmpty ? 'Belum diisi' : c['room']}'),
                    const SizedBox(height: 8),
                    Text('Kelas: ${c['label'] ?? '—'}'),
                    const SizedBox(height: 8),
                    Text('Periode: ${c['term'] ?? '—'}'),
                    const SizedBox(height: 8),
                    Text('Pengampu: ${user(c['teacher'])}'),
                    const SizedBox(height: 16),
                    if (admin)
                      OutlinedButton.icon(
                        key: ValueKey('schedule-detail-edit-${c['id']}'),
                        onPressed: busy
                            ? null
                            : () {
                          Navigator.pop(ctx);
                          editClass(c);
                        },
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Edit jadwal'),
                      ),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Tutup')),
                  ]),
            )));
  }

  Widget compactSchedule() {
    final list = rows('classes');
    list.sort((a, b) {
      final day = (int.tryParse('${a['day']}') ?? 0)
          .compareTo(int.tryParse('${b['day']}') ?? 0);
      if (day != 0) return day;
      final time = '${a['start'] ?? ''}'.compareTo('${b['start'] ?? ''}');
      return time != 0 ? time : '${a['id']}'.compareTo('${b['id']}');
    });
    return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Color(0xffe2e8f0))),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            Container(
                color: const Color(0xffeaf0f7),
                padding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                child: Row(children: [
                  const SizedBox(
                      width: 72,
                      child: Text('Mulai',
                          style: TextStyle(
                              fontSize: 11, color: Color(0xff64748b)))),
                  const Expanded(
                      child: Text('Mata kuliah',
                          style: TextStyle(
                              fontSize: 11, color: Color(0xff64748b)))),
                  const SizedBox(
                      width: 72,
                      child: Text('Ruang',
                          style: TextStyle(
                              fontSize: 11, color: Color(0xff64748b)))),
                  if (admin) const SizedBox(width: 40),
                ])),
            for (int i = 0; i < list.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: Color(0xffe2e8f0)),
              Builder(builder: (context) {
                final c = list[i];
                final found =
                kSemuaMataKuliah.where((mk) => mk.kode == c['code']);
                final name = found.isEmpty ? '${c['code']}' : found.first.nama;
                final room = (c['room'] ?? '').toString().trim();
                return InkWell(
                  key: ValueKey('schedule-row-${c['id']}'),
                  onTap: () => scheduleDetails(c),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        child: Row(children: [
                          SizedBox(
                              width: 72,
                              child: Tooltip(
                                  message:
                                  '${scheduleDay(c)} ${c['start']}–${c['end']}',
                                  child: Text(
                                      '${scheduleDay(c, short: true)} ${c['start'] ?? '—'}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xff143259))))),
                          Expanded(
                              child: Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: Tooltip(
                                      message:
                                      '$name • ${c['code']} • ${c['label']} • ${c['term']}',
                                      child: Text(name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xff143259)))))),
                          SizedBox(
                              width: 72,
                              child: Tooltip(
                                  message:
                                  room.isEmpty ? 'Ruang belum diisi' : room,
                                  child: Text(room.isEmpty ? '—' : room,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xff64748b))))),
                          if (admin)
                            SizedBox(
                                width: 40,
                                child: IconButton(
                                  key: ValueKey('schedule-edit-${c['id']}'),
                                  tooltip: 'Edit jadwal $name',
                                  onPressed: busy ? null : () => editClass(c),
                                  icon:
                                  const Icon(Icons.edit_outlined, size: 17),
                                )),
                        ])),
                  ),
                );
              }),
            ],
          ]),
        ));
  }

  AcademicGpaResult gpaFor(int id) => calculateAcademicGpa(
    student: id,
    grades: rows('grades'),
    classes: rows('classes'),
    creditsByCourse: {for (final mk in kSemuaMataKuliah) mk.kode: mk.sks},
  );
  String gpaText(int id) {
    final result = gpaFor(id);
    return result.gpa == null
        ? '— (belum ada nilai valid)'
        : '${result.gpa!.toStringAsFixed(2)}${result.issues.isEmpty ? '' : ' (data perlu diperiksa)'}';
  }

  String gpaScope(int id) => admin || actor['id'] == id
      ? 'IPK otomatis'
      : 'Indeks nilai yang dapat Anda lihat (bukan IPK lengkap)';

  Future<void> gradeDetail(
      Map<String, dynamic> grade, AcademicGpaResult result) async {
    final matching = rows('classes').where((c) => c['id'] == grade['class']);
    final c = matching.isEmpty ? null : matching.first;
    await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(c == null ? 'Kelas tidak tersedia' : classLabel(c),
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 16)),
                    const SizedBox(height: 12),
                    Text('Nilai akhir: ${grade['score']} • ${grade['letter']}'),
                    const SizedBox(height: 8),
                    Text(
                        'Catatan: ${(grade['note'] ?? '').toString().trim().isEmpty ? '—' : grade['note']}'),
                    const SizedBox(height: 8),
                    Text(result.usedClassIds.contains('${grade['class']}')
                        ? 'Nilai ini dipakai dalam perhitungan yang ditampilkan.'
                        : 'Tidak dipakai dalam perhitungan: nilai pengulangan lama atau data belum valid/ambigu.'),
                    const SizedBox(height: 8),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Tutup')),
                  ]),
            )));
  }

  List<Widget> compactGradeCards() {
    final all = rows('grades');
    final groups = <int, List<Map<String, dynamic>>>{};
    for (final g in all) {
      final id = g['student'];
      if (id is int) groups.putIfAbsent(id, () => []).add(g);
    }
    final ids = groups.keys.toList()
      ..sort((a, b) => displayNameForId(a)
          .toLowerCase()
          .compareTo(displayNameForId(b).toLowerCase()));
    final classes = {for (final c in rows('classes')) '${c['id']}': c};
    return [
      for (final id in ids)
        Builder(builder: (context) {
          final grades = groups[id]!;
          grades.sort((a, b) {
            final ca = classes['${a['class']}'];
            final cb = classes['${b['class']}'];
            final code =
            '${ca?['code'] ?? ''}'.compareTo('${cb?['code'] ?? ''}');
            if (code != 0) return code;
            return (academicTermRank(cb?['term']) ?? -1)
                .compareTo(academicTermRank(ca?['term']) ?? -1);
          });
          final result = gpaFor(id);
          final full = admin || actor['id'] == id;
          return Card(
            key: ValueKey('grade-student-$id'),
            margin: const EdgeInsets.only(top: 10),
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(displayNameForId(id),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: Color(0xff143259))),
                                  const SizedBox(height: 3),
                                  Text(
                                      'NIM ${data!['profiles']['$id']?['nim'] ?? 'belum diisi'}',
                                      style: const TextStyle(
                                          fontSize: 11, color: Color(0xff64748b))),
                                ])),
                        const SizedBox(width: 8),
                        Tooltip(
                            message: gpaScope(id),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(full ? 'IPK' : 'Indeks terlihat',
                                      style: const TextStyle(
                                          fontSize: 10,
                                          color: Color(0xff64748b))),
                                  Text(result.gpa?.toStringAsFixed(2) ?? '—',
                                      key: ValueKey('gpa-$id'),
                                      style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xff143259))),
                                ])),
                      ]),
                      const SizedBox(height: 10),
                      const Row(children: [
                        Expanded(
                            child: Text('Mata kuliah',
                                style: TextStyle(
                                    fontSize: 11, color: Color(0xff64748b)))),
                        SizedBox(
                            width: 28,
                            child: Text('SKS',
                                style: TextStyle(
                                    fontSize: 11, color: Color(0xff64748b)))),
                        SizedBox(
                            width: 64,
                            child: Text('Nilai',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                    fontSize: 11, color: Color(0xff64748b)))),
                      ]),
                      const Divider(height: 12),
                      for (final grade in grades)
                        Builder(builder: (context) {
                          final c = classes['${grade['class']}'];
                          final code = '${c?['code'] ?? ''}';
                          final found =
                          kSemuaMataKuliah.where((mk) => mk.kode == code);
                          final mk = found.isEmpty ? null : found.first;
                          return Material(
                              color: Colors.transparent,
                              child: InkWell(
                                key:
                                ValueKey('grade-row-${grade['class']}-$id'),
                                onTap: () => gradeDetail(grade, result),
                                child: Padding(
                                    padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                    child: Row(children: [
                                      Expanded(
                                          child: Column(
                                              crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                    mk?.nama ??
                                                        (code.isEmpty
                                                            ? 'Kelas tidak tersedia'
                                                            : code),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                        fontSize: 12,
                                                        fontWeight: FontWeight.w600,
                                                        color: Color(0xff143259))),
                                                const SizedBox(height: 2),
                                                Text(
                                                    '$code • ${c?['term'] ?? 'Periode belum ada'}',
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                        fontSize: 10,
                                                        color: Color(0xff64748b))),
                                              ])),
                                      const SizedBox(width: 5),
                                      SizedBox(
                                          width: 23,
                                          child: Text('${mk?.sks ?? '—'}',
                                              style: const TextStyle(
                                                  fontSize: 12))),
                                      SizedBox(
                                          width: 64,
                                          child: Text(
                                              '${grade['score']} ${grade['letter']}',
                                              maxLines: 1,
                                              textAlign: TextAlign.right,
                                              style: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xff143259)))),
                                    ])),
                              ));
                        }),
                      const Divider(height: 12),
                      Text(
                          '${result.credits} SKS dihitung • ${result.usedClassIds.length} MK • ketuk baris untuk detail',
                          style: const TextStyle(
                              fontSize: 10,
                              height: 1.5,
                              color: Color(0xff64748b))),
                      if (result.replacedCount > 0)
                        Text(
                            '${result.replacedCount} nilai pengulangan lama/koreksi tidak dihitung.',
                            style: const TextStyle(
                                fontSize: 10, color: Color(0xff64748b))),
                      if (!full)
                        const Text(
                            'Hanya nilai dalam hak akses Anda; bukan IPK lengkap mahasiswa.',
                            style: TextStyle(
                                fontSize: 10,
                                height: 1.5,
                                color: Color(0xff946200))),
                      if (result.issues.isNotEmpty)
                        Material(
                            color: Colors.transparent,
                            child: ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              title: Text(
                                  '${result.issues.length} data perlu diperiksa',
                                  style: const TextStyle(
                                      fontSize: 11, color: Color(0xff946200))),
                              children: [
                                Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(result.issues.join('\n'),
                                        style: const TextStyle(
                                            fontSize: 11, height: 1.5)))
                              ],
                            )),
                    ])),
          );
        })
    ];
  }

  Widget profileCard(Map u) {
    final p = data!['profiles']['${u['id']}'] as Map? ?? {};
    final student = u['role'] == 'Mahasiswa';
    final own = u['id'] == actor['id'];
    final skills = (p['skills']?.toString() ?? '')
        .split(RegExp(r'[,;\n]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: avatar(u, radius: 43)),
                  const SizedBox(height: 14),
                  Text(displayName(u),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: Color(0xff143259))),
                  const SizedBox(height: 6),
                  Text('@${u['username']}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Color(0xff64748b), fontSize: 12)),
                  const SizedBox(height: 12),
                  Center(child: pill(u['role'] as String)),
                  const SizedBox(height: 20),
                  const Divider(),
                  if (student) ...[
                    infoRow(Icons.badge_outlined, 'NIM', p['nim']),
                    infoRow(Icons.layers_outlined, 'Semester', p['semester']),
                    infoRow(Icons.school_outlined, gpaScope(u['id'] as int),
                        gpaText(u['id'] as int)),
                    infoRow(
                        Icons.workspace_premium_outlined,
                        'Jabatan kelas / organisasi',
                        p['position'] ?? 'Mahasiswa'),
                    infoRow(
                        Icons.supervisor_account_outlined,
                        'Dosen pembimbing akademik',
                        data!['pa']['${u['id']}'] == null
                            ? null
                            : user(data!['pa']['${u['id']}']))
                  ],
                  if (u['role'] == 'Dosen')
                    infoRow(
                        Icons.badge_outlined, 'NIDN / NIP', p['lecturerId']),
                  infoRow(Icons.apartment_outlined, 'Prodi / fakultas',
                      p['faculty']),
                  const Divider(),
                  const SizedBox(height: 12),
                  const Text('Keahlian',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xff143259))),
                  const SizedBox(height: 10),
                  if (skills.isEmpty)
                    const Text('Belum ada skill yang ditambahkan.',
                        style:
                        TextStyle(color: Color(0xff64748b), fontSize: 13))
                  else
                    Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [for (final skill in skills) pill(skill)]),
                  const SizedBox(height: 20),
                  const Text('Tentang saya',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xff143259))),
                  const SizedBox(height: 8),
                  Text('${p['bio'] ?? 'Lengkapi deskripsi singkat Anda.'}',
                      style: const TextStyle(
                          height: 1.6, fontSize: 13, color: Color(0xff52647e))),
                  const SizedBox(height: 12),
                  infoRow(Icons.mail_outline, 'Email', p['email']),
                  infoRow(Icons.phone_outlined, 'Telepon', p['phone']),
                  if (student &&
                      (p['nim'] == null ||
                          p['semester'] == null ||
                          '${p['nim'] ?? ''}'.trim().isEmpty ||
                          '${p['skills'] ?? ''}'.trim().isEmpty ||
                          '${p['bio'] ?? ''}'.trim().isEmpty))
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: pill('Profil belum lengkap',
                            color: const Color(0xff9a6700),
                            background: const Color(0xfffff5d6))),
                  if (own || admin)
                    FilledButton.icon(
                        onPressed: busy ? null : () => editProfile(u),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('Edit profil')),
                  if (own || admin)
                    Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 6,
                            children: [
                              OutlinedButton.icon(
                                  onPressed:
                                  busy ? null : () => photo(u, false),
                                  icon: const Icon(Icons.photo_library_outlined,
                                      size: 18),
                                  label: const Text('Galeri')),
                              OutlinedButton.icon(
                                  onPressed: busy ? null : () => photo(u, true),
                                  icon: const Icon(Icons.camera_alt_outlined,
                                      size: 18),
                                  label: const Text('Kamera'))
                            ])),
                ])));
  }

  @override
  Widget build(BuildContext context) => Theme(
      data: academicUiTheme(context),
      child: Scaffold(
        appBar: AppBar(
            title: Text(section == 'Dashboard' ? 'Profil & akademik' : section),
            actions: [
              IconButton(
                  onPressed: busy ? null : load,
                  icon: const Icon(Icons.refresh))
            ]),
        body: data == null
            ? Center(
            child: error != null
                ? Text(error!)
                : const CircularProgressIndicator())
            : RefreshIndicator(
            onRefresh: load,
            child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                children: [
                  if (section == 'Dashboard')
                    dashboard()
                  else
                    panelTitle(
                        section,
                        section == 'Profil'
                            ? 'Identitas, keahlian, dan informasi akademik Anda.'
                            : section == 'Pengelolaan'
                            ? 'Administrasi profil, penetapan PA, dan penawaran kelas.'
                            : section == 'KRS'
                            ? 'Mahasiswa memilih Dosen tujuan untuk menyetujui KRS.'
                            : section == 'Jadwal'
                            ? 'Penawaran kelas dan jadwal yang ditetapkan Admin.'
                            : section == 'Presensi'
                            ? 'Rekap kehadiran berdasarkan kelas dan Mahasiswa.'
                            : section == 'Nilai'
                            ? (admin
                            ? 'Masukkan nilai berdasarkan hasil penilaian Dosen pengampu.'
                            : 'Nilai akhir dari Dosen/Admin dan IPK otomatis berbobot SKS.')
                            : 'Catatan pendampingan akademik bersama Dosen PA.'),
                  if (busy) const LinearProgressIndicator(),
                  if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.red)),
                  if (section == 'Profil') profileCard(actor),
                  if (section == 'Pengelolaan' && admin) ...[
                    const SizedBox(height: 8),
                    Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                                crossAxisAlignment:
                                CrossAxisAlignment.stretch,
                                children: [
                                  const Row(children: [
                                    Icon(
                                        Icons.admin_panel_settings_outlined,
                                        color: Color(0xff143259)),
                                    SizedBox(width: 10),
                                    Expanded(
                                        child: Text('Tindakan Admin',
                                            style: TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xff143259))))
                                  ]),
                                  const SizedBox(height: 8),
                                  const Text(
                                      'Atur pembimbing akademik dan siapkan kelas perkuliahan.',
                                      style: TextStyle(
                                          fontSize: 13,
                                          height: 1.5,
                                          color: Color(0xff64748b))),
                                  const SizedBox(height: 20),
                                  FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                          padding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 16,
                                              vertical: 18)),
                                      onPressed: busy ? null : assignPa,
                                      icon: const Icon(
                                          Icons.supervisor_account_outlined,
                                          size: 21),
                                      label: const Align(
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                              'Tetapkan / ganti Dosen PA',
                                              style:
                                              TextStyle(height: 1.4)))),
                                  const SizedBox(height: 14),
                                  FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                          padding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 16,
                                              vertical: 18)),
                                      onPressed:
                                      busy ? null : () => editClass(),
                                      icon: const Icon(
                                          Icons.calendar_month_outlined,
                                          size: 21),
                                      label: const Align(
                                          alignment: Alignment.centerLeft,
                                          child: Text(
                                              'Buat kelas & jadwal mengajar',
                                              style:
                                              TextStyle(height: 1.4)))),
                                ]))),
                    const SizedBox(height: 28),
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const Expanded(
                              child: Text('Daftar profil',
                                  style: TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xff143259)))),
                          const SizedBox(width: 10),
                          pill(
                              '${rows('users').where((u) => u['id'] != actor['id']).length} akun')
                        ]),
                    const SizedBox(height: 8),
                    const Text(
                        'Ketuk kartu untuk melihat profil dan tindakan yang tersedia.',
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: Color(0xff64748b))),
                    const SizedBox(height: 16),
                    if (!rows('users').any((u) => u['id'] != actor['id']))
                      const AcademicEmpty(
                          icon: Icons.people_outline,
                          title: 'Belum ada profil lain',
                          message:
                          'Profil akun aktif akan ditampilkan di sini.'),
                    for (final u in rows('users')
                        .where((u) => u['id'] != actor['id']))
                      Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Card(
                              margin: EdgeInsets.zero,
                              clipBehavior: Clip.antiAlias,
                              child: ExpansionTile(
                                tilePadding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 12),
                                childrenPadding:
                                const EdgeInsets.fromLTRB(8, 0, 8, 12),
                                shape: const Border(),
                                collapsedShape: const Border(),
                                leading: avatar(u, radius: 19),
                                title: Text(displayName(u),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                        color: Color(0xff143259))),
                                subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Text(
                                        '@${u['username']} • ${u['role']}',
                                        style: const TextStyle(
                                            fontSize: 12,
                                            height: 1.5,
                                            color: Color(0xff64748b)))),
                                children: [profileCard(u)],
                              ))),
                    const SizedBox(height: 12),
                  ],
                  if (section == 'Jadwal') ...[
                    if (rows('classes').isEmpty)
                      const AcademicEmpty(
                          icon: Icons.calendar_month_outlined,
                          title: 'Belum ada jadwal',
                          message:
                          'Kelas akan tampil setelah dibuat dan ditetapkan oleh Admin.'),
                    if (admin)
                      FilledButton(
                          onPressed: busy ? null : () => editClass(),
                          child:
                          const Text('Buat kelas & jadwal mengajar')),
                    if (rows('classes').isNotEmpty) compactSchedule(),
                    const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                            'Ketuk jadwal untuk detail lengkap. Perubahan jadwal hanya oleh Admin.',
                            style: TextStyle(
                                fontSize: 11,
                                height: 1.4,
                                color: Color(0xff64748b)))),
                  ],
                  if (section == 'KRS') ...[
                    if (actor['role'] == 'Mahasiswa')
                      Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: pill(
                              'Semester profil: ${data!['profiles']['${actor['id']}']?['semester'] ?? 'belum diisi'}')),
                    if (actor['role'] == 'Mahasiswa')
                      const Padding(
                          padding: EdgeInsets.only(bottom: 12),
                          child: Text(
                              'IPK dihitung dari nilai yang tersedia; bukan syarat pengajuan KRS. Pilihan kelas KRS mengikuti semester pada profil Mahasiswa.')),
                    if (teacher)
                      Text(
                          'Permintaan ACC untuk Anda: ${rows('krs').where((r) => r['status'] == 'pending' && canReview(r)).length} pengajuan.'),
                    if (teacher && !rows('krs').any((r) => canReview(r)))
                      const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                              'Belum ada permintaan ACC untuk Anda. Mahasiswa harus memilih nama Anda sebagai Dosen tujuan saat mengajukan KRS. Setelah ACC, peserta tersedia pada menu Presensi.')),
                    if (actor['role'] == 'Mahasiswa' && rows('krs').isEmpty)
                      const Text(
                          'Belum ada pengajuan KRS. Lengkapi profil, lalu pilih Dosen tujuan ACC saat mengajukan KRS.'),
                    if (actor['role'] == 'Mahasiswa')
                      FilledButton(
                          onPressed: busy ? null : submitKrs,
                          child: const Text(
                              'Ajukan / ajukan ulang KRS revisi')),
                    if (admin)
                      const Text(
                          'Admin memantau KRS; persetujuan hanya oleh Dosen tujuan yang dipilih Mahasiswa.'),
                    for (final r in rows('krs'))
                      Card(
                          child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                  crossAxisAlignment:
                                  CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: [
                                          pill(
                                              '${const {
                                                'pending':
                                                'Menunggu Dosen',
                                                'approved': 'Disetujui',
                                                'revision':
                                                'Perlu revisi'
                                              }[r['status']] ?? r['status']}',
                                              color: r['status'] ==
                                                  'approved'
                                                  ? const Color(0xff087e60)
                                                  : const Color(0xff986300),
                                              background: r['status'] ==
                                                  'approved'
                                                  ? const Color(0xffe0f5ec)
                                                  : const Color(
                                                  0xfffff3d4)),
                                          pill(r['term'] as String)
                                        ]),
                                    const SizedBox(height: 12),
                                    Text(user(r['student']),
                                        style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xff143259))),
                                    const SizedBox(height: 8),
                                    for (final id in r['classes'] as List)
                                      Text(rows('classes')
                                          .where((c) => c['id'] == id)
                                          .isEmpty
                                          ? 'Kelas $id'
                                          : classLabel(rows('classes')
                                          .firstWhere(
                                              (c) => c['id'] == id))),
                                    if (r['semester'] != null)
                                      Text(
                                          'Semester pengajuan: ${r['semester']}'),
                                    Text(
                                        'Dosen tujuan ACC: ${targetOf(r) == null ? 'Belum dipilih' : user(targetOf(r))}'),
                                    Text('Catatan: ${r['note']}'),
                                    if (teacher && !canReview(r))
                                      const Text(
                                          'Pemantauan PA • ACC ditujukan kepada Dosen lain.',
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: Color(0xff64748b))),
                                    if (actor['role'] == 'Mahasiswa' &&
                                        r['status'] == 'pending')
                                      TextButton.icon(
                                          onPressed: busy
                                              ? null
                                              : () => redirect(r),
                                          icon:
                                          const Icon(Icons.swap_horiz),
                                          label: const Text(
                                              'Pilih / ganti Dosen tujuan')),
                                    if (canReview(r))
                                      Wrap(children: [
                                        if (r['status'] == 'pending')
                                          TextButton(
                                              onPressed: busy
                                                  ? null
                                                  : () => review(r, true),
                                              child: const Text('ACC KRS')),
                                        TextButton(
                                            onPressed: busy
                                                ? null
                                                : () => review(r, false),
                                            child:
                                            const Text('Minta revisi'))
                                      ]),
                                  ]))),
                  ],
                  if (section == 'Presensi' || section == 'Nilai') ...[
                    if (!(section == 'Presensi' && (teacher || admin)) &&
                        rows(section == 'Presensi'
                            ? 'attendance'
                            : 'grades')
                            .isEmpty)
                      AcademicEmpty(
                          icon: section == 'Presensi'
                              ? Icons.fact_check_outlined
                              : Icons.insights_outlined,
                          title: section == 'Presensi'
                              ? 'Belum ada catatan kehadiran'
                              : 'Belum ada nilai',
                          message: (teacher ||
                              (admin && section == 'Nilai'))
                              ? 'Pilih kelas di bawah untuk mulai mencatat.'
                              : 'Data tampil setelah dicatat oleh Dosen pengampu.'),
                    if (teacher)
                      Text(section == 'Presensi'
                          ? 'Peserta dikelompokkan menurut ruang jadwal, lalu kelas. Satu akun satu baris per kelas; status disimpan untuk tanggal yang dipilih.'
                          : 'Input nilai tetap khusus Dosen pengampu atau Admin.'),
                    if (section == 'Presensi' && (teacher || admin))
                      attendanceToolbar(),
                    if (section == 'Presensi' && (teacher || admin))
                      ...attendanceByRoom(),
                    if (teacher &&
                        actionableClasses(section == 'Presensi').isEmpty)
                      const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                              'Belum ada kelas yang dapat dicatat di menu ini. Untuk presensi, ACC permintaan Mahasiswa terlebih dahulu. Untuk nilai, Anda harus pengampu kelas.')),
                    if (admin)
                      Text(section == 'Nilai'
                          ? 'Admin memasukkan nilai berdasarkan penilaian dari Dosen. Pilih kelas dan Mahasiswa dengan KRS disetujui. Catat sumber nilai pada kolom catatan.'
                          : 'Admin hanya memantau presensi. Kehadiran dicatat pengampu atau Dosen pilihan yang telah ACC peserta terkait.'),
                    if (section == 'Nilai' && (teacher || admin))
                      for (final c
                      in actionableClasses(section == 'Presensi'))
                        Card(
                            child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                    children: [
                                      Text(classLabel(c),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold)),
                                      Text(
                                          '${rosterCount(c)} Mahasiswa dapat dipilih pada menu ini'),
                                      if (teacher &&
                                          c['teacher'] != actor['id'])
                                        const Text(
                                            'Akses presensi dari ACC Anda • bukan pengampu kelas',
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: Color(0xff64748b))),
                                      FilledButton.icon(
                                          onPressed: busy
                                              ? null
                                              : () => classRoster(
                                              c, section == 'Presensi'),
                                          icon: Icon(section == 'Presensi'
                                              ? Icons.fact_check
                                              : Icons.grading),
                                          label: Text(section == 'Presensi'
                                              ? 'Catat presensi'
                                              : admin
                                              ? 'Masukkan nilai dari Dosen'
                                              : 'Input / ubah nilai')),
                                    ]))),
                    if (section == 'Presensi' && !teacher && !admin)
                      for (final r in rows('attendance'))
                        Card(
                            child: ListTile(
                                title: Text(user(r['student'])),
                                subtitle: Text(
                                    '${rows('classes').where((c) => c['id'] == r['class']).map((c) => classLabel(c)).join()}\n${r['date']} • ${r['status']}'))),
                    if (section == 'Nilai') ...[
                      ...compactGradeCards(),
                      const Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Text(
                              'IPK = jumlah (bobot nilai × SKS) ÷ SKS yang dihitung. '
                                  'A=4, B=3, C=2, D=1, E=0. Pengulangan memakai periode terbaru yang sudah dinilai. '
                                  'Ini ringkasan data lokal, bukan transkrip resmi.',
                              style: TextStyle(
                                  fontSize: 11,
                                  height: 1.5,
                                  color: Color(0xff64748b)))),
                    ],
                  ],
                  if (section == 'Bimbingan') ...[
                    if (rows('guidance').isEmpty)
                      const AcademicEmpty(
                          icon: Icons.forum_outlined,
                          title: 'Belum ada catatan bimbingan',
                          message:
                          'Catatan pendampingan dari Dosen PA akan tampil di sini.'),
                    if (teacher)
                      FilledButton(
                          onPressed: busy ? null : addGuidance,
                          child: const Text('Tambah catatan bimbingan')),
                    for (final r in rows('guidance'))
                      Card(
                          child: ListTile(
                              title: Text(
                                  '${user(r['student'])} • ${r['topic']}'),
                              subtitle: Text(
                                  '${r['date']} • PA: ${user(r['teacher'])}\n${r['note']}'))),
                  ],
                ])),
      ));
}

class AcademicField {
  AcademicField(this.key, this.label,
      {this.initial = '', this.lines = 1, this.numeric = false, this.choices});
  final String key, label, initial;
  final int lines;
  final bool numeric;
  final Map<String, String>? choices;
}

class AcademicForm extends StatefulWidget {
  const AcademicForm({super.key, required this.title, required this.fields});
  final String title;
  final List<AcademicField> fields;
  @override
  State<AcademicForm> createState() => _AcademicFormState();
}

class _AcademicFormState extends State<AcademicForm> {
  late final Map<String, TextEditingController> controllers;
  @override
  void initState() {
    super.initState();
    controllers = {
      for (final f in widget.fields)
        f.key: TextEditingController(text: f.initial)
    };
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Theme(
      data: academicUiTheme(context),
      child: Scaffold(
          appBar: AppBar(title: Text(widget.title)),
          body: ListView(padding: const EdgeInsets.all(20), children: [
            const Padding(
                padding: EdgeInsets.only(bottom: 20),
                child: Text(
                    'Lengkapi informasi di bawah. Perubahan tersimpan lokal pada perangkat ini.',
                    style: TextStyle(
                        color: Color(0xff64748b), fontSize: 13, height: 1.5))),
            for (final f in widget.fields)
              Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: f.choices != null
                      ? DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue:
                      f.choices!.containsKey(controllers[f.key]!.text)
                          ? controllers[f.key]!.text
                          : null,
                      decoration: InputDecoration(labelText: f.label),
                      items: [
                        for (final e in f.choices!.entries)
                          DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis))
                      ],
                      onChanged: (v) => controllers[f.key]!.text = v ?? '')
                      : TextField(
                      controller: controllers[f.key],
                      minLines: f.lines,
                      maxLines: f.lines,
                      maxLength: f.key == 'bio'
                          ? 2000
                          : f.key == 'note'
                          ? 4000
                          : f.key == 'skills'
                          ? 1000
                          : 160,
                      keyboardType: f.numeric
                          ? const TextInputType.numberWithOptions(
                          decimal: true)
                          : f.lines > 1
                          ? TextInputType.multiline
                          : TextInputType.text,
                      decoration: InputDecoration(labelText: f.label))),
            FilledButton(
                onPressed: () => Navigator.pop(context,
                    {for (final e in controllers.entries) e.key: e.value.text}),
                child: const Text('Simpan / lanjutkan')),
          ])));
}

ThemeData academicUiTheme(BuildContext context) => Theme.of(context).copyWith(
  scaffoldBackgroundColor: const Color(0xfff3f6fb),
  colorScheme: Theme.of(context).colorScheme.copyWith(
      primary: const Color(0xff143259),
      secondary: const Color(0xffffcf40),
      surface: Colors.white),
  appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xff0b1729),
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
  cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 8),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xffe2e8f0)))),
  inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding:
      const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xffd9e2ef))),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xffd9e2ef)))),
  filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
          backgroundColor: const Color(0xff143259),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14)))),
  outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xff143259),
          side: const BorderSide(color: Color(0xffd4deed)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14)))),
);

class AcademicEmpty extends StatelessWidget {
  const AcademicEmpty(
      {super.key,
        required this.icon,
        required this.title,
        required this.message});
  final IconData icon;
  final String title, message;
  @override
  Widget build(BuildContext context) => Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xffe2e8f0))),
      child: Column(children: [
        Container(
            padding: const EdgeInsets.all(14),
            decoration: const BoxDecoration(
                color: Color(0xffedf2fa), shape: BoxShape.circle),
            child: Icon(icon, size: 26, color: const Color(0xff7890b3))),
        const SizedBox(height: 14),
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Color(0xff143259))),
        const SizedBox(height: 8),
        Text(message,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 12, color: Color(0xff64748b), height: 1.5)),
      ]));
}
