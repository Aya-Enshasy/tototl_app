import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/features/chat/controllers/chat_controller.dart';
import 'package:tototl_app/features/chat/models/chat_conversation.dart';
import 'package:tototl_app/features/chat/services/chat_api_service.dart';
import 'package:tototl_app/features/chat/services/chat_realtime_service.dart';

class _FakeApi extends ChatApiService {
  _FakeApi();
  final List<String> texts = [];
  final List<String> ids = [];
  final List<Completer<ChatMessage>> waits = [];

  @override
  Future<ChatPage> messages(int contractId, {int limit = 50, int? before}) async =>
      const ChatPage(messages: [], nextCursor: null);

  @override
  Future<ChatMessage> send(int contractId, {
    required String clientId, String text = '',
    String? attachmentPath, String? attachmentName,
  }) {
    texts.add(text);
    ids.add(clientId);
    final pending = Completer<ChatMessage>();
    waits.add(pending);
    return pending.future;
  }

  @override
  Future<void> acknowledge(int contractId, String status, int messageId) async {}
}

class _FakeRealtime implements ChatRealtimeSource {
  final StreamController<ChatRealtimeEvent> stream =
      StreamController<ChatRealtimeEvent>.broadcast();
  @override
  Stream<ChatRealtimeEvent> get events => stream.stream;
  @override
  Future<void> watch(String channel) async {}
  @override
  void unwatch(String channel) {}
}

ChatMessage _saved(int id, String clientId, String text) => ChatMessage.fromApi({
  'id': '$id', 'clientId': clientId, 'senderId': '12',
  'receiverId': '34', 'sentAt': 1796045134000,
  'text': text, 'type': 'text', 'deleted': false,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('concurrent user taps enqueue strictly ordered sends', () async {
    final api = _FakeApi();
    final realtime = _FakeRealtime();
    final controller = ChatController(contractId: 24, userId: '12',
      partnerId: '34', channel: 'messages.12.34', api: api, realtime: realtime);
    controller.start();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    controller.sendText('first');
    controller.sendText('second');
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(controller.messages.length, 2, reason: 'Optimistic UI shows both');
    expect(api.texts, ['first'], reason: 'Only one POST in flight');
    api.waits.first.complete(_saved(921, api.ids.first, 'first'));
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(api.texts, ['first', 'second']);
    api.waits[1].complete(_saved(922, api.ids[1], 'second'));
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(controller.messages.where((m) => m.isServerMessage).length, 2);
    controller.dispose();
    await realtime.stream.close();
  });

  test('Pusher duplicate, tombstone and partner read receipt reconcile', () async {
    final api = _FakeApi();
    final realtime = _FakeRealtime();
    final controller = ChatController(contractId: 24, userId: '12',
        partnerId: '34', channel: 'messages.12.34', api: api, realtime: realtime);
    controller.start();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final payload = {
      'message': {
        'id': '919', 'clientId': null, 'senderId': '34',
        'receiverId': '12', 'sentAt': 1796045134000,
        'text': 'Hello', 'type': 'text', 'deleted': false,
      },
    };
    realtime.stream.add(ChatRealtimeEvent('private-messages.12.34',
        'message.created', payload));
    realtime.stream.add(ChatRealtimeEvent('private-messages.12.34',
        'message.created', payload));
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(controller.messages.length, 1);
    realtime.stream.add(const ChatRealtimeEvent('private-messages.12.34',
      'conversation.receipt.updated', {
        'participant_id': '34', 'last_delivered_message_id': '919',
        'last_read_message_id': '919',
      }));
    realtime.stream.add(const ChatRealtimeEvent('private-messages.12.34',
        'message.deleted', {'message_id': '919', 'deleted_at': 1796045135000}));
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(controller.partnerReceipt?.readId, 919);
    expect(controller.messages.single.deleted, isTrue);
    controller.dispose();
    await realtime.stream.close();
  });

  test('uncertain HTTP failure preserves UUID for explicit retry', () async {
    final api = _FakeApi();
    final realtime = _FakeRealtime();
    final controller = ChatController(contractId: 24, userId: '12',
        partnerId: '34', channel: 'messages.12.34', api: api, realtime: realtime);
    controller.start();
    await Future<void>.delayed(const Duration(milliseconds: 25));
    controller.sendText('first');
    await Future<void>.delayed(const Duration(milliseconds: 70));
    final originalId = api.ids.first;
    api.waits.first.completeError(StateError('lost response'));
    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(controller.messages.single.delivery, ChatDelivery.failed);
    controller.retry(originalId);
    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(api.ids, [originalId, originalId]);
    api.waits.last.complete(_saved(921, originalId, 'first'));
    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(controller.messages.length, 1);
    expect(controller.messages.single.id, '921');
    controller.dispose();
    await realtime.stream.close();
  });
}
