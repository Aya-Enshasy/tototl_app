import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/features/chat/controllers/chat_controller.dart';
import 'package:tototl_app/features/chat/models/chat_conversation.dart';
import 'package:tototl_app/features/chat/services/chat_api_service.dart';
import 'package:tototl_app/features/chat/services/chat_realtime_service.dart';

class _PendingHistoryApi extends ChatApiService {
  final history = Completer<ChatPage>();
  final sent = <String>[];
  final ids = <String>[];
  @override
  Future<ChatPage> messages(int contractId, {int limit = 50, int? before}) =>
      history.future;

  @override
  Future<ChatMessage> send(int contractId, {
    required String clientId,
    String text = '',
    String? attachmentPath,
    String? attachmentName,
  }) async {
    sent.add(text);
    ids.add(clientId);
    return ChatMessage.fromApi({
      'id': '901', 'clientId': clientId, 'senderId': '12',
      'receiverId': '34', 'sentAt': DateTime.now().millisecondsSinceEpoch,
      'text': text, 'type': 'text', 'deleted': false,
    });
  }

  @override
  Future<void> acknowledge(int contractId, String status, int messageId) async {}
}

class _FakeRealtime implements ChatRealtimeSource {
  final stream = StreamController<ChatRealtimeEvent>.broadcast();
  final watched = <String>[];
  @override
  Stream<ChatRealtimeEvent> get events => stream.stream;
  @override
  Future<void> watch(String channel) async { watched.add(channel); }
  @override
  void unwatch(String channel) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('composer and POST remain available while first history GET is stalled', () async {
    final api = _PendingHistoryApi();
    final realtime = _FakeRealtime();
    final chat = ChatController(
      contractId: 98765, userId: '12', partnerId: '34', channel: '',
      api: api, realtime: realtime,
    );
    chat.start();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(chat.loaded, isFalse);
    expect(chat.readyToSend, isTrue);
    expect(realtime.watched, isEmpty);

    chat.sendText('Sent while history is loading');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(api.sent, ['Sent while history is loading']);
    expect(chat.messages.length, 1);
    expect(chat.messages.single.text, 'Sent while history is loading');

    chat.bindRealtimeChannel('messages.12.34');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(realtime.watched, ['messages.12.34']);
    api.history.complete(const ChatPage(messages: [], nextCursor: null));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(chat.loaded, isTrue);
    expect(chat.messages.length, 1);
    chat.dispose();
    await realtime.stream.close();
  });

  test('503 during history sync does not disable composer', () async {
    final api = _PendingHistoryApi();
    final realtime = _FakeRealtime();
    final chat = ChatController(
      contractId: 98766, userId: '12', partnerId: '34',
      channel: 'messages.12.34', api: api, realtime: realtime,
    );
    chat.start();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    api.history.completeError(StateError('HTTP 503'));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(chat.loaded, isFalse);
    expect(chat.loadError, isNotNull);
    expect(chat.readyToSend, isTrue);
    chat.dispose();
    await realtime.stream.close();
  });
}
