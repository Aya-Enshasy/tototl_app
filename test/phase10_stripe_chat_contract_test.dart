import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/features/chat/models/chat_conversation.dart';
import 'package:tototl_app/features/company/services/company_collection_service.dart';
import 'package:tototl_app/features/company/services/pending_stripe_checkout_store.dart';

void main() {
  group('2026-12-01 Stripe /fund and /collect contract', () {
    test('real redirect response extracts exact provider URL and attempt ID', () {
      final snapshot = ContractFundingSnapshot.fromResponse({
        'success': true,
        'data': {
          'id': 14, 'status': 'accepted', 'payments': [],
          'payment': {
            'id': 3, 'status': 'pending', 'provider': 'stripe',
            'final': false, 'retry_allowed': false,
            'client_action': {
              'type': 'redirect',
              'token': 'https://checkout.stripe.com/c/pay/cs_test_example',
              'session_id': 'cs_test_example',
            }
          }
        }
      });
      expect(snapshot.contractStatus, 'accepted');
      expect(snapshot.paymentId, 3);
      expect(snapshot.hasPendingPayment, isTrue);
      expect(snapshot.isFunded, isFalse);
      expect(snapshot.finalState, isFalse);
      expect(snapshot.retryAllowed, isFalse);
      expect(snapshot.isTestSession, isTrue);
      expect(snapshot.checkoutUri?.host, 'checkout.stripe.com');
    });

    test('returned attempt with final cancelled status allows fresh quote', () {
      final snapshot = ContractFundingSnapshot.fromResponse({
        'data': {
          'status': 'accepted',
          'payment': {
            'id': 60, 'status': 'cancelled',
            'final': true, 'retry_allowed': true,
          },
        },
      });
      expect(snapshot.finalState, isTrue);
      expect(snapshot.retryAllowed, isTrue);
      expect(snapshot.checkoutUri, isNull);
    });

    test('confirmed attempt is never mistaken for a payable checkout', () {
      final snapshot = ContractFundingSnapshot.fromResponse({
        'data': {
          'status': 'accepted',
          'payment': {
            'id': 60, 'status': 'succeeded',
            'final': true, 'retry_allowed': false,
          },
        },
      });
      expect(snapshot.finalState, isTrue);
      expect(snapshot.retryAllowed, isFalse);
      expect(snapshot.hasPendingPayment, isFalse);
    });

    test('arbitrary redirect hosts are rejected', () {
      final snapshot = ContractFundingSnapshot.fromResponse({
        'data': {
          'status': 'accepted',
          'payment': {
            'id': 3, 'status': 'pending',
            'client_action': {
              'type': 'redirect',
              'token': 'https://checkout.stripe.com.bad.example/c/pay/false'
            }
          }
        },
      });
      expect(snapshot.checkoutUri, isNull);
    });

    test('UUID meets backend idempotency length and charset', () {
      expect(PendingStripeIdempotencyStore.isValid(
          'e2b4c6d8-1f3a-4b5c-8d7e-9a0b1c2d3e4f'), isTrue);
      expect(PendingStripeIdempotencyStore.isValid(''), isFalse);
      expect(PendingStripeIdempotencyStore.isValid('tiny'), isFalse);
      expect(PendingStripeIdempotencyStore.isValid(List.filled(121, 'a').join()), isFalse);
    });
  });

  group('Inline chat media and contract events', () {
    test('API image type shows inline photo', () {
      final message = ChatMessage.fromApi({
        'id': '921', 'senderId': '12', 'receiverId': '34',
        'text': '', 'sentAt': 1795874949434, 'type': 'image',
        'mediaUrl': 'https://files.example.com/photo.jpg',
      });
      expect(message.isImage, isTrue);
      expect(message.isFile, isFalse);
      expect(message.mediaUrl, isNotEmpty);
    });

    test('an image MIME type is not rendered as a generic document', () {
      final message = ChatMessage.fromApi({
        'id': '922', 'senderId': '12', 'receiverId': '34',
        'type': 'file', 'mimeType': 'image/png', 'mediaUrl': '',
      });
      expect(message.isImage, isTrue);
      expect(message.isFile, isFalse);
    });

    test('server-authored contract event remains a separate system bubble', () {
      final message = ChatMessage.fromApi({
        'id': '923', 'senderId': '0', 'receiverId': '12',
        'text': 'The contract was accepted.', 'type': 'contract_event',
      });
      expect(message.isContractEvent, isTrue);
      expect(message.text, 'The contract was accepted.');
    });
  });
}
