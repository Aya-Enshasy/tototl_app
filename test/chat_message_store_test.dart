import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/features/chat/models/chat_conversation.dart';
import 'package:tototl_app/features/chat/services/chat_message_store.dart';
import 'package:tototl_app/features/chat/services/chat_realtime_service.dart';
import 'package:tototl_app/features/chat/controllers/chat_controller.dart';

ChatMessage fromServer(int id, {String? uuid, bool deleted = false}) =>
  ChatMessage.fromApi({
    'id': '$id', 'clientId': uuid,
    'senderId': '12', 'receiverId': '34',
    'sentAt': 1796045134000, 'type': 'text',
    'text': deleted ? '' : 'test $id',
    'deleted': deleted, 'deletedAt': deleted ? 1796045135000 : null,
  });

void main() {
  test('Pusher + HTTP duplicate message is shown only once by server ID', () {
    final store = ChatMessageStore();
    store.upsert(fromServer(919));
    store.upsert(fromServer(919));
    store.upsertMany([fromServer(919)]);
    expect(store.all.length, 1);
  });

  test('Pusher echo with matching clientId removes optimistic placeholder', () {
    final store = ChatMessageStore();
    store.putPending(ChatMessage(
      id: 'local:abc', clientId: 'abc', senderId: '12', receiverId: '34',
      text: 'test', sentAt: 1796045134000, delivery: ChatDelivery.sending,
    ));
    expect(store.all.length, 1);
    store.upsert(fromServer(919, uuid: 'abc'));
    expect(store.all.length, 1);
    expect(store.all.single.id, '919');
    expect(store.hasSavedClient('abc'), isTrue);
  });

  test('deletion remains in position even after delayed created event', () {
    final store = ChatMessageStore();
    store.upsertMany([fromServer(918), fromServer(919), fromServer(920)]);
    store.delete('919', 1796045135000);
    store.upsert(fromServer(919));
    expect(store.all.length, 3);
    expect(store.all[1].deleted, true);
    expect(store.all[1].text, '');
    expect(store.all[1].mediaUrl, '');
  });

  test('tombstone received before message created is never resurrected', () {
    final store = ChatMessageStore();
    store.delete('921', 1796045135000);
    store.upsert(fromServer(921));
    expect(store.all.single.deleted, true);
  });

  test('receipt watermarks never move backwards', () {
    const previous = ChatReceipt(participantId: '34', deliveredId: 921, readId: 919);
    const older = ChatReceipt(participantId: '34', deliveredId: 920, readId: 918);
    const newer = ChatReceipt(participantId: '34', deliveredId: 923, readId: 920);
    expect(previous.merge(older).readId, 919);
    expect(previous.merge(newer).deliveredId, 923);
    expect(previous.merge(newer).readId, 920);
  });

  test('conversations parse unread_count and contract/channel', () {
    final conversation = ChatConversation.fromApi({
      'contract_id': 24, 'contract_ids': [24, 26],
      'company_id': 12, 'pilot_id': 34,
      'partner': {'id': '34', 'name': 'Pilot'},
      'unread_count': 3,
      'realtime_channel': 'messages.12.34',
      'last_message': 'Done',
    }, '12');
    expect(conversation.contractId, 24);
    expect(conversation.contractIds, [24, 26]);
    expect(conversation.unreadCount, 3);
    expect(conversation.realtimeChannel, 'messages.12.34');
  });

  test('secure private channel refuses arbitrary Pusher channel names', () {
    expect(ChatRealtimeService.privateChannel('messages.12.34'),
      'private-messages.12.34');
    expect(ChatRealtimeService.privateChannel('private-messages.12.34'),
      'private-messages.12.34');
    expect(ChatRealtimeService.privateChannel('public-test'), isNull);
    expect(ChatRealtimeService.privateChannel('private-messages.all'), isNull);
  });

  test('client-generated UUID format is RFC 4122 v4 and varies per message', () {
    final first = chatUuidV4();
    final second = chatUuidV4();
    expect(first, isNot(second));
    expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
        .hasMatch(first), isTrue);
  });
}
