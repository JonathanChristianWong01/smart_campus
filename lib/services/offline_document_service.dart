import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:read_pdf_text/read_pdf_text.dart';
import 'package:xml/xml.dart';

class OfflineDocumentService {
  static const extensions = [
    'pdf',
    'docx',
    'pptx',
    'txt',
    'md',
    'csv',
    'json',
    'dart',
    'py',
    'js',
    'ts',
    'html',
    'css',
    'cpp',
    'c',
    'h',
    'java',
    'kt',
    'sql',
    'php',
    'yaml',
    'yml',
  ];
  static const _vision = MethodChannel('campus_vision');
  static Future<String> _scanPdf(String path) async {
    final data = await _vision.invokeMapMethod<String, dynamic>('ocrPdf', {
      'path': path,
    });
    final text = data?['text'] as String? ?? '';
    if (text.replaceAll(RegExp(r'\[[^\]]*\]'), '').trim().length < 20)
      throw Exception(
        'PDF belum menghasilkan teks memadai setelah OCR. Pilih halaman/foto lebih jelas; isi tidak akan ditebak.',
      );
    return '[${data?['scope'] ?? 'OCR PDF terbatas'}]\n$text';
  }

  static Future<String> read(String path, String name) async {
    final file = File(path);
    if (await file.length() > 5 * 1024 * 1024)
      throw Exception('Dokumen maksimal 5 MB.');
    final ext = name.split('.').last.toLowerCase();
    if (!extensions.contains(ext))
      throw Exception(
        'Gunakan PDF, DOCX, PPTX, TXT atau kode UTF-8. DOC/PPT biner lama belum didukung.',
      );
    String text;
    if (ext == 'pdf') {
      // If text extraction fails or yields only scan images, try bounded local OCR.
      try {
        final count = await ReadPdfText.getPDFlength(path);
        if (count > 20)
          throw Exception('PDF teks maksimal 20 halaman; pecah file.');
        final parts = await ReadPdfText.getPDFtextPaginated(path);
        if (parts.join().trim().length < 20) {
          text = await _scanPdf(path);
        } else {
          text = parts
              .asMap()
              .entries
              .map((e) => '[halaman ${e.key + 1}]\n${e.value}')
              .join('\n');
        }
      } on PlatformException {
        text = await _scanPdf(path);
      }
    } else if (ext == 'docx' || ext == 'pptx') {
      final archive = ZipDecoder().decodeBytes(
        await file.readAsBytes(),
        verify: false,
      );
      if (archive.length > 1000 ||
          archive.files.fold<int>(0, (n, f) => n + f.size) > 20 * 1024 * 1024)
        throw Exception(
          'Dokumen Office terlalu kompleks/besar setelah dibuka.',
        );
      String extract(dynamic item) {
        if (item == null || item.size > 4 * 1024 * 1024)
          throw Exception('XML dokumen tidak didukung.');
        final xml = XmlDocument.parse(utf8.decode(item.content as List<int>));
        return xml.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'p')
            .map(
              (p) => p.descendants
              .whereType<XmlElement>()
              .where((e) => e.name.local == 't')
              .map((e) => e.innerText)
              .join(),
        )
            .join('\n');
      }

      if (ext == 'docx') {
        text = extract(archive.findFile('word/document.xml'));
      } else {
        final slides = archive.files
            .where(
              (f) => RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(f.name),
        )
            .toList();
        int number(String name) =>
            int.parse(RegExp(r'slide(\d+)\.xml$').firstMatch(name)!.group(1)!);
        slides.sort((a, b) => number(a.name).compareTo(number(b.name)));
        if (slides.isEmpty || slides.length > 20)
          throw Exception(
            'PPTX maksimal 20 slide dengan teks; ekspor bagian yang diperlukan.',
          );
        text = slides
            .map((f) => '[slide ${number(f.name)}]\n${extract(f)}')
            .join('\n');
      }
    } else {
      text = utf8.decode(await file.readAsBytes());
      if (text.contains('\u0000'))
        throw Exception('Berkas biner tidak didukung.');
    }
    if (text.replaceAll(RegExp(r'\[[^\]]*\]'), '').trim().isEmpty)
      throw Exception('Tidak ada teks terbaca. Isi bahan tidak akan ditebak.');
    final truncated = text.length > 50000;
    return '[File: $name; teks/gambar/layout tidak seluruhnya dipahami.${truncated ? ' Ekstraksi dibatasi 50.000 karakter pertama.' : ''}]\n${text.substring(0, text.length.clamp(0, 50000))}';
  }
}
