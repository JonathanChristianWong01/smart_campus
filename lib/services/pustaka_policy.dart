int pustakaLateDays(String due, DateTime cutoff) {
  final d = DateTime.parse(due);
  final days = DateTime.utc(
    cutoff.year,
    cutoff.month,
    cutoff.day,
  ).difference(DateTime.utc(d.year, d.month, d.day)).inDays;
  return days < 0 ? 0 : days;
}

String pustakaDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String pustakaRupiah(int amount) {
  final text = amount.toString();
  final out = StringBuffer();
  for (int i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) {
      out.write('.');
    }
    out.write(text[i]);
  }
  return 'Rp$out';
}

Uri pustakaHttps(String value) {
  final uri = Uri.tryParse(value.trim());
  if (value.length > 2000 ||
      uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    throw Exception('Tautan harus HTTPS yang sah, tanpa username/password.');
  }
  return uri;
}

Uri pustakaScholar(String query) =>
    Uri.https('scholar.google.com', '/scholar', {'q': query.trim()});
Uri pustakaSinta() => Uri.https('sinta.kemdiktisaintek.go.id', '/journals');
String pustakaStatus(String status) =>
    const {
      'pending': 'Menunggu validasi',
      'approved': 'Disetujui',
      'ready': 'Siap diambil',
      'extension_pending': 'Perpanjangan menunggu',
      'rejected': 'Ditolak',
      'archived': 'Diarsipkan',
      'requested': 'Menunggu persetujuan',
      'borrowed': 'Dipinjam',
      'return_requested': 'Menunggu konfirmasi kembali',
      'returned': 'Dikembalikan',
      'cancelled': 'Dibatalkan',
      'unpaid': 'Belum lunas',
      'paid': 'Lunas',
    }[status] ??
        status;
