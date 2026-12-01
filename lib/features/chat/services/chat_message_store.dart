import '../models/chat_conversation.dart';

/// Deterministic merge used by HTTP, Pusher and optimistic UI.
/// Duplicate broadcasts cannot duplicate rows; a later stale created event
/// cannot resurrect a previously deleted message.
class ChatMessageStore {
  final Map<String, ChatMessage> _saved = {};
  final Map<String, ChatMessage> _pending = {};
  final Map<String, int?> _tombstones = {};

  List<ChatMessage> get all {
    final items = <ChatMessage>[
      ..._saved.values,
      ..._pending.values,
    ];
    items.sort((a, b) {
      final time = a.sentAt.compareTo(b.sentAt);
      if (time != 0) return time;
      final firstId = int.tryParse(a.id);
      final secondId = int.tryParse(b.id);
      if (firstId != null && secondId != null) return firstId.compareTo(secondId);
      return a.id.compareTo(b.id);
    });
    return items;
  }

  void putPending(ChatMessage message) {
    final uuid = message.clientId;
    if (uuid == null || uuid.isEmpty) throw ArgumentError('clientId required');
    if (!_saved.values.any((m) => m.clientId == uuid)) {
      _pending[uuid] = message;
    }
  }

  void updatePending(String uuid, ChatDelivery delivery) {
    final current = _pending[uuid];
    if (current != null) _pending[uuid] = current.copyWith(delivery: delivery);
  }

  void upsert(ChatMessage serverMessage) {
    if (!serverMessage.isServerMessage) return;
    final uuid = serverMessage.clientId;
    if (uuid != null) _pending.remove(uuid);
    // A tombstone beats any delayed duplicate created event.
    final existing = _saved[serverMessage.id];
    final tombstoneTime = _tombstones[serverMessage.id];
    if (serverMessage.deleted) {
      _tombstones[serverMessage.id] = serverMessage.deletedAt;
    }
    final shouldDelete = serverMessage.deleted || existing?.deleted == true ||
        _tombstones.containsKey(serverMessage.id);
    if (shouldDelete) {
      _saved[serverMessage.id] = serverMessage.asDeleted(
          serverMessage.deletedAt ?? existing?.deletedAt ?? tombstoneTime);
    } else {
      _saved[serverMessage.id] = serverMessage;
    }
  }

  void upsertMany(Iterable<ChatMessage> messages) {
    for (final m in messages) { upsert(m); }
  }

  void delete(String serverId, int? deletedAt) {
    _tombstones[serverId] = deletedAt;
    final previous = _saved[serverId];
    if (previous != null) _saved[serverId] = previous.asDeleted(deletedAt);
  }

  void discardPending(String uuid) { _pending.remove(uuid); }

  bool hasSavedClient(String uuid) => _saved.values.any(
      (message) => message.clientId == uuid);

  bool get hasItems => _saved.isNotEmpty || _pending.isNotEmpty;

  int get newestServerId {
    var highest = 0;
    for (final message in _saved.values) {
      final id = int.tryParse(message.id) ?? 0;
      if (id > highest) highest = id;
    }
    return highest;
  }

  int newestIncomingId(String currentUserId) {
    var highest = 0;
    for (final message in _saved.values) {
      if (message.senderId == currentUserId) continue;
      final id = int.tryParse(message.id) ?? 0;
      if (id > highest) highest = id;
    }
    return highest;
  }
}
