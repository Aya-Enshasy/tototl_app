import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Secure, account-scoped persistence for text drafts that may have been saved
/// by the server before a connection timeout. Never reassigns client_id.
/// Attachment paths aren't persisted because temporary OS paths can expire.
class ChatPendingStorage {
  ChatPendingStorage._();
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static Future<void> _writeTail = Future<void>.value();
  static String _key(String userId, int contractId) =>
      'tototl_chat_pending_v1_${userId}_$contractId';

  static Future<List<PendingChatDraft>> load(String userId, int contractId) async {
    try {
      final raw = await _storage.read(key: _key(userId, contractId));
      if (raw == null || raw.isEmpty) return [];
      final value = jsonDecode(raw);
      if (value is! List) return [];
      return value.whereType<Map>().map((raw) =>
          PendingChatDraft.fromMap(Map<String, dynamic>.from(raw)))
          .where((draft) => draft.uuid.isNotEmpty && draft.text.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(String userId, int contractId,
      List<PendingChatDraft> drafts) {
    // Snapshot eagerly. Serialized writes ensure older snapshots do not
    // overwrite more recent states after a slow encrypted disk operation.
    final serialized = jsonEncode(drafts.map((draft) => draft.toMap()).toList());
    final future = _writeTail.then((_) async {
      if (drafts.isEmpty) {
        await _storage.delete(key: _key(userId, contractId));
      } else {
        await _storage.write(key: _key(userId, contractId), value: serialized);
      }
    });
    _writeTail = future.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return future;
  }
}

class PendingChatDraft {
  const PendingChatDraft(this.uuid, this.text, this.sentAt);
  final String uuid;
  final String text;
  final int sentAt;

  factory PendingChatDraft.fromMap(Map<String, dynamic> map) => PendingChatDraft(
    '${map['client_id'] ?? ''}', '${map['text'] ?? ''}',
    int.tryParse('${map['created_at']}') ?? 0,
  );
  Map<String, dynamic> toMap() => {
    'client_id': uuid, 'text': text, 'created_at': sentAt,
  };
}
