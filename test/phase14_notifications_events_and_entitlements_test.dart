import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/core/notifications/push_notification_coordinator.dart';
import 'package:tototl_app/features/notifications/models/notification_model.dart';
import 'package:tototl_app/features/notifications/services/notification_preferences_service.dart';
import 'package:tototl_app/features/chat/models/chat_conversation.dart';
import 'package:tototl_app/features/subscriptions/models/subscription_entitlements_model.dart';
import 'package:tototl_app/features/pilot/models/pilot_job_model.dart';

void main() {
  test('server preferences contain exactly the eight documented categories', () {
    final response = <String, dynamic>{'success': true, 'data': {
      'preferences': {for (final key in NotificationPreferencesService.categories)
        key: key != 'messages'},
    }};
    final parsed = NotificationPreferencesService.parse(response);
    expect(parsed.length, 8);
    expect(parsed['messages'], false);
    expect(parsed['account'], true);
    expect(() => NotificationPreferencesService.parse({'success': false}),
      throwsFormatException);
  });

  test('push-only message carries conversation ID without server inbox ID', () {
    final notification = PushNotificationCoordinator.notificationFromPayload({
      'type': 'message_received', 'category': 'messages',
      'related_type': 'conversation', 'related_id': '7',
    }, notificationId: 'firebase-transport-id');
    expect(notification.isMessageReceived, true);
    expect(notification.relatedId, 7);
    expect(notification.relatesToConversation, true);
    expect(notification.id, isEmpty); // No false read receipt.
  });

  test('new job invitation, matching job and reminders resolve via FCM fields', () {
    final invite = AppNotificationModel.fromJson({
      'id': 'server-id', 'type': 'job_invitation',
      'related_type': 'job_posting', 'related_id': '42',
    });
    expect(invite.isJobInvitation, true);
    expect(invite.relatesToJobPosting, true);
    expect(invite.relatedId, 42);
    expect(AppNotificationModel.fromJson({
      'type': 'job_reminder', 'related_type': 'contract', 'related_id': '25',
    }).relatesToContract, true);
    expect(AppNotificationModel.fromJson({
      'type': 'job_matched', 'related_type': 'job_posting',
    }).relatedId, isNull); // Daily digest links to job list.
  });

  test('event is parsed although type is text, and links to its own contract', () {
    final message = ChatMessage.fromApi({
      'id': '310', 'senderId': '7', 'type': 'text',
      'text': 'Work was delivered for review: Roof survey (#24)',
      'sentAt': 1796148000000,
      'event': {'key': 'work_delivered', 'contractId': 24,
        'contractTitle': 'Roof survey'},
    });
    expect(message.isContractEvent, true);
    expect(message.event?.contractId, 24);
    expect(message.event?.localized(message.text, language: 'ar'),
      contains('تم تسليم العمل'));
    expect(message.copyWith(delivery: ChatDelivery.sent).event?.contractId, 24);
  });

  test('unknown event falls back to server text and ordinary messages stay plain', () {
    final unknown = ChatMessage.fromApi({'id': '11', 'senderId': '8',
      'type': 'text', 'text': 'New event', 'event': {
        'key': 'later_added_event', 'contractId': 10,
      }});
    expect(unknown.event?.localized(unknown.text, language: 'ar'), 'New event');
    final plain = ChatMessage.fromApi({'id': '12', 'type': 'text', 'text': 'Hello',
      'event': null});
    expect(plain.isContractEvent, false);
  });

  test('last_message_event identifies inbox system preview', () {
    final item = ChatConversation.fromApi({
      'conversation_id': 7, 'contract_id': 24,
      'last_message': 'A contract was offered',
      'last_message_event': {'key': 'contract_created', 'contractId': 24,
        'contractTitle': 'Roof survey'},
    }, '3');
    expect(item.lastMessageEvent?.contractId, 24);
    expect(item.lastMessageEvent?.localized(item.lastMessage, language: 'ar'),
      contains('تم عرض العقد'));
  });

  test('subscription usage preserves quota and expiration data', () {
    final model = SubscriptionEntitlementsModel.fromJson({
      'limits': {'max_visible_jobs': 1},
      'usage': {'max_pilot_profile_views_per_month': {
        'kind': 'quota', 'limit': 5, 'used': 4, 'remaining': 1,
        'resets_at': '2027-01-01T00:00:00Z',
      }},
    });
    expect(model.usage['max_pilot_profile_views_per_month']?['remaining'], 1);
    expect(const PilotJobsPage(hiddenByPlan: 18).hiddenByPlan, 18);
  });
}
