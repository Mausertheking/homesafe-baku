import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/analytics.dart';
import '../../core/callables.dart';
import '../../core/content_strings.dart';
import '../../core/demo.dart';
import '../../core/pdf_builder.dart';
import '../../core/platform/platform.dart';
import '../../core/settings.dart';
import '../../core/widgets.dart';
import '../../l10n/app_localizations.dart';
import '../checks/rules_repository.dart';
import '../home_profile/home_profile.dart';
import 'evidence_repository.dart';
import 'local_evidence_repository.dart';

/// Pick a date range; the generateReport function builds the PDF and returns
/// a short-lived signed link.
class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({super.key});

  @override
  ConsumerState<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends ConsumerState<ReportScreen> {
  late DateTimeRange _range = DateTimeRange(
    start: DateTime.now().subtract(const Duration(days: 90)),
    end: DateTime.now(),
  );
  bool _busy = false;
  String? _url;
  String? _error;

  Future<void> _pick(bool start) async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDate: start ? _range.start : _range.end,
    );
    if (picked == null) return;
    setState(() {
      _url = null;
      final s = start ? picked : _range.start;
      final e = start ? _range.end : picked;
      _range = s.isAfter(e) ? DateTimeRange(start: e, end: s) : DateTimeRange(start: s, end: e);
    });
  }

  Future<void> _generate() async {
    final l = AppLocalizations.of(context);
    if (browserEdition) return _generateInBrowser(l);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await ref.read(callablesProvider).call('generateReport', {
        'homeId': ref.read(homeProfileProvider).id,
        'from': DateTime(_range.start.year, _range.start.month, _range.start.day).toUtc().toIso8601String(),
        'to': DateTime(_range.end.year, _range.end.month, _range.end.day, 23, 59, 59).toUtc().toIso8601String(),
        'language': ref.read(settingsProvider).language,
      }, timeout: const Duration(seconds: 120));
      ref.read(analyticsProvider).log('report_generated');
      setState(() => _url = res['url'] as String?);
    } on BackendUnavailable {
      setState(() => _error = l.backendUnavailable);
    } catch (_) {
      setState(() => _error = l.errorGeneric);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Browser version: build the PDF on this device from the local evidence log
  /// and download it.
  Future<void> _generateInBrowser(AppLocalizations l) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final lang = ref.read(settingsProvider).language;
      final t = ref.read(contentStringsProvider);
      final profile = ref.read(homeProfileProvider);
      final repo = ref.read(evidenceRepositoryProvider) as LocalEvidenceRepository;
      final from = DateTime(_range.start.year, _range.start.month, _range.start.day);
      final to = DateTime(_range.end.year, _range.end.month, _range.end.day, 23, 59, 59);
      final items = (await repo.all()).where((e) {
        final at = e.createdAt?.toLocal();
        return at != null && !at.isBefore(from) && !at.isAfter(to);
      }).toList();
      final gas = await ref.read(ruleSetProvider('gas_co').future);
      final damp = await ref.read(ruleSetProvider('damp_mold').future);
      final reasonOf = {for (final r in [...gas.rules, ...damp.rules]) r.id: r.result.reasonKey};

      final entries = <ReportEntry>[];
      for (final e in items) {
        var label = _typeLabel(l, e.type);
        var text = e.text;
        final lines = <String>[];
        if (e.type == EvidenceType.check) {
          try {
            final j = jsonDecode(e.text) as Map<String, dynamic>;
            final level = switch (j['level']) { 'red' => l.levelRed, 'amber' => l.levelAmber, _ => l.levelGreen };
            label = '${j['check'] == 'gas_co' ? l.checkGasTitle : l.checkDampTitle}: $level';
            for (final id in (j['matchedRuleIds'] as List? ?? const [])) {
              final key = reasonOf[id];
              if (key != null) lines.add(t(key));
            }
            if (lines.isEmpty) lines.add(t('rule.default.reason'));
            text = '';
          } catch (_) {}
        }
        entries.add(ReportEntry(
          label: label,
          time: e.createdAt,
          sha256: e.sha256,
          text: text,
          lines: lines,
          photo: e.storagePath == null ? null : await repo.photoBytes(e.storagePath!),
        ));
      }

      String v(String? key) => key == null ? '—' : l.lookupProfileValue(key);
      final bytes = await buildReportPdf(
        t: t,
        language: lang,
        from: from,
        to: to,
        profile: [
          (l.profileRole, v(switch (profile.role) { 'renter' => 'roleRenter', 'owner' => 'roleOwner', _ => null })),
          (l.profileDistrict, profile.district == null ? '—' : t('district.${profile.district}')),
          (l.profileHeating, v(_heatingKey(profile.heatingType))),
          (l.profileWaterHeater, v(_heaterKey(profile.heaterLocation))),
          (l.profileCoAlarm, v(switch (profile.hasCoAlarm) { 'yes' => 'yes', 'no' => 'no', 'not_sure' => 'notSure', _ => null })),
        ],
        entries: entries,
        noItems: t('report.no_items'),
        disclaimer: t('report.disclaimer'),
      );
      await saveFile(bytes, 'HomeSafe-report-${DateFormat('yyyy-MM-dd').format(DateTime.now())}.pdf', 'application/pdf');
      ref.read(analyticsProvider).log('report_generated');
      if (mounted) setState(() => _url = 'downloaded');
    } catch (e) {
      debugPrint('report failed: $e');
      if (mounted) setState(() => _error = l.errorGeneric);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _typeLabel(AppLocalizations l, EvidenceType t) => switch (t) {
        EvidenceType.photo => l.evidenceTypePhoto,
        EvidenceType.note => l.evidenceTypeNote,
        EvidenceType.symptom => l.evidenceTypeSymptom,
        EvidenceType.check => l.evidenceTypeCheck,
        EvidenceType.letter => l.evidenceTypeLetter,
      };

  static String? _heatingKey(String? v) => switch (v) {
        'individual_gas_heater' => 'heatingIndividualGas',
        'gas_boiler' => 'heatingGasBoiler',
        'central_heating' => 'heatingCentral',
        'electric' => 'heatingElectric',
        'other' => 'heatingOther',
        _ => null,
      };

  static String? _heaterKey(String? v) => switch (v) {
        'bathroom' => 'waterHeaterBathroom',
        'kitchen' => 'waterHeaterKitchen',
        'other' => 'waterHeaterOther',
        'none' => 'waterHeaterNone',
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final fmt = DateFormat.yMMMd(ref.watch(settingsProvider.select((s) => s.language)));
    return Scaffold(
      appBar: AppBar(title: Text(l.reportTitle), actions: const [EmergencyAction()]),
      body: SafeArea(
        child: PageBody(children: [
          Text(l.reportIntro, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 20),
          ListTile(
            title: Text(l.reportFrom),
            subtitle: Text(fmt.format(_range.start), style: const TextStyle(fontSize: 18)),
            trailing: const Icon(Icons.edit_calendar),
            onTap: () => _pick(true),
          ),
          ListTile(
            title: Text(l.reportTo),
            subtitle: Text(fmt.format(_range.end), style: const TextStyle(fontSize: 18)),
            trailing: const Icon(Icons.edit_calendar),
            onTap: () => _pick(false),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : _generate,
            icon: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.picture_as_pdf),
            label: Text(_busy ? l.reportGenerating : l.reportGenerate),
          ),
          if (_error != null) ...[const SizedBox(height: 16), NoticeBanner(text: _error!, icon: Icons.error_outline)],
          if (_url != null && browserEdition) ...[
            const SizedBox(height: 20),
            NoticeBanner(text: l.reportReady, icon: Icons.check_circle_outline),
          ],
          if (_url != null && !browserEdition) ...[
            const SizedBox(height: 20),
            NoticeBanner(text: '${l.reportReady} ${l.reportLinkExpires}', icon: Icons.check_circle_outline),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse(_url!), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new),
              label: Text(l.reportOpen),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Profile value ids (the same keys the server maps in functions/src/i18n.ts).
extension on AppLocalizations {
  String lookupProfileValue(String key) => switch (key) {
        'roleRenter' => roleRenter,
        'roleOwner' => roleOwner,
        'heatingIndividualGas' => heatingIndividualGas,
        'heatingGasBoiler' => heatingGasBoiler,
        'heatingCentral' => heatingCentral,
        'heatingElectric' => heatingElectric,
        'heatingOther' => heatingOther,
        'waterHeaterBathroom' => waterHeaterBathroom,
        'waterHeaterKitchen' => waterHeaterKitchen,
        'waterHeaterOther' => waterHeaterOther,
        'waterHeaterNone' => waterHeaterNone,
        'yes' => yes,
        'no' => no,
        'notSure' => notSure,
        _ => key,
      };
}
