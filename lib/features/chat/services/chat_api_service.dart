import 'dart:async';

import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/storage/token_storage.dart';
import '../../../core/storage/user_session_storage.dart';
import '../models/chat_conversation.dart';
import 'chat_local_cache.dart';

/// Server-authoritative API. Every request uses the active Sanctum token.
/// HTTP mutations are never retried implicitly; messages alone are idempotent
/// because their UUID client_id remains constant across explicit retries.
class ChatApiService {
  ChatApiService({ApiClient? client}) : _client = client ?? ApiClient();
  final ApiClient _client;
  // In-memory only, isolated by authenticated user. The inbox can be shown
  // instantly when navigating back from a conversation or a slow connection.
  static final Map<String, List<ChatConversation>> _inboxCache = {};
  static final Map<String, Future<List<ChatConversation>>> _inboxInFlight = {};

  static List<ChatConversation> cachedConversations(String userId) =>
      List<ChatConversation>.unmodifiable(
          _inboxCache[userId] ?? const <ChatConversation>[]);
  static final Map<String, ChatPage> _historyCache = {};
  static final Map<String, DateTime> _historyFetchedAt = {};
  /// A quick return to the same conversation should not fire another GET.
  /// Pusher handles live updates; a manual refresh can always force resync.
  static bool historyRecentlySynced(String userId, int contractId) {
    final last = _historyFetchedAt['$userId:$contractId'];
    return last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 35);
  }
  static ChatPage? cachedMessages(String userId, int contractId) =>
      _historyCache['$userId:$contractId'];

  Future<Options> _options({bool form = false}) async {
    final token = await TokenStorage.getAccessToken();
    if (token == null || token.isEmpty) {
      throw StateError('Please sign in to use messages.');
    }
    return Options(headers: <String, dynamic>{
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
    }, contentType: form ? Headers.formUrlEncodedContentType : null);
  }

  Object? _unwrap(Object? response) {
    if (response is! Map) throw const FormatException('Invalid chat response');
    final body = Map<String, dynamic>.from(response);
    if (body['success'] != true || !body.containsKey('data')) {
      throw StateError(body['message']?.toString() ?? 'Chat request failed.');
    }
    return body['data'];
  }

  Map<String, dynamic> _map(Object? data) {
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const FormatException('Expected chat object.');
  }

  Future<List<ChatConversation>> conversations(String userId) {
    final running = _inboxInFlight[userId];
    if (running != null) return running;
    final task = _fetchConversations(userId);
    _inboxInFlight[userId] = task;
    task.then((_) {
      if (identical(_inboxInFlight[userId], task)) _inboxInFlight.remove(userId);
    }, onError: (Object _, StackTrace __) {
      if (identical(_inboxInFlight[userId], task)) _inboxInFlight.remove(userId);
    });
    return task;
  }

  Future<List<ChatConversation>> _fetchConversations(String userId) async {
    final response = await _client.getOnce(ApiEndpoints.chatConversations,
        options: await _options());
    final data = _unwrap(response.data);
    if (data is! List) throw const FormatException('Expected conversations list.');
    final fresh = data.whereType<Map>().map((entry) =>
        ChatConversation.fromApi(Map<String, dynamic>.from(entry), userId)).toList();
    // A Pusher event or POST may have updated a preview after this GET began.
    // Preserve that later local message, while retaining server-authoritative
    // conversation identity, participant permissions and unread count.
    final local = await ChatLocalCache.instance.loadInbox(userId);
    final merged = fresh.map((server) {
      ChatConversation? latest;
      for (final item in local) {
        if (item.contractId == server.contractId ||
            item.contractIds.contains(server.contractId) ||
            server.contractIds.contains(item.contractId) ||
            (server.partnerId.isNotEmpty && item.partnerId == server.partnerId)) {
          latest = item;
          break;
        }
      }
      if (latest == null || latest.lastMessageAt <= server.lastMessageAt) {
        return server;
      }
      return ChatConversation(
        id: server.id, contractId: server.contractId,
        contractIds: server.contractIds, partnerId: server.partnerId,
        partnerName: server.partnerName, partnerPhotoUrl: server.partnerPhotoUrl,
        lastMessage: latest.lastMessage,
        lastMessageEvent: latest.lastMessageEvent,
        lastMessageAt: latest.lastMessageAt,
        lastSenderId: latest.lastSenderId,
        realtimeChannel: server.realtimeChannel,
        unreadCount: server.unreadCount,
      );
    }).toList()..sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
    _inboxCache[userId] = merged;
    unawaited(ChatLocalCache.instance.saveInbox(userId, merged,
        fromServer: true));
    return merged;
  }

  Future<ChatPage> messages(int contractId, {int limit = 50, int? before}) async {
    if (contractId <= 0) throw ArgumentError.value(contractId, 'contractId');
    final response = await _client.getOnce(ApiEndpoints.chatMessages(contractId),
        options: await _options(),
        queryParameters: {
          'limit': limit.clamp(1, 100),
          if (before != null) 'before': before,
        });
    final data = _map(_unwrap(response.data));
    final raw = data['messages'];
    if (raw is! List) throw const FormatException('Expected messages list.');
    final receipts = data['receipts'];
    final partner = receipts is Map ? receipts['partner'] : null;
    final page = ChatPage(
      messages: raw.whereType<Map>().map((entry) =>
          ChatMessage.fromApi(Map<String, dynamic>.from(entry))).toList(),
      nextCursor: int.tryParse('${data['next_cursor']}'),
      partnerReceipt: partner is Map
          ? ChatReceipt.fromApi(Map<String, dynamic>.from(partner)) : null,
      syncedAt: before == null ? DateTime.now() : null,
    );
    // Never cache media URLs on disk: they are signed and expire quickly.
    // This process-only snapshot is used to draw history on re-entry while
    // the next authoritative API refresh runs.
    if (before == null) {
      final userId = await UserSessionStorage.getUserId();
      if (userId != null) {
        _historyCache['$userId:$contractId'] = page;
        _historyFetchedAt['$userId:$contractId'] = DateTime.now();
      }
    }
    return page;
  }

  Future<ChatMessage> send(int contractId, {
    required String clientId,
    String text = '',
    String? attachmentPath,
    String? attachmentName,
  }) async {
    if (text.trim().isEmpty && attachmentPath == null) {
      throw ArgumentError('A message needs text or an attachment.');
    }
    final fields = <String, dynamic>{'client_id': clientId, 'text': text.trim()};
    // Multipart only when uploading: a normal URL-encoded form is lighter for text.
    final Options options;
    final Object data;
    if (attachmentPath == null) {
      options = await _options(form: true);
      data = fields;
    } else {
      options = await _options();
      data = FormData.fromMap({
        ...fields,
        'attachment': await MultipartFile.fromFile(
          attachmentPath,
          filename: attachmentName,
        ),
      });
    }
    final response = await _client.post(ApiEndpoints.chatMessages(contractId),
        data: data, options: options);
    return ChatMessage.fromApi(_map(_unwrap(response.data)));
  }

  Future<ChatMessage> delete(int contractId, String messageId) async {
    final id = int.tryParse(messageId);
    if (id == null || id <= 0) throw ArgumentError.value(messageId, 'messageId');
    final response = await _client.delete(ApiEndpoints.chatMessage(contractId, id),
        options: await _options());
    return ChatMessage.fromApi(_map(_unwrap(response.data)));
  }

  Future<void> acknowledge(int contractId, String status, int messageId) async {
    if (status != 'read' && status != 'delivered') throw ArgumentError.value(status);
    final response = await _client.post(ApiEndpoints.chatReceipt(contractId),
        options: await _options(), data: {
          'status': status, 'message_id': messageId,
        });
    _unwrap(response.data);
  }

  Future<Uri> attachmentUrl(int contractId, String messageId) async {
    final id = int.tryParse(messageId);
    if (id == null || id <= 0) throw ArgumentError.value(messageId);
    final response = await _client.get(ApiEndpoints.chatMedia(contractId, id),
        options: await _options());
    final data = _map(_unwrap(response.data));
    final url = Uri.tryParse(data['url']?.toString() ?? '');
    if (url == null || url.scheme != 'https') {
      throw const FormatException('Missing secure attachment URL.');
    }
    // A signed URL is short-lived. Never persist or log it.
    return url;
  }

  Future<Map<String, dynamic>> authorizeChannel(String socketId, String channel) async {
    if (socketId.isEmpty || !channel.startsWith('private-messages.')) {
      throw ArgumentError('Invalid private chat subscription.');
    }
    final response = await _client.post(ApiEndpoints.chatBroadcastAuth,
        options: await _options(form: true), data: {
          'socket_id': socketId,
          'channel_name': channel,
        });
    // Intentionally NOT _unwrap: Pusher's signed auth response is raw JSON.
    final signed = _map(response.data);
    if (signed['auth'] is! String || (signed['auth'] as String).isEmpty) {
      throw const FormatException('Pusher signature unavailable.');
    }
    return signed;
  }
}
