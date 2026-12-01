import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/features/chat/controllers/chat_controller.dart';
import 'package:tototl_app/features/chat/models/chat_conversation.dart';
import 'package:tototl_app/features/chat/services/chat_api_service.dart';
import 'package:tototl_app/features/chat/services/chat_local_cache.dart';
import 'package:tototl_app/features/chat/services/chat_realtime_service.dart';

class _Disk implements ChatCacheBackend {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async { values[key] = value; }
}

class _NetworkCounter extends ChatApiService {
  int reads = 0;
  @override
  Future<ChatPage> messages(int contractId, {int limit = 50, int? before}) {
    reads++;
    return Future<ChatPage>.error(StateError('GET should not run'));
  }
  @override
  Future<void> acknowledge(int contractId, String status, int messageId) async {}
}

class _RealtimeStub implements ChatRealtimeSource {
  final stream = StreamController<ChatRealtimeEvent>.broadcast();
  @override
  Stream<ChatRealtimeEvent> get events => stream.stream;
  @override
  Future<void> watch(String channel) async {}
  @override
  void unwatch(String channel) {}
}

ChatMessage _message(String id, String text, {int time = 1796148000000}) =>
  ChatMessage(id: id, senderId: '6', receiverId: '2', text: text, sentAt: time);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('successful inbox sync keeps a durable freshness timestamp', () async {
    final disk = _Disk();
    final first = ChatLocalCache(backend: disk);
    await first.saveInbox('accountA', const [ChatConversation(
      id: 'one', contractId: 13, partnerId: '6', partnerName: 'Other',
      lastMessage: 'hey', lastMessageAt: 1796148000000,
      lastSenderId: '6', realtimeChannel: 'messages.2.6',
    )], fromServer: true);
    final later = ChatLocalCache(backend: disk);
    final list = await later.loadInbox('accountA');
    expect(list.single.lastMessage, 'hey');
    expect(later.inboxSyncedAt('accountA'), isNotNull);
    expect(await later.loadInbox('differentAccount'), isEmpty);
  });

  test('opening a known contract seeds the inbox without waiting for an API', () async {
    final disk = _Disk();
    final cache = ChatLocalCache(backend: disk);
    await cache.rememberConversation('u', contractId: 25,
      partnerId: '14', partnerName: 'Pilot',
      realtimeChannel: 'messages.7.14');
    final restarted = ChatLocalCache(backend: disk);
    final list = await restarted.loadInbox('u');
    expect(list, hasLength(1));
    expect(list.single.contractId, 25);
    expect(list.single.partnerName, 'Pilot');
    expect(list.single.realtimeChannel, 'messages.7.14');
  });

  test('receiving a Pusher message updates inbox preview on disk', () async {
    final disk = _Disk();
    final cache = ChatLocalCache(backend: disk);
    await cache.rememberConversation('user', contractId: 25,
        partnerId: '2', partnerName: 'A');
    await cache.noteMessage('user', 25, _message('10', 'First'));
    await cache.noteMessage('user', 25,
        _message('11', 'Latest', time: 1796148001000));
    await cache.noteMessage('user', 25,
        _message('9', 'Old', time: 1796147990000));
    final restarted = ChatLocalCache(backend: disk);
    expect((await restarted.loadInbox('user')).single.lastMessage, 'Latest');
  });

  test('local preview updates do not falsely mark a server sync', () async {
    final cache = ChatLocalCache(backend: _Disk());
    await cache.rememberConversation('u2', contractId: 26,
        partnerId: '3', partnerName: 'B');
    await cache.noteMessage('u2', 26, _message('20', 'hello'));
    expect(cache.inboxSyncedAt('u2'), isNull);
  });

  test('fresh persisted conversation opens without a new history GET', () async {
    final disk = _Disk();
    await ChatLocalCache(backend: disk).saveHistory('v13', 990025, ChatPage(
      messages: [_message('33', 'Saved from last session')],
      syncedAt: DateTime.now(),
    ));
    final local = ChatLocalCache(backend: disk);
    final api = _NetworkCounter();
    final realtime = _RealtimeStub();
    final controller = ChatController(contractId: 990025,
      userId: 'v13', partnerId: '6', channel: '',
      api: api, localCache: local, realtime: realtime);
    controller.start();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(controller.messages.single.text, 'Saved from last session');
    expect(controller.readyToSend, isTrue);
    expect(api.reads, 0);
    controller.dispose();
    await realtime.stream.close();
  });

  test('cache does not leak a signed image URL into durable storage', () async {
    final disk = _Disk();
    final cache = ChatLocalCache(backend: disk);
    await cache.saveHistory('v13', 15, ChatPage(
      messages: [ChatMessage(id: '5', senderId: '1', receiverId: '2',
        text: '', sentAt: 1796148000000, type: 'image',
        mediaUrl: 'https://cdn.example.test/private?secret=sensitive')],
      syncedAt: DateTime.now(),
    ));
    expect(disk.values.values.join(), isNot(contains('secret=sensitive')));
  });
}
