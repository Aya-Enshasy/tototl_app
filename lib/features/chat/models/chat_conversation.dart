/// API-backed chat models. Firebase keys are deliberately not used here.
/// The server is authoritative: only stable server message IDs and client UUIDs
/// identify messages, including after reconnects and duplicate Pusher events.
/// Server-generated contract lifecycle event embedded in a normal text message.
/// `senderId` is not a label for this event; the event itself is authoritative.
class ChatContractEvent {
  const ChatContractEvent({required this.key, required this.contractId,
    this.contractTitle});
  final String key;
  final int contractId;
  final String? contractTitle;

  static ChatContractEvent? fromApi(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final id = int.tryParse('${map['contractId'] ?? ''}');
    if (id == null || id <= 0) return null;
    final key = '${map['key'] ?? ''}'.trim();
    if (key.isEmpty) return null;
    final title = '${map['contractTitle'] ?? ''}'.trim();
    return ChatContractEvent(key: key, contractId: id,
      contractTitle: title.isEmpty || title == 'null' ? null : title);
  }

  Map<String, dynamic> toJson() => {
    'key': key, 'contractId': contractId, 'contractTitle': contractTitle,
  };

  String localized(String fallback, {String language = 'en'}) {
    final translations = language == 'ar' ? const <String, String>{
      'contract_created': 'تم عرض العقد',
      'contract_signed': 'تم توقيع العقد',
      'contract_declined': 'تم رفض العقد',
      'contract_funded': 'تم تمويل العقد وحجز المبلغ',
      'work_started': 'بدأ العمل على العقد',
      'work_delivered': 'تم تسليم العمل للمراجعة',
      'revision_requested': 'طُلب تعديل العمل',
      'work_approved': 'تم اعتماد العمل',
      'contract_cancelled': 'تم إلغاء العقد',
      'contract_terminated': 'تم إنهاء العقد',
      'contract_reviewed': 'تم تقديم تقييم للعقد',
    } : const <String, String>{
      'contract_created': 'Contract offered',
      'contract_signed': 'Contract signed',
      'contract_declined': 'Contract declined',
      'contract_funded': 'Contract funded in escrow',
      'work_started': 'Work started',
      'work_delivered': 'Work delivered for review',
      'revision_requested': 'Revision requested',
      'work_approved': 'Work approved',
      'contract_cancelled': 'Contract cancelled',
      'contract_terminated': 'Contract terminated',
      'contract_reviewed': 'Contract reviewed',
    };
    final action = translations[key];
    if (action == null) return fallback; // Unknown event: show server text.
    final contract = contractTitle == null ? '#$contractId'
        : '“$contractTitle” (#$contractId)';
    return '$action: $contract';
  }
}

class ChatConversation {
  const ChatConversation({
    required this.id,
    required this.contractId,
    required this.partnerId,
    required this.partnerName,
    required this.lastMessage,
    required this.lastMessageAt,
    required this.lastSenderId,
    required this.realtimeChannel,
    this.partnerPhotoUrl = '',
    this.unreadCount = 0,
    this.lastMessageEvent,
    this.contractIds = const [],
  });

  final String id;
  final int contractId;
  final List<int> contractIds;
  final String partnerId;
  final String partnerName;
  final String partnerPhotoUrl;
  final String lastMessage;
  final int lastMessageAt;
  final String lastSenderId;
  final String realtimeChannel;
  final int unreadCount;
  final ChatContractEvent? lastMessageEvent;

  factory ChatConversation.fromApi(Map<String, dynamic> json, String currentUserId) {
    final partner = _object(json['partner']) ??
        _object(json['other_user']) ?? _object(json['other_participant']) ??
        _object(json['counterpart']) ?? const <String, dynamic>{};
    final company = _object(json['company']) ?? const <String, dynamic>{};
    final pilot = _object(json['pilot']) ?? const <String, dynamic>{};
    final companyId = _string(json['company_id']);
    final pilotId = _string(json['pilot_id']);
    final rolesPartner = currentUserId == companyId ? pilot : company;
    final roleId = currentUserId == companyId ? pilotId : companyId;
    final parsedContractIds = (json['contract_ids'] is List)
        ? (json['contract_ids'] as List)
            .map((e) => int.tryParse('$e'))
            .whereType<int>().where((e) => e > 0).toList()
        : <int>[];
    final contractId = _int(json['contract_id']) ??
        (parsedContractIds.isEmpty ? 0 : parsedContractIds.first);
    final last = _object(json['last_message']);
    final channel = _firstString([
      json['realtime_channel'], json['channel'],
      companyId.isNotEmpty && pilotId.isNotEmpty
          ? 'messages.$companyId.$pilotId' : null,
    ]);
    return ChatConversation(
      id: _firstString([json['conversation_id'], json['id'], channel, '$contractId']),
      contractId: contractId,
      contractIds: parsedContractIds,
      realtimeChannel: channel,
      partnerId: _firstString([
        json['partner_user_id'], json['partner_id'], partner['user_id'],
        partner['id'], rolesPartner['user_id'], rolesPartner['id'], roleId,
      ]),
      partnerName: _firstString([
        partner['name'], partner['display_name'], json['partner_name'],
        json['other_user_name'], rolesPartner['name'],
        json['company_name'], json['pilot_name'],
      ], fallback: 'Conversation'),
      partnerPhotoUrl: _firstString([
        partner['profile_photo_url'], partner['photo_url'], partner['avatar'],
        json['partner_photo_url'], rolesPartner['profile_photo_url'],
      ]),
      lastMessageEvent: ChatContractEvent.fromApi(json['last_message_event'] ??
          last?['event']),
      lastMessage: last == null ? _string(json['last_message']) :
          _firstString([last['text'], last['preview'], last['type']]),
      lastMessageAt: _timestamp(json['last_message_at'] ??
          last?['sentAt'] ?? last?['sent_at']),
      lastSenderId: _firstString([json['last_sender_id'], last?['senderId']]),
      unreadCount: (_int(json['unread_count']) ?? 0).clamp(0, 999999).toInt(),
    );
  }
}

class ChatReceipt {
  const ChatReceipt({
    required this.participantId,
    this.deliveredId = 0,
    this.readId = 0,
  });
  final String participantId;
  final int deliveredId;
  final int readId;

  factory ChatReceipt.fromApi(Map<String, dynamic> json) => ChatReceipt(
    participantId: _string(json['participant_id']),
    deliveredId: _int(json['last_delivered_message_id']) ?? 0,
    readId: _int(json['last_read_message_id']) ?? 0,
  );

  ChatReceipt merge(ChatReceipt next) => ChatReceipt(
    participantId: participantId,
    deliveredId: deliveredId > next.deliveredId ? deliveredId : next.deliveredId,
    readId: readId > next.readId ? readId : next.readId,
  );
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.receiverId,
    required this.text,
    required this.sentAt,
    this.clientId,
    this.type = 'text',
    this.mediaUrl = '',
    this.mediaDurationMs = 0,
    this.mimeType = '',
    this.fileName = '',
    this.fileSize,
    this.deleted = false,
    this.deletedAt,
    this.event,
    this.delivery = ChatDelivery.sent,
  });

  final String id;
  final String senderId;
  final String receiverId;
  final String text;
  final int sentAt;
  final String? clientId;
  final String type;
  final String mediaUrl;
  final int mediaDurationMs;
  final String mimeType;
  final String fileName;
  final int? fileSize;
  final bool deleted;
  final int? deletedAt;
  final ChatContractEvent? event;
  final ChatDelivery delivery;

  bool get isImage => type == 'image' || mimeType.startsWith('image/');
  bool get isFile => type == 'file' && !isImage;
  bool get isContractEvent => event != null ||
      const {'system', 'contract_event', 'contract-event'}.contains(type);
  bool get isPending => delivery != ChatDelivery.sent;
  bool get isServerMessage => int.tryParse(id) != null;

  factory ChatMessage.fromApi(Map<String, dynamic> json) {
    final deleted = json['deleted'] == true;
    return ChatMessage(
      id: _string(json['id']),
      clientId: _nullableString(json['clientId']),
      senderId: _string(json['senderId']),
      receiverId: _string(json['receiverId']),
      sentAt: _timestamp(json['sentAt']),
      text: deleted ? '' : _string(json['text']),
      type: _firstString([json['type']], fallback: 'text'),
      event: ChatContractEvent.fromApi(json['event']),
      mediaUrl: deleted ? '' : _string(json['mediaUrl']),
      mediaDurationMs: _int(json['mediaDurationMs']) ?? 0,
      mimeType: _string(json['mimeType']),
      fileName: deleted ? '' : _string(json['fileName']),
      fileSize: deleted ? null : _int(json['fileSize']),
      deleted: deleted,
      deletedAt: _int(json['deletedAt']),
    );
  }

  ChatMessage copyWith({ChatDelivery? delivery}) => ChatMessage(
    id: id, clientId: clientId, senderId: senderId, receiverId: receiverId,
    text: text, sentAt: sentAt, type: type, mediaUrl: mediaUrl,
    mediaDurationMs: mediaDurationMs, mimeType: mimeType,
    fileName: fileName, fileSize: fileSize,
    event: event, deleted: deleted, deletedAt: deletedAt, delivery: delivery ?? this.delivery,
  );

  ChatMessage asDeleted(int? when) => ChatMessage(
    id: id, clientId: clientId, senderId: senderId, receiverId: receiverId,
    text: '', sentAt: sentAt, type: type, event: event,
    deleted: true, deletedAt: when,
  );
}

enum ChatDelivery { queued, sending, failed, sent }

class ChatPage {
  const ChatPage({required this.messages, this.nextCursor, this.partnerReceipt,
    this.syncedAt});
  final List<ChatMessage> messages;
  final int? nextCursor;
  final ChatReceipt? partnerReceipt;
  // Last successful REST sync, NOT last incoming Pusher message / cache write.
  // Allows a recently-synced conversation to reopen without another HTTP GET.
  final DateTime? syncedAt;
}

String _string(Object? value) => value?.toString().trim() ?? '';
String? _nullableString(Object? value) {
  final str = _string(value);
  return str.isEmpty || str == 'null' ? null : str;
}
String _firstString(List<Object?> values, {String fallback = ''}) {
  for (final value in values) {
    final str = _nullableString(value);
    if (str != null) return str;
  }
  return fallback;
}
int? _int(Object? value) => value is int ? value : int.tryParse(_string(value));
int _timestamp(Object? value) {
  if (value == null) return 0;
  final n = _int(value);
  if (n != null) return n < 10000000000 ? n * 1000 : n;
  return DateTime.tryParse(_string(value))?.millisecondsSinceEpoch ?? 0;
}
Map<String, dynamic>? _object(Object? raw) =>
    raw is Map ? Map<String, dynamic>.from(raw) : null;
