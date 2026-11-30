// Tests for the public browser version. Run with:
//   flutter test --dart-define=BROWSER_EDITION=true test/browser_edition_test.dart
// (CI runs them that way). Without the flag they are skipped.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homesafe/app.dart';
import 'package:homesafe/core/content_strings.dart';
import 'package:homesafe/core/demo.dart';
import 'package:homesafe/core/firebase_bootstrap.dart';
import 'package:homesafe/core/pdf_builder.dart';
import 'package:homesafe/core/router.dart';
import 'package:homesafe/core/settings.dart';
import 'package:homesafe/features/checks/rules_repository.dart';
import 'package:homesafe/features/emergency/emergency_config.dart';
import 'package:homesafe/features/emergency/emergency_keywords.dart';
import 'package:homesafe/features/evidence/evidence_repository.dart';
import 'package:homesafe/features/evidence/local_evidence_repository.dart';
import 'package:homesafe/features/evidence/local_store.dart';
import 'package:homesafe/features/letters/letter_templates.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> container({Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  await databaseFactoryMemory.deleteDatabase('homesafe.db');
  final sp = await SharedPreferences.getInstance();
  final c = ProviderContainer(overrides: [
    sharedPreferencesProvider.overrideWithValue(sp),
    emergencyConfigProvider.overrideWithValue(await loadEmergencyConfig(rootBundle)),
    contentCatalogProvider.overrideWithValue(await ContentCatalog.load(rootBundle)),
    emergencyDetectorProvider.overrideWithValue(EmergencyKeywordDetector.fromJsonString(
        File('assets/config/emergency_keywords.json').readAsStringSync())),
    firebaseReadyProvider.overrideWith((ref) async => false),
  ]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const skip = browserEdition ? false : 'run with --dart-define=BROWSER_EDITION=true';

  group('evidence log stored in the browser', () {
    test('uses the local repository, fingerprints text like the server', () async {
      final c = await container();
      final repo = c.read(evidenceRepositoryProvider);
      expect(repo, isA<LocalEvidenceRepository>());

      final id = await repo.addText(EvidenceType.note, 'Qaz iyi gəlir — запах газа');
      final items = await (repo as LocalEvidenceRepository).all();
      expect(items, hasLength(1));
      final item = items.single;
      expect(item.id, id);
      expect(item.onDevice, isTrue);
      expect(item.verified, isTrue);
      // Same canonical form as functions/src/hash.ts.
      final expected = sha256.convert(utf8.encode(jsonEncode([1, id, 'note', 'Qaz iyi gəlir — запах газа', null, null]))).toString();
      expect(item.sha256, expected);
    }, skip: skip);

    test('photos are fingerprinted from their bytes and can be read back', () async {
      final c = await container();
      final repo = c.read(evidenceRepositoryProvider) as LocalEvidenceRepository;
      final bytes = Uint8List.fromList(List.generate(3000, (i) => i % 251));
      final id = await repo.addPhoto(XFile.fromData(bytes, name: 'p.jpg', mimeType: 'image/jpeg'), caption: 'kif');
      final item = (await repo.all()).single;
      expect(item.sha256, sha256.convert(bytes).toString());
      expect(item.storagePath, id);
      expect(await repo.photoBytes(id), bytes);
    }, skip: skip);

    test('items can be hidden but never edited; export sees hidden ones', () async {
      final c = await container();
      final repo = c.read(evidenceRepositoryProvider) as LocalEvidenceRepository;
      final id = await repo.addText(EvidenceType.symptom, 'headache');
      final hash = (await repo.all()).single.sha256;
      await repo.markDeleted(id);
      expect(await repo.all(), isEmpty);
      final hidden = (await repo.all(includeDeleted: true)).single;
      expect(hidden.deleted, isTrue);
      expect(hidden.sha256, hash);
    }, skip: skip);

    test('delete all data wipes evidence, photos and letters', () async {
      final c = await container();
      final repo = c.read(evidenceRepositoryProvider) as LocalEvidenceRepository;
      await repo.addText(EvidenceType.note, 'x');
      final db = await c.read(localDatabaseProvider.future);
      await saveLocalLetter(db, LocalLetter(id: 'l1', templateId: 'leak', recipient: 'landlord', language: 'en', body: 'b', createdAt: DateTime(2026)));
      await LocalEvidenceRepository.wipe(db);
      expect(await repo.all(includeDeleted: true), isEmpty);
      expect(await letterStore.find(db), isEmpty);
    }, skip: skip);
  });

  group('letters and PDFs made in the browser', () {
    test('templates fill every placeholder, like the server', () async {
      final templates = await LetterTemplates.load(rootBundle);
      for (final lang in ['az', 'ru', 'en']) {
        for (final id in ['gas_heater', 'co_alarm_missing', 'damp_mold', 'leak', 'other']) {
          final body = templates.fill(
            templateId: id, language: lang, recipient: 'landlord', name: 'Leyla Məmmədova',
            address: 'Nəsimi r., Bakı', description: 'see {{name}}', date: '30.11.2026', since: '2026-11-01',
          );
          expect(body, contains('Leyla Məmmədova'));
          expect(body, contains('Nəsimi r., Bakı'));
          expect(body, contains('2026-11-01'));
          expect(body, contains('see {{name}}'), reason: 'user text is never expanded');
          expect(body.replaceAll('see {{name}}', ''), isNot(contains('{{')));
        }
      }
    });

    test('letter and report PDFs are real PDFs with the bundled font', () async {
      await initializeDateFormatting();
      final letter = await buildLetterPdf(body: 'Kimə: Ev sahibi\nŞüşə, ğ, ı, ö, ü, ç, ş, ə — ёлка', title: 'Letter');
      expect(String.fromCharCodes(letter.take(5)), '%PDF-');
      final catalog = await ContentCatalog.load(rootBundle);
      final report = await buildReportPdf(
        t: catalog.forLanguage('az'),
        language: 'az',
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 11, 30),
        profile: const [('Rayon', 'Nəsimi')],
        entries: [
          ReportEntry(label: 'Qeyd', time: DateTime(2026, 11, 20), sha256: 'a' * 64, text: 'Kif var'),
          ReportEntry(label: 'Qaz və CO yoxlaması: Təcili', time: DateTime(2026, 11, 21), lines: const ['Səbəb']),
        ],
        noItems: '-',
        disclaimer: 'HomeSafe',
      );
      expect(String.fromCharCodes(report.take(5)), '%PDF-');
      expect(latin1.decode(report, allowInvalid: true), contains('NotoSans'), reason: 'font embedded');
      expect(latin1.decode(letter, allowInvalid: true), contains('NotoSans'));
    });
  });

  group('app in the browser version', () {
    testWidgets('no sign-in: evidence log, letters and chat open as a guest', (tester) async {
      late ProviderContainer c;
      await tester.runAsync(() async {
        c = await container(prefs: {'settings.onboardingDone': true, 'settings.language': 'en'});
        await initializeDateFormatting();
        for (final id in checkIds) {
          await c.read(ruleSetProvider(id).future);
        }
        await c.read(localDatabaseProvider.future);
      });
      tester.view.physicalSize = const Size(1236, 2745);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const HomeSafeApp()));
      await tester.pumpAndSettle();
      expect(find.text('Your home safety'), findsOneWidget);

      // Database streams are real I/O: alternate real time and frames.
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    c.read(routerProvider).push('/evidence');
    await settle();
    expect(find.text('Sign in to use this.'), findsNothing);
    expect(find.textContaining('Saved only in this browser'), findsOneWidget);

    c.read(routerProvider).push('/letters');
    await settle();
    expect(find.text('New letter'), findsOneWidget);

    c.read(routerProvider).push('/chat');
    await settle();
    expect(find.text('The AI assistant is being connected. Please check back soon.'),
        assistantUrl.isEmpty ? findsOneWidget : findsNothing);
    }, skip: !browserEdition);
  });
}
