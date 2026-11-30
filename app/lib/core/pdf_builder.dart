
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'content_strings.dart';

/// PDFs made in the browser edition (the full app makes them on the server).
/// Noto Sans is bundled with the app, so Azerbaijani and Cyrillic render.
class PdfFonts {
  PdfFonts(this.regular, this.bold);
  final pw.Font regular;
  final pw.Font bold;

  static PdfFonts? _cache;
  static Future<PdfFonts> load() async => _cache ??= PdfFonts(
        pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Regular.ttf')),
        pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Bold.ttf')),
      );
}

const _teal = PdfColor.fromInt(0xFF0E6E7E);
const _grey = PdfColor.fromInt(0xFF555555);

pw.ThemeData _theme(PdfFonts f) => pw.ThemeData.withFont(base: f.regular, bold: f.bold);

Future<Uint8List> buildLetterPdf({required String body, required String title}) async {
  final fonts = await PdfFonts.load();
  final doc = pw.Document(title: title, creator: 'HomeSafe', theme: _theme(fonts));
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(56),
    build: (_) => [
      for (final para in body.split('\n'))
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 3),
          child: pw.Text(para, style: const pw.TextStyle(fontSize: 12, lineSpacing: 3)),
        ),
    ],
  ));
  return doc.save();
}

/// One item in the report.
class ReportEntry {
  const ReportEntry({required this.label, required this.time, this.sha256, this.text = '', this.photo, this.lines = const []});
  final String label;
  final DateTime? time;
  final String? sha256;
  final String text;
  final Uint8List? photo;
  final List<String> lines;
}

Future<Uint8List> buildReportPdf({
  required ContentStrings t,
  required String language,
  required DateTime from,
  required DateTime to,
  required List<(String, String)> profile,
  required List<ReportEntry> entries,
  required String noItems,
  required String disclaimer,
}) async {
  final fonts = await PdfFonts.load();
  final dateTime = DateFormat.yMMMd(language).add_Hm();
  final date = DateFormat.yMMMMd(language);
  String fill(String key, Map<String, String> p) =>
      p.entries.fold(t(key), (s, e) => s.replaceAll('{${e.key}}', e.value));

  final doc = pw.Document(title: t('report.title'), creator: 'HomeSafe', theme: _theme(fonts));
  pw.Widget heading(String s) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 18, bottom: 6),
        child: pw.Text(s, style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: _teal)),
      );

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(48),
    footer: (ctx) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text('HomeSafe · ${ctx.pageNumber}/${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: _grey)),
    ),
    build: (_) => [
      pw.Text(t('report.title'), style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 4),
      pw.Text(fill('report.generated', {'date': dateTime.format(DateTime.now())}),
          style: const pw.TextStyle(fontSize: 10, color: _grey)),
      pw.Text(fill('report.period', {'from': date.format(from), 'to': date.format(to)}),
          style: const pw.TextStyle(fontSize: 10, color: _grey)),
      heading(t('report.section.home')),
      for (final (label, value) in profile)
        pw.RichText(
          text: pw.TextSpan(children: [
            pw.TextSpan(text: '$label ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5)),
            pw.TextSpan(text: value, style: const pw.TextStyle(fontSize: 10.5)),
          ]),
        ),
      heading(t('report.section.evidence')),
      if (entries.isEmpty) pw.Text(noItems),
      for (final e in entries)
        pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 12),
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.grey300),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(e.label, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11.5)),
            if (e.time != null)
              pw.Text('${t('report.field.recorded_device')}: ${dateTime.format(e.time!.toLocal())}',
                  style: const pw.TextStyle(fontSize: 9, color: _grey)),
            if (e.sha256 != null)
              pw.Text('${t('report.field.hash')}: ${e.sha256}', style: const pw.TextStyle(fontSize: 8, color: _grey)),
            if (e.photo != null) ...[
              pw.SizedBox(height: 6),
              pw.Image(pw.MemoryImage(e.photo!), height: 200, fit: pw.BoxFit.contain),
            ],
            for (final line in e.lines) pw.Bullet(text: line, style: const pw.TextStyle(fontSize: 10)),
            if (e.text.isNotEmpty) ...[pw.SizedBox(height: 4), pw.Text(e.text, style: const pw.TextStyle(fontSize: 10))],
          ]),
        ),
      pw.Divider(color: PdfColors.grey400),
      pw.Text(t('report.footer_device'), style: const pw.TextStyle(fontSize: 8.5, color: _grey)),
      pw.SizedBox(height: 4),
      pw.Text(disclaimer, style: const pw.TextStyle(fontSize: 8.5, color: _grey)),
    ],
  ));
  return doc.save();
}
