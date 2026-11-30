import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sembast/sembast.dart';

import 'evidence_repository.dart';
import 'local_store.dart';

/// Browser edition evidence log: IndexedDB in the visitor's browser. Items are
/// fingerprinted on the device with the same SHA-256 form as the server, and
/// like the server version they can only be hidden, never edited.
class LocalEvidenceRepository implements EvidenceRepository {
  LocalEvidenceRepository(this._ref);
  final Ref _ref;

  Future<Database> get _db => _ref.read(localDatabaseProvider.future);

  static EvidenceItem _fromRecord(String id, Map<String, Object?> v) => EvidenceItem(
        id: id,
        type: EvidenceType.values.firstWhere((t) => t.name == v['type'], orElse: () => EvidenceType.note),
        text: v['text'] as String? ?? '',
        deleted: v['deleted'] == true,
        storagePath: v['photo'] == true ? id : null,
        sha256: v['sha256'] as String?,
        serverTime: DateTime.tryParse(v['createdAt'] as String? ?? ''),
        createdAt: DateTime.tryParse(v['createdAt'] as String? ?? ''),
        checkId: v['checkId'] as String?,
        letterId: v['letterId'] as String?,
        onDevice: true,
      );

  @override
  Stream<List<EvidenceItem>> watch() async* {
    final db = await _db;
    yield* evidenceStore
        .query(finder: Finder(filter: Filter.notEquals('deleted', true), sortOrders: [SortOrder('createdAt', false)]))
        .onSnapshots(db)
        .map((snaps) => [for (final s in snaps) _fromRecord(s.key, s.value)]);
  }

  @override
  Future<String> addText(EvidenceType type, String text, {String? checkId, String? letterId}) async {
    assert(type != EvidenceType.photo);
    final db = await _db;
    final id = newLocalId();
    await evidenceStore.record(id).put(db, {
      'type': type.name,
      'text': text,
      'checkId': checkId,
      'letterId': letterId,
      'deleted': false,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'sha256': fingerprintText(itemId: id, type: type.name, text: text, checkId: checkId, letterId: letterId),
      'hashVersion': 1,
    });
    return id;
  }

  @override
  Future<String> addPhoto(XFile photo, {String caption = ''}) async {
    final db = await _db;
    final id = newLocalId();
    final bytes = await photo.readAsBytes();
    await db.transaction((txn) async {
      await photoStore.record(id).put(txn, base64Encode(bytes));
      await evidenceStore.record(id).put(txn, {
        'type': EvidenceType.photo.name,
        'text': caption,
        'photo': true,
        'deleted': false,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'sha256': fingerprintBytes(bytes),
        'fileSize': bytes.length,
        'hashVersion': 1,
      });
    });
    return id;
  }

  @override
  Future<void> markDeleted(String itemId) async {
    final db = await _db;
    await evidenceStore.record(itemId).update(db, {
      'deleted': true,
      'deletedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  @override
  Future<Uint8List?> photoBytes(String storagePath) async {
    final b64 = await photoStore.record(storagePath).get(await _db);
    return b64 == null ? null : base64Decode(b64);
  }

  /// Everything, for the report and the data export.
  Future<List<EvidenceItem>> all({bool includeDeleted = false}) async {
    final db = await _db;
    final snaps = await evidenceStore.find(db, finder: Finder(sortOrders: [SortOrder('createdAt')]));
    return [
      for (final s in snaps)
        if (includeDeleted || s.value['deleted'] != true) _fromRecord(s.key, s.value),
    ];
  }

  /// "Delete all my data" in the browser edition.
  static Future<void> wipe(Database db) async {
    await evidenceStore.delete(db);
    await photoStore.delete(db);
    await letterStore.delete(db);
  }
}
