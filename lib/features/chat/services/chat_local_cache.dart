import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/foundation.dart';

import '../models/chat_conversation.dart';

/// A small encrypted, per-account cache for *confirmed* conversation history.
/// Keep outbound drafts in ChatPendingStorage; never persist signed media URLs,
/// Stripe tokens, access tokens or image binary data as chat metadata.
abstract class ChatCacheBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class _EncryptedChatCacheBackend implements ChatCacheBackend {
  const _EncryptedChatCacheBackend();
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
}

/// Persistent, bounded, account-isolated snapshots. On app restart, history
/// is hydrated from encrypted device storage before a slow REST resync.
/// Writes for the same key are serialized to prevent older snapshots winning.
class ChatLocalCache {
  ChatLocalCache({ChatCacheBackend? backend})
      : _backend = backend ?? const _EncryptedChatCacheBackend();

  static final ChatLocalCache instance = ChatLocalCache();
  static const int historyLimit = 120;
  static const int inboxLimit = 80;

  final ChatCacheBackend _backend;
  final Map<String, ChatPage> _historyMemory = {};
  final Map<String, List<ChatConversation>> _inboxMemory = {};
  final Map<String, Future<void>> _writeTails = {};
  final Map<String, DateTime> _inboxLastSynced = {};
  // UI observes updates from Pusher/POST without hitting GET conversations.
  final ValueNotifier<int> inboxRevision = ValueNotifier<int>(0);

  DateTime? inboxSyncedAt(String userId) =>
      _inboxLastSynced[_inboxKey(userId)];


  String _historyKey(String userId, int contractId) =>
      'tototl_chat_history_v1_${userId}_$contractId';
  String _inboxKey(String userId) => 'tototl_chat_inbox_v1_$userId';

  Future<ChatPage?> loadHistory(String userId, int contractId) async {
    if (userId.isEmpty || contractId <= 0) return null;
    final key = _historyKey(userId, contractId);
    if (_historyMemory.containsKey(key)) return _historyMemory[key];
    try {
      final raw = await _backend.read(key);
      if (raw == null || raw.isEmpty) return null;
      final data = jsonDecode(raw);
      if (data is! Map || data['version'] != 1 || data['items'] is! List) {
        return null;
      }
      final items = (data['items'] as List)
          .whereType<Map>()
          .map((m) => ChatMessage.fromApi(Map<String, dynamic>.from(m)))
          .where((m) => m.isServerMessage)
          .toList();
      final receipt = data['receipt'];
      final page = ChatPage(
        messages: items,
        nextCursor: _positiveInt(data['before']),
        partnerReceipt: receipt is Map
            ? ChatReceipt.fromApi(Map<String, dynamic>.from(receipt)) : null,
        syncedAt: _dateFromEpoch(data['syncedAt']),
      );
      _historyMemory[key] = page;
      return page;
    } catch (_) {
      // A corrupt or unavailable cache must never block REST/Pusher.
      return null;
    }
  }

  Future<void> saveHistory(String userId, int contractId, ChatPage page) {
    if (userId.isEmpty || contractId <= 0) return Future<void>.value();
    final key = _historyKey(userId, contractId);
    final saved = page.messages.where((m) => m.isServerMessage).toList()
      ..sort((a, b) => a.sentAt.compareTo(b.sentAt));
    final latest = saved.length > historyLimit
        ? saved.sublist(saved.length - historyLimit) : saved;
    // When trimming to the newest 120, the cursor must follow the first
    // persisted ID, not a more distant cursor from earlier pagination.
    final oldestId = latest.isEmpty ? null : _positiveInt(latest.first.id);
    final cursor = saved.length > historyLimit
        ? oldestId
        : (page.nextCursor == null ? null : (oldestId ?? page.nextCursor));
    final snapshot = ChatPage(
      messages: List<ChatMessage>.unmodifiable(latest),
      nextCursor: cursor,
      partnerReceipt: page.partnerReceipt,
      syncedAt: page.syncedAt,
    );
    _historyMemory[key] = snapshot;
    final payload = jsonEncode({
      'version': 1,
      'before': cursor,
      'syncedAt': page.syncedAt?.millisecondsSinceEpoch,
      'receipt': page.partnerReceipt == null ? null : {
        'participant_id': page.partnerReceipt!.participantId,
        'last_delivered_message_id': page.partnerReceipt!.deliveredId,
        'last_read_message_id': page.partnerReceipt!.readId,
      },
      'items': latest.map((m) => {
        'id': m.id,
        'clientId': m.clientId,
        'senderId': m.senderId,
        'receiverId': m.receiverId,
        'text': m.text,
        'sentAt': m.sentAt,
        'type': m.type,
        'event': m.event?.toJson(),
        'mimeType': m.mimeType,
        'fileName': m.fileName,
        'fileSize': m.fileSize,
        'mediaDurationMs': m.mediaDurationMs,
        'deleted': m.deleted,
        'deletedAt': m.deletedAt,
        // NEVER persist m.mediaUrl: CDN URLs can be signed/short-lived.
      }).toList(),
    });
    return _write(key, payload);
  }

  Future<List<ChatConversation>> loadInbox(String userId) async {
    if (userId.isEmpty) return [];
    final key = _inboxKey(userId);
    if (_inboxMemory.containsKey(key)) return _inboxMemory[key]!;
    try {
      final raw = await _backend.read(key);
      if (raw == null || raw.isEmpty) return [];
      final data = jsonDecode(raw);
      if (data is! Map || data['version'] != 1 || data['items'] is! List) {
        return [];
      }
      final items = (data['items'] as List).whereType<Map>().map((item) {
        final m = Map<String, dynamic>.from(item);
        return ChatConversation(
          id: '${m['id'] ?? ''}',
          contractId: _positiveInt(m['contractId']) ?? 0,
          contractIds: (m['contractIds'] is List)
              ? (m['contractIds'] as List).map(_positiveInt).whereType<int>().toList()
              : const [],
          partnerId: '${m['partnerId'] ?? ''}',
          partnerName: '${m['partnerName'] ?? ''}',
          partnerPhotoUrl: '${m['partnerPhotoUrl'] ?? ''}',
          lastMessage: '${m['lastMessage'] ?? ''}',
          lastMessageEvent: ChatContractEvent.fromApi(m['lastMessageEvent']),
          lastMessageAt: _positiveInt(m['lastMessageAt']) ?? 0,
          lastSenderId: '${m['lastSenderId'] ?? ''}',
          realtimeChannel: '${m['realtimeChannel'] ?? ''}',
          unreadCount: _positiveInt(m['unreadCount']) ?? 0,
        );
      }).where((item) => item.contractId > 0).toList();
      _inboxMemory[key] = items;
      final timestamp = _dateFromEpoch(data['syncedAt']);
      if (timestamp != null) _inboxLastSynced[key] = timestamp;
      if (kDebugMode) debugPrint('[TOTOTL][CHAT_CACHE][INBOX_HIT] '
          'conversations=${items.length}');
      return items;
    } catch (error) {
      if (kDebugMode) debugPrint('[TOTOTL][CHAT_CACHE][READ_FAILED] ' +
          'type=${error.runtimeType}');
      return [];
    }
  }

  Future<void> saveInbox(String userId, List<ChatConversation> inbox,
      {bool fromServer = false}) {
    if (userId.isEmpty) return Future<void>.value();
    final key = _inboxKey(userId);
    final items = inbox.take(inboxLimit).toList();
    if (fromServer) _inboxLastSynced[key] = DateTime.now();
    _inboxMemory[key] = List<ChatConversation>.unmodifiable(items);
    inboxRevision.value++;
    final payload = jsonEncode({
      'version': 1,
      'syncedAt': _inboxLastSynced[key]?.millisecondsSinceEpoch,
      'items': items.map((m) => {
        'id': m.id,
        'contractId': m.contractId,
        'contractIds': m.contractIds,
        'partnerId': m.partnerId,
        'partnerName': m.partnerName,
        'partnerPhotoUrl': m.partnerPhotoUrl,
        'lastMessage': m.lastMessage,
        'lastMessageEvent': m.lastMessageEvent?.toJson(),
        'lastMessageAt': m.lastMessageAt,
        'lastSenderId': m.lastSenderId,
        'realtimeChannel': m.realtimeChannel,
        'unreadCount': m.unreadCount,
      }).toList(),
    });
    return _write(key, payload);
  }

  /// Opened from an authorized contract: remember the known participant now,
  /// even when the inbox endpoint is offline. Never overwrite server metadata.
  Future<void> rememberConversation(String userId, {
    required int contractId,
    required String partnerId,
    required String partnerName,
    String partnerPhotoUrl = '',
    String realtimeChannel = '',
  }) async {
    if (userId.isEmpty || contractId <= 0) return;
    final inbox = List<ChatConversation>.from(await loadInbox(userId));
    final i = inbox.indexWhere((c) => c.contractId == contractId ||
        c.contractIds.contains(contractId) ||
        (partnerId.isNotEmpty && c.partnerId == partnerId));
    if (i >= 0) {
      final previous = inbox[i];
      final ids = <int>{...previous.contractIds, previous.contractId, contractId}
          .where((id) => id > 0).toList();
      inbox[i] = ChatConversation(
        id: previous.id, contractId: previous.contractId,
        contractIds: ids, partnerId: previous.partnerId,
        partnerName: previous.partnerName == 'Conversation' &&
            partnerName.isNotEmpty ? partnerName : previous.partnerName,
        partnerPhotoUrl: previous.partnerPhotoUrl.isEmpty
            ? partnerPhotoUrl : previous.partnerPhotoUrl,
        lastMessage: previous.lastMessage,
        lastMessageEvent: previous.lastMessageEvent,
        lastMessageAt: previous.lastMessageAt,
        lastSenderId: previous.lastSenderId,
        realtimeChannel: previous.realtimeChannel.isEmpty
            ? realtimeChannel : previous.realtimeChannel,
        unreadCount: previous.unreadCount,
      );
    } else {
      inbox.insert(0, ChatConversation(
        id: 'local-contract-$contractId', contractId: contractId,
        contractIds: [contractId], partnerId: partnerId,
        partnerName: partnerName.isEmpty ? 'Conversation' : partnerName,
        partnerPhotoUrl: partnerPhotoUrl, realtimeChannel: realtimeChannel,
        lastMessage: '', lastMessageAt: 0, lastSenderId: '',
      ));
    }
    await saveInbox(userId, inbox);
  }

  /// A Pusher or successful POST refreshes the local preview immediately.
  /// No GET conversations needed for each new message.
  Future<void> noteMessage(String userId, int contractId, ChatMessage message) async {
    if (userId.isEmpty || contractId <= 0 || message.deleted) return;
    final inbox = List<ChatConversation>.from(await loadInbox(userId));
    final index = inbox.indexWhere((c) => c.contractId == contractId ||
        c.contractIds.contains(contractId));
    if (index < 0) return;
    final old = inbox[index];
    if (message.sentAt < old.lastMessageAt) return;
    inbox.removeAt(index);
    inbox.insert(0, ChatConversation(
      id: old.id, contractId: old.contractId, contractIds: old.contractIds,
      partnerId: old.partnerId, partnerName: old.partnerName,
      partnerPhotoUrl: old.partnerPhotoUrl, realtimeChannel: old.realtimeChannel,
      lastMessage: message.isImage ? 'Photo' :
          (message.isFile ? 'Attachment' : message.text),
      lastMessageEvent: message.event,
      lastMessageAt: message.sentAt, lastSenderId: message.senderId,
      unreadCount: old.unreadCount,
    ));
    await saveInbox(userId, inbox);
  }

  static DateTime? _dateFromEpoch(Object? value) {
    final ms = int.tryParse('$value');
    if (ms == null || ms <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> _write(String key, String payload) {
    final previous = _writeTails[key] ?? Future<void>.value();
    final write = previous.then((_) => _backend.write(key, payload));
    _writeTails[key] = write.then<void>((_) {},
        onError: (Object _, StackTrace __) {});
    // Storage errors must not disable messaging.
    return write.then<void>((_) {
      if (kDebugMode) debugPrint('[TOTOTL][CHAT_CACHE][SAVED]');
    }, onError: (Object error, StackTrace __) {
      // Do not leak message text, URLs or account IDs into diagnostic logs.
      if (kDebugMode) debugPrint('[TOTOTL][CHAT_CACHE][WRITE_FAILED] '
          'type=${error.runtimeType}');
    });
  }

  static int? _positiveInt(Object? value) {
    final n = int.tryParse('$value');
    return n != null && n > 0 ? n : null;
  }
}
