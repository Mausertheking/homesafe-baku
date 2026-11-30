import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The same draft templates the server uses (shared/letters.json), filled in
/// the browser edition without a server. Mirrors functions/src/letterTemplates.ts.
class LetterTemplates {
  LetterTemplates(this._json);
  final Map<String, dynamic> _json;

  static Future<LetterTemplates> load(AssetBundle bundle) async =>
      LetterTemplates(jsonDecode(await bundle.loadString('assets/legal/letters.json')) as Map<String, dynamic>);

  String fill({
    required String templateId,
    required String language,
    required String recipient,
    required String name,
    required String address,
    required String description,
    required String date,
    String recipientName = '',
    String since = '',
  }) {
    final t = (_json['templates'] as Map)[templateId] as Map? ?? (_json['templates'] as Map)['other'] as Map;
    final recipients = _json['recipients'] as Map;
    String pick(Map m) => (m[language] ?? m['en']) as String;
    final values = <String, String>{
      'recipient': recipientName.trim().isNotEmpty
          ? recipientName.trim()
          : pick((recipients[recipient] ?? recipients['other']) as Map),
      'name': name.trim(),
      'address': address.trim(),
      'date': date,
      'subject': pick(t['subject'] as Map),
      'problem': pick(t['problem'] as Map),
      'request': pick(t['request'] as Map),
      'description': description.trim(),
      'sinceLine': since.trim().isEmpty ? '' : pick(_json['sinceLine'] as Map).replaceAll('{{since}}', since.trim()),
    };
    // Single pass, so user text containing "{{...}}" is never re-expanded.
    return pick(_json['body'] as Map)
        .replaceAllMapped(RegExp(r'\{\{(\w+)\}\}'), (m) => values[m[1]] ?? '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n');
  }
}

final letterTemplatesProvider = FutureProvider<LetterTemplates>((ref) => LetterTemplates.load(rootBundle));
