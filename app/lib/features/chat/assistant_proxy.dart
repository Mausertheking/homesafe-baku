import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/demo.dart';
import '../../core/settings.dart';
import '../checks/check_history.dart';
import '../home_profile/home_profile.dart';

/// Thrown with a code the chat screen maps to a message.
class AssistantException implements Exception {
  AssistantException(this.code);
  final String code; // resource-exhausted | unavailable | error
}

/// Browser version: asks the HomeSafe assistant proxy (supabase/functions/
/// homesafe-ask). The proxy holds the Gemini key; this app never sees it.
/// Only safety facts are sent (no name, email or address).
class AssistantProxy {
  AssistantProxy(this._ref, {http.Client? client}) : _client = client ?? http.Client();
  final Ref _ref;
  final http.Client _client;

  bool get available => assistantUrl.isNotEmpty;

  Future<Map<String, dynamic>> ask(String message, {String? photoBase64}) async {
    final profile = _ref.read(homeProfileProvider);
    final history = _ref.read(checkHistoryProvider);
    Map<String, Object?>? latest;
    if (history.isNotEmpty) {
      final outcome = await _ref.read(checkHistoryProvider.notifier).reopen(history.first);
      latest = {
        'check': history.first.checkId,
        'level': outcome.evaluation.level.name,
        'matchedRuleIds': outcome.evaluation.matchedRuleIds,
        'date': history.first.at.toIso8601String().substring(0, 10),
      };
    }
    final http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse(assistantUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'message': message,
              'language': _ref.read(settingsProvider).language,
              'profile': {
                'role': profile.role,
                'district': profile.district,
                'buildingAgeBand': profile.buildingAgeBand,
                'heatingType': profile.heatingType,
                'heaterLocation': profile.heaterLocation,
                'hasCoAlarm': profile.hasCoAlarm,
              },
              'latestCheck': ?latest,
              if (photoBase64 != null) 'photo': {'mimeType': 'image/jpeg', 'data': photoBase64},
            }),
          )
          .timeout(const Duration(seconds: 60));
    } catch (_) {
      throw AssistantException('unavailable');
    }
    if (res.statusCode == 429) throw AssistantException('resource-exhausted');
    if (res.statusCode != 200) throw AssistantException('unavailable');
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }
}

final assistantProxyProvider = Provider<AssistantProxy>(AssistantProxy.new);
