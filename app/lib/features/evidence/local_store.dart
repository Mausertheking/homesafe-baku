import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sembast/sembast.dart';

import '../../core/platform/platform.dart';
import '../home_profile/home_profile.dart';

/// Browser edition storage (IndexedDB through sembast). Everything a visitor
/// creates stays in their own browser: nothing is uploaded anywhere.
final localDatabaseProvider = FutureProvider<Database>((ref) async {
  final db = await localDatabaseFactory.openDatabase('homesafe.db');
  ref.onDispose(db.close);
  return db;
});

final evidenceStore = stringMapStoreFactory.store('evidence');
final photoStore = StoreRef<String, String>('photos'); // id -> base64 JPEG
final letterStore = stringMapStoreFactory.store('letters');

/// Same canonical form as the server (functions/src/hash.ts), so a fingerprint
/// computed here can be checked the same way:
///   sha256(JSON.stringify([1, itemId, type, text, checkId|null, letterId|null]))
String canonicalText({
  required String itemId,
  required String type,
  required String text,
  String? checkId,
  String? letterId,
}) =>
    jsonEncode([1, itemId, type, text, checkId, letterId]);

String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

String fingerprintText({
  required String itemId,
  required String type,
  required String text,
  String? checkId,
  String? letterId,
}) =>
    sha256Hex(utf8.encode(canonicalText(itemId: itemId, type: type, text: text, checkId: checkId, letterId: letterId)));

String fingerprintBytes(Uint8List bytes) => sha256Hex(bytes);

/// Letters written in the browser edition.
class LocalLetter {
  const LocalLetter({
    required this.id,
    required this.templateId,
    required this.recipient,
    required this.language,
    required this.body,
    required this.createdAt,
  });

  final String id;
  final String templateId;
  final String recipient;
  final String language;
  final String body;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
        'templateId': templateId,
        'recipient': recipient,
        'language': language,
        'body': body,
        'createdAt': createdAt.toIso8601String(),
      };

  static LocalLetter fromJson(String id, Map<String, Object?> j) => LocalLetter(
        id: id,
        templateId: j['templateId'] as String,
        recipient: j['recipient'] as String,
        language: j['language'] as String,
        body: j['body'] as String,
        createdAt: DateTime.parse(j['createdAt'] as String),
      );
}

final localLettersProvider = StreamProvider.autoDispose<List<LocalLetter>>((ref) async* {
  final db = await ref.watch(localDatabaseProvider.future);
  yield* letterStore
      .query(finder: Finder(sortOrders: [SortOrder('createdAt', false)]))
      .onSnapshots(db)
      .map((snaps) => [for (final s in snaps) LocalLetter.fromJson(s.key, s.value)]);
});

Future<String> saveLocalLetter(Database db, LocalLetter letter) async {
  await letterStore.record(letter.id).put(db, letter.toJson());
  return letter.id;
}

String newLocalId() => newId();
