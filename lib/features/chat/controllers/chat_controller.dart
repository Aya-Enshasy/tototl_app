import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import '../../../core/network/transient_request_policy.dart';

import '../models/chat_conversation.dart';
import '../services/chat_api_service.dart';
import '../services/chat_message_store.dart';
import '../services/chat_local_cache.dart';
import '../services/chat_pending_storage.dart';
import '../services/chat_realtime_service.dart';

class ChatController extends ChangeNotifier {
  ChatController({
    required this.contractId,
    required this.userId,
    required this.partnerId,
    required String channel,
    ChatApiService? api,
    ChatLocalCache? localCache,
    ChatRealtimeSource? realtime,
  }) : _api = api ?? ChatApiService(),
       _localCache = localCache ?? ChatLocalCache.instance,
       _realtime = realtime ?? ChatRealtimeService.instance,
       _channel = channel;

  final int contractId;
  final String userId;
  final String partnerId;
  String _channel;
  String get channel => _channel;
  bool _watchingRealtime = false;
  final ChatApiService _api;
  final ChatLocalCache _localCache;
  Timer? _cacheSaveTimer;
  final ChatRealtimeSource _realtime;
  final ChatMessageStore store = ChatMessageStore();
  final List<_Outgoing> _outgoing = [];
  StreamSubscription<ChatRealtimeEvent>? _events;
  Timer? _resyncTimer;
  Timer? _receiptTimer;
  Timer? _transientTimer;
  int _transientFailures = 0;
  DateTime? _lastServerSyncedAt;
  Future<void>? _refreshTask;
  bool _disposed = false;
  bool _sending = false;
  String? _activeOutgoingUuid;
  bool _bootstrapping = true;
  bool _reading = false;
  bool _atBottom = false;
  bool loaded = false;
  bool _gotFreshPage = false;
  bool loadingOlder = false;
  bool hasMore = true;
  int? _olderCursor;
  int _receiptDelivered = 0;
  int _receiptRead = 0;
  int _ackedDelivered = 0;
  int _ackedRead = 0;
  ChatReceipt? partnerReceipt;
  Object? loadError;
  String? liveNotice;

  List<ChatMessage> get messages => store.all;
  // REST history, socket connectivity and composing are independent.  A
  // verified contract can send a client-idempotent message as soon as any
  // persisted drafts are restored, even when GET history returns 503.
  bool get readyToSend => !_disposed && !_bootstrapping;
  bool get waitingForServer => !loaded && _transientFailures > 0;
  void _notify() { if (!_disposed) notifyListeners(); }

  void start() {
    _events = _realtime.events.listen((event) {
      final privateChannel = ChatRealtimeService.privateChannel(_channel);
      if (privateChannel == null || event.channel != privateChannel) return;
      switch (event.kind) {
        case 'message.created':
          final raw = event.data['message'];
          if (raw is Map) {
            final message = ChatMessage.fromApi(Map<String, dynamic>.from(raw));
            store.upsert(message);
            _scheduleCacheSave();
            unawaited(_localCache.noteMessage(userId, contractId, message));
            if (message.clientId != null && !_sending) {
              _outgoing.removeWhere((t) => t.uuid == message.clientId);
              _saveQueue();
              _drain();
            }
            _queueReceipt();
            _notify();
          }
          break;
        case 'message.deleted':
          final id = '${event.data['message_id'] ?? ''}';
          if (id.isNotEmpty) {
            store.delete(id, int.tryParse('${event.data['deleted_at']}'));
            _scheduleCacheSave();
            _notify();
          }
          break;
        case 'conversation.receipt.updated':
          final receipt = ChatReceipt.fromApi(event.data);
          if (receipt.participantId != userId) {
            partnerReceipt = partnerReceipt?.merge(receipt) ?? receipt;
            _scheduleCacheSave();
            _notify();
          }
          break;
        case 'resync':
          _scheduleRefresh();
          break;
      }
    });
    // Restore the recent in-memory page immediately on re-entry; the API
    // refresh still reconciles it with server history and deduplicates IDs.
    final cached = ChatApiService.cachedMessages(userId, contractId);
    if (cached != null) {
      store.upsertMany(cached.messages);
      partnerReceipt = cached.partnerReceipt;
      _lastServerSyncedAt = cached.syncedAt;
      _olderCursor = cached.nextCursor;
      hasMore = cached.nextCursor != null;
      loaded = true;
      _notify();
    }
    // History is authoritative; it is never delayed by a socket connection.
    _bootstrap();
    _startRealtime();
  }

  /// REST messages work with an authorized contract ID; the private Pusher
  /// channel is optional and can be resolved later from the inbox response.
  /// Never derive channel names from unverified user-provided IDs.
  void bindRealtimeChannel(String value) {
    if (_disposed || ChatRealtimeService.privateChannel(value) == null) return;
    if (_channel == value && _watchingRealtime) return;
    if (_watchingRealtime) _realtime.unwatch(_channel);
    _channel = value;
    _watchingRealtime = false;
    _startRealtime();
  }

  void _startRealtime() {
    if (_disposed || _watchingRealtime ||
        ChatRealtimeService.privateChannel(_channel) == null) return;
    _watchingRealtime = true;
    _realtime.watch(_channel).catchError((Object _) {
      if (_disposed) return;
      _watchingRealtime = false;
      liveNotice = 'Live updates unavailable. History can be refreshed manually.';
      _notify();
    });
  }

  Future<void> _bootstrap() async {
    try {
      // Device storage and pending draft hydration happen before network GET.
      // Cached messages are visible even when the API is throttled for minutes.
      final cachedFuture = _localCache.loadHistory(userId, contractId);
      final draftsFuture = ChatPendingStorage.load(userId, contractId);
      final cached = await cachedFuture;
      if (_disposed) return;
      if (cached != null && !loaded) {
        store.upsertMany(cached.messages);
        partnerReceipt = cached.partnerReceipt;
        _lastServerSyncedAt = cached.syncedAt;
        _olderCursor = cached.nextCursor;
        hasMore = cached.nextCursor != null;
        loaded = true;
        _notify();
      }
      final drafts = await draftsFuture;
      if (_disposed) return;
      for (final draft in drafts) {
        if (store.hasSavedClient(draft.uuid)) continue;
        if (_outgoing.any((item) => item.uuid == draft.uuid)) continue;
        // Older drafts may already exist on the server after a lost POST
        // response. Do not automatically resend before reconciling history.
        _outgoing.add(_Outgoing(draft.uuid, draft.text,
            sentAt: draft.sentAt, awaitingHistory: true));
        store.putPending(ChatMessage(
          id: 'local:${draft.uuid}', clientId: draft.uuid,
          senderId: userId, receiverId: partnerId, text: draft.text,
          sentAt: draft.sentAt, delivery: ChatDelivery.queued,
        ));
      }
      _notify();
    } finally {
      // Do NOT await the initial GET: otherwise a 30s timeout or a 503
      // removes the composer and blocks all new messages on a healthy POST.
      _bootstrapping = false;
      _notify();
      if (!_disposed) {
        if (!loaded || !_syncedRecently(const Duration(minutes: 3))) {
          unawaited(refresh());
        } else if (kDebugMode) {
          debugPrint('[TOTOTL][CHAT_V13][HISTORY_LOCAL_FIRST] '
              'messages=${messages.length}');
        }
        _drain();
      }
    }
  }

  bool _syncedRecently(Duration maximumAge) {
    final time = _lastServerSyncedAt;
    if (time == null) return false;
    final age = DateTime.now().difference(time);
    return !age.isNegative && age < maximumAge;
  }

  Future<void> _saveQueue() async {
    try {
      await ChatPendingStorage.save(userId, contractId,
        _outgoing.where((item) => item.filePath == null)
          .map((item) => PendingChatDraft(item.uuid, item.text, item.sentAt))
          .toList());
    } catch (_) {
      // Keep pending messages in memory and allow idempotent send. Disk may
      // be locked or unavailable; a subsequent state transition retries save.
    }
  }

  void _scheduleCacheSave() {
    if (_disposed) return;
    _cacheSaveTimer?.cancel();
    _cacheSaveTimer = Timer(const Duration(milliseconds: 280), _writeSnapshot);
  }

  void _writeSnapshot() {
    final saved = store.all.where((m) => m.isServerMessage).toList();
    // A nonempty server history is safe to cache even when initial GET is
    // pending; a later REST response fills missing gaps and overwrites it.
    if (saved.isEmpty && !loaded) return;
    final cursor = hasMore && saved.isNotEmpty
        ? (int.tryParse(saved.first.id) ?? _olderCursor) : null;
    unawaited(_localCache.saveHistory(userId, contractId, ChatPage(
      messages: saved, nextCursor: cursor, partnerReceipt: partnerReceipt,
      syncedAt: _lastServerSyncedAt,
    )));
  }

  void _scheduleRefresh() {
    // A Pusher reconnect must not override the low-frequency backoff after
    // a 429/503 history failure and trigger another burst of GETs.
    if (_transientTimer?.isActive == true ||
        _syncedRecently(const Duration(seconds: 40))) return;
    _resyncTimer?.cancel();
    _resyncTimer = Timer(const Duration(milliseconds: 600), () { refresh(); });
  }

  Future<void> refresh() {
    if (_refreshTask != null) return _refreshTask!;
    final task = _refreshInternal();
    _refreshTask = task;
    return task.whenComplete(() { _refreshTask = null; });
  }

  Future<void> _refreshInternal() async {
    try {
      final page = await _api.messages(contractId);
      if (_disposed) return;
      store.upsertMany(page.messages);
      // Resync cannot reset older-history pagination and skip a page.
      if (!loaded || (!_gotFreshPage && _olderCursor == null)) {
        _olderCursor = page.nextCursor;
        hasMore = page.nextCursor != null;
      }
      _gotFreshPage = true;
      if (page.partnerReceipt != null) {
        partnerReceipt = partnerReceipt?.merge(page.partnerReceipt!) ?? page.partnerReceipt;
      }
      loaded = true;
      _lastServerSyncedAt = DateTime.now();
      _scheduleCacheSave();
      loadError = null;
      _transientFailures = 0;
      _transientTimer?.cancel();
      _queueReceipt();
      // History may confirm a send whose HTTP response was lost. Remove only
      // tasks that are not currently awaiting an HTTP reply, so a late reply
      // cannot shift the queue and acknowledge the wrong message.
      final previousLength = _outgoing.length;
      _outgoing.removeWhere((task) => task.uuid != _activeOutgoingUuid &&
          store.hasSavedClient(task.uuid));
      // A successful initial GET is the safe point for retrying unsent drafts.
      for (final task in _outgoing) { task.awaitingHistory = false; }
      if (previousLength != _outgoing.length) await _saveQueue();
      if (!_sending && !_bootstrapping) _drain();
    } catch (error) {
      if (_disposed) return;
      if (error is DioException && TransientRequestPolicy.shouldRetryGet(error)) {
        // API GET already exhausted its bounded internal backoff. Keep the
        // initial shimmer, schedule a low-frequency new attempt, never show an
        // immediate Try Again for 429/500/503 while the route remains open.
        _transientFailures++;
        if (!loaded) loadError = error;
        _transientTimer?.cancel();
        final seconds = (12 + _transientFailures * 8).clamp(12, 75).toInt();
        _transientTimer = Timer(Duration(seconds: seconds), _scheduleRefresh);
      } else if (!loaded) {
        loadError = error;
      }
    } finally {
      _notify();
    }
  }

  Future<void> loadPrevious() async {
    if (!hasMore || loadingOlder || !loaded || _olderCursor == null) return;
    loadingOlder = true;
    _notify();
    try {
      final page = await _api.messages(contractId, before: _olderCursor);
      if (_disposed) return;
      store.upsertMany(page.messages);
      _scheduleCacheSave();
      if (page.nextCursor == _olderCursor || page.messages.isEmpty) {
        hasMore = false;
      } else {
        _olderCursor = page.nextCursor;
        hasMore = page.nextCursor != null;
      }
    } catch (_) {
      // Keep cursor intact for a deliberate user retry.
    } finally {
      loadingOlder = false;
      _notify();
    }
  }

  void setAtBottom(bool atBottom) {
    _atBottom = atBottom;
    if (atBottom) _queueReceipt();
  }

  void _queueReceipt() {
    final latestIncoming = store.newestIncomingId(userId);
    if (latestIncoming <= 0) return;
    if (latestIncoming > _receiptDelivered) _receiptDelivered = latestIncoming;
    if (_atBottom && latestIncoming > _receiptRead) _receiptRead = latestIncoming;
    _receiptTimer?.cancel();
    _receiptTimer = Timer(const Duration(milliseconds: 850), _flushReceipt);
  }

  Future<void> _flushReceipt() async {
    if (_disposed || _reading) return;
    final doRead = _receiptRead > _ackedRead;
    final wanted = doRead ? _receiptRead : _receiptDelivered;
    if (wanted <= 0 || (!doRead && wanted <= _ackedDelivered)) return;
    _reading = true;
    try {
      await _api.acknowledge(contractId, doRead ? 'read' : 'delivered', wanted);
      if (doRead) {
        _ackedRead = wanted;
        if (_ackedDelivered < wanted) _ackedDelivered = wanted;
      } else {
        _ackedDelivered = wanted;
      }
    } catch (_) {
      // Watermarks are safe to retry later; never flood the server.
    } finally {
      _reading = false;
      if (!_disposed && (_receiptRead > _ackedRead ||
          _receiptDelivered > _ackedDelivered)) {
        _receiptTimer?.cancel();
        _receiptTimer = Timer(const Duration(seconds: 8), _flushReceipt);
      }
    }
  }

  /// Add immediately to UI while draining requests strictly in sending order.
  void sendText(String text) {
    if (!readyToSend || _disposed) return;
    final trimmed = text.trim();
    if (trimmed.isEmpty || trimmed.length > 4000) return;
    final uuid = chatUuidV4();
    final created = DateTime.now().millisecondsSinceEpoch;
    store.putPending(ChatMessage(
      id: 'local:$uuid', clientId: uuid, senderId: userId,
      receiverId: partnerId, text: trimmed,
      sentAt: created,
      delivery: ChatDelivery.queued,
    ));
    _outgoing.add(_Outgoing(uuid, trimmed,
        sentAt: created));
    _notify();
    _saveQueue().then((_) => _drain());
  }

  void sendAttachment(String path, String name, {String text = ''}) {
    if (!readyToSend || _disposed) return;
    final uuid = chatUuidV4();
    final created = DateTime.now().millisecondsSinceEpoch;
    store.putPending(ChatMessage(
      id: 'local:$uuid', clientId: uuid, senderId: userId,
      receiverId: partnerId, text: text,
      sentAt: created,
      type: RegExp(r'\.(jpe?g|png|webp)$', caseSensitive: false).hasMatch(name)
          ? 'image' : 'file',
      fileName: name, delivery: ChatDelivery.queued,
    ));
    _outgoing.add(_Outgoing(uuid, text, filePath: path, fileName: name, sentAt: created));
    _notify();
    _drain();
  }

  Future<void> _drain() async {
    if (_sending || _disposed || _bootstrapping) return;
    _sending = true;
    try {
      while (!_disposed) {
        // Skip restored drafts pending history reconciliation, but allow new
        // user-written messages to be sent without waiting for that GET.
        final eligible = _outgoing.where((item) => !item.awaitingHistory);
        if (eligible.isEmpty) break;
        final task = eligible.first;
        if (task.failed) break;
        _activeOutgoingUuid = task.uuid;
        store.updatePending(task.uuid, ChatDelivery.sending);
        _notify();
        try {
          final saved = await _api.send(contractId,
            clientId: task.uuid, text: task.text,
            attachmentPath: task.filePath, attachmentName: task.fileName);
          if (_disposed) return;
          store.upsert(saved);
          _scheduleCacheSave();
          unawaited(_localCache.noteMessage(userId, contractId, saved));
          _outgoing.remove(task);
          await _saveQueue();
          _queueReceipt();
          _notify();
        } catch (_) {
          if (_disposed) return;
          // A Pusher echo may have confirmed persistence despite a lost 201.
          if (store.hasSavedClient(task.uuid)) {
            _outgoing.remove(task);
            await _saveQueue();
            continue;
          }
          task.failed = true;
          store.updatePending(task.uuid, ChatDelivery.failed);
          _notify();
          // Safe manual resend uses SAME client_id even after lost HTTP 201.
          break;
        }
      }
    } finally {
      _activeOutgoingUuid = null;
      _sending = false;
    }
  }

  void retry(String uuid) {
    final position = _outgoing.indexWhere((item) => item.uuid == uuid);
    if (position < 0) return;
    if (store.hasSavedClient(uuid)) {
      _outgoing.removeAt(position);
      _saveQueue();
      _notify();
      _drain();
      return;
    }
    for (var i = 0; i <= position; i++) {
      _outgoing[i].failed = false;
    }
    // Explicit retry preserves the saved client_id even when the history GET
    // is unavailable; the backend deduplicates the idempotent message.
    _outgoing[position].awaitingHistory = false;
    store.updatePending(uuid, ChatDelivery.queued);
    _notify();
    _drain();
  }

  void discardDraft(String uuid) {
    if (_sending && _activeOutgoingUuid == uuid) return;
    _outgoing.removeWhere((item) => item.uuid == uuid);
    store.discardPending(uuid);
    _saveQueue();
    _notify();
    _drain();
  }

  Future<void> deleteMessage(ChatMessage message) async {
    if (message.senderId != userId || !message.isServerMessage || message.deleted) return;
    final deleted = await _api.delete(contractId, message.id);
    if (_disposed) return;
    store.upsert(deleted);
    _scheduleCacheSave();
    _notify();
  }

  Future<Uri> mediaLink(ChatMessage message) =>
      _api.attachmentUrl(contractId, message.id);

  void onResume() {
    if (!_syncedRecently(const Duration(minutes: 2))) _scheduleRefresh();
    _queueReceipt();
  }

  @override
  void dispose() {
    _disposed = true;
    _events?.cancel();
    _resyncTimer?.cancel();
    _receiptTimer?.cancel();
    _transientTimer?.cancel();
    _cacheSaveTimer?.cancel();
    _writeSnapshot();
    if (_watchingRealtime) _realtime.unwatch(_channel);
    super.dispose();
  }
}

class _Outgoing {
  _Outgoing(this.uuid, this.text, {
    this.filePath, this.fileName, required this.sentAt,
    this.awaitingHistory = false,
  });
  final String uuid;
  final String text;
  final String? filePath;
  final String? fileName;
  final int sentAt;
  bool failed = false;
  bool awaitingHistory;
}

String chatUuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
