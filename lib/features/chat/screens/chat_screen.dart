import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui show TextDirection;

import 'package:file_picker/file_picker.dart';
import 'package:dio/dio.dart';
import '../../../core/network/transient_request_policy.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/localization/app_language.dart';
import '../../../core/theme/app_colors.dart';
import '../controllers/chat_controller.dart';
import '../models/chat_conversation.dart';
import '../services/chat_api_service.dart';
import '../services/chat_local_cache.dart';
import '../services/chat_realtime_service.dart';
import '../../../core/storage/user_session_storage.dart';
import '../../company/screens/contract/company_contract_detail_screen.dart';
import '../../pilot/screens/contract/pilot_contract_detail_screen.dart';

String _tr(String text) => AppLanguage.text(text);

/// One conversation per company/pilot pair, across any number of contracts.
/// An authorized contract ID is required by the REST backend; old entrypoints
/// may omit it, in which case it is resolved from GET conversations first.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.currentUserId,
    required this.currentUserName,
    required this.partnerId,
    required this.partnerName,
    this.currentUserPhotoUrl = '',
    this.partnerPhotoUrl = '',
    this.contractId,
    this.realtimeChannel,
  });

  final String currentUserId;
  final String currentUserName;
  final String partnerId;
  final String partnerName;
  final String currentUserPhotoUrl;
  final String partnerPhotoUrl;
  final int? contractId;
  final String? realtimeChannel;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen>
    with WidgetsBindingObserver {
  final TextEditingController _composer = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final FocusNode _focus = FocusNode();
  final ImagePicker _picker = ImagePicker();
  final ChatApiService _api = ChatApiService();
  ChatController? _chat;
  String? _openError;
  bool _resolving = true;
  bool _scrolledUp = false;
  int _lastLength = 0;
  bool _uploading = false;
  bool _paging = false;
  bool _bindingChannel = false;
  Timer? _resolveTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_handleScroll);
    _open();
  }

  Future<void> _open() async {
    // Opening by contract ID must not block on GET conversations: that route
    // often takes 10-30 seconds and can return 429 while history is healthy.
    // The known contract ID addresses the REST endpoints; the server checks access.
    var contractId = widget.contractId;
    var channel = widget.realtimeChannel;
    final cached = ChatApiService.cachedConversations(widget.currentUserId);

    final requestedContractId = contractId;
    List<ChatConversation> matches(List<ChatConversation> inbox) => inbox.where((c) =>
      (requestedContractId != null && requestedContractId > 0 &&
        (c.contractId == requestedContractId ||
            c.contractIds.contains(requestedContractId))) ||
      (c.partnerId.isNotEmpty && c.partnerId == widget.partnerId)
    ).toList();

    final matching = matches(cached);
    if (matching.isNotEmpty) {
      contractId ??= matching.first.contractId;
      if (channel == null ||
          ChatRealtimeService.privateChannel(channel) == null) {
        channel = matching.first.realtimeChannel;
      }
    }

    final resolvedContractId = contractId;
    if (resolvedContractId != null && resolvedContractId > 0) {
      _showConversation(resolvedContractId, channel ?? '');
      // Resolve optional real-time updates in the background. Never keep the
      // composer or REST history waiting for the entire inbox to load.
      if (ChatRealtimeService.privateChannel(channel ?? '') == null) {
        unawaited(_bindChannelLater(resolvedContractId));
      }
      return;
    }

    // Legacy entrypoints without a contract ID must resolve a server-authorized
    // contract first; typing remains visible but sending stays disabled.
    try {
      final inbox = await _api.conversations(widget.currentUserId);
      if (!mounted) return;
      final results = matches(inbox);
      if (results.isEmpty || results.first.contractId <= 0) {
        throw StateError('No authorized contract found for this conversation.');
      }
      _showConversation(results.first.contractId, results.first.realtimeChannel);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _resolving = false;
        _openError = error is DioException &&
                TransientRequestPolicy.shouldRetryGet(error)
            ? _tr('Server is busy. Tap Try again to open messages.')
            : _tr('Could not open this conversation. Check your connection or contract access.');
      });
    }
  }

  void _showConversation(int contractId, String channel) {
    if (!mounted) return;
    if (kDebugMode) debugPrint('[TOTOTL][CHAT_V13][LOCAL_FIRST_CONVERSATION]');
    final previous = _chat;
    previous?.removeListener(_onMessagesUpdated);
    previous?.dispose();
    final controller = ChatController(
      contractId: contractId,
      userId: widget.currentUserId,
      partnerId: widget.partnerId,
      channel: channel,
    );
    controller.addListener(_onMessagesUpdated);
    setState(() {
      _chat = controller;
      _resolving = false;
      _openError = null;
    });
    controller.start();
    // Store an inbox index from an already-opened contract, so next launch
    // does not depend on GET /messages/conversations to show this chat.
    unawaited(ChatLocalCache.instance.rememberConversation(
      widget.currentUserId, contractId: contractId,
      partnerId: widget.partnerId, partnerName: widget.partnerName,
      partnerPhotoUrl: widget.partnerPhotoUrl,
      realtimeChannel: channel,
    ));
  }

  Future<void> _bindChannelLater(int contractId) async {
    if (_bindingChannel) return;
    _bindingChannel = true;
    try {
      // Cached channel is enough to subscribe immediately; resolving it must
      // not fire a full inbox GET on every chat open.
      final local = await ChatLocalCache.instance.loadInbox(widget.currentUserId);
      if (!mounted || _chat?.contractId != contractId) return;
      for (final item in local) {
        if ((item.contractId == contractId || item.contractIds.contains(contractId)) &&
            item.partnerId == widget.partnerId &&
            ChatRealtimeService.privateChannel(item.realtimeChannel) != null) {
          _chat?.bindRealtimeChannel(item.realtimeChannel);
          return;
        }
      }
      // No cached channel on a first-ever visit: fetch only in the background.
      // The composer/history remain usable while this slow lookup runs.
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!mounted || _chat?.contractId != contractId) return;
      final inbox = await _api.conversations(widget.currentUserId);
      if (!mounted || _chat?.contractId != contractId) return;
      for (final item in inbox) {
        if ((item.contractId == contractId || item.contractIds.contains(contractId)) &&
            item.partnerId == widget.partnerId &&
            ChatRealtimeService.privateChannel(item.realtimeChannel) != null) {
          _chat?.bindRealtimeChannel(item.realtimeChannel);
          break;
        }
      }
    } catch (_) {
      // Pusher is optional. REST history, sending and the composer remain usable.
    } finally {
      _bindingChannel = false;
    }
  }

  void _onMessagesUpdated() {
    if (!mounted) return;
    final chat = _chat;
    if (chat == null) return;
    final count = chat.messages.length;
    final shouldScroll = count > _lastLength && !_scrolledUp;
    _lastLength = count;
    setState(() {});
    if (shouldScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    }
  }

  void _handleScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final scrolledUp = position.maxScrollExtent - position.pixels > 160;
    if (scrolledUp != _scrolledUp) {
      setState(() { _scrolledUp = scrolledUp; });
      _chat?.setAtBottom(!scrolledUp);
    }
    if (position.pixels < 100 &&
        position.userScrollDirection == ScrollDirection.forward &&
        _chat?.hasMore == true) {
      _loadPrevious();
    }
  }

  Future<void> _loadPrevious() async {
    final chat = _chat;
    if (_paging || chat == null || !chat.hasMore || chat.loadingOlder) return;
    _paging = true;
    final beforeMax = _scroll.hasClients ? _scroll.position.maxScrollExtent : 0.0;
    final beforePixels = _scroll.hasClients ? _scroll.position.pixels : 0.0;
    try {
      await chat.loadPrevious();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final delta = _scroll.position.maxScrollExtent - beforeMax;
        final target = (beforePixels + delta).clamp(
            _scroll.position.minScrollExtent, _scroll.position.maxScrollExtent).toDouble();
        _scroll.jumpTo(target);
      });
    } finally {
      _paging = false;
    }
  }

  void _scrollToBottom() {
    if (!mounted || !_scroll.hasClients) return;
    _scroll.animateTo(_scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
    _chat?.setAtBottom(true);
  }

  void _send() {
    final text = _composer.text.trim();
    if (text.isEmpty || _chat?.readyToSend != true) return;
    if (text.length > 4000) {
      _snack(_tr('Message is limited to 4000 characters.'));
      return;
    }
    _chat?.sendText(text);
    _composer.clear();
    _focus.requestFocus();
    _scrollToBottom();
  }

  Future<void> _attach() async {
    if (_uploading || _chat?.readyToSend != true) return;
    final type = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _attachmentAction(ctx, 'Photo', Icons.photo_library_outlined, 'gallery'),
          _attachmentAction(ctx, 'Camera', Icons.photo_camera_outlined, 'camera'),
          _attachmentAction(ctx, 'Document', Icons.description_outlined, 'file'),
        ]),
      )),
    );
    if (type == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      String? path;
      String? name;
      if (type == 'file') {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: [
            'jpg','jpeg','png','webp','pdf','txt','csv',
            'doc','docx','xls','xlsx','zip',
          ],
        );
        if (result != null && result.files.isNotEmpty) {
          final file = result.files.single;
          path = file.path;
          name = file.name;
        }
      } else {
        final image = await _picker.pickImage(
          source: type == 'camera' ? ImageSource.camera : ImageSource.gallery,
        );
        if (image != null) {
          path = image.path;
          name = image.name;
        }
      }
      if (path == null || name == null) return;
      final file = File(path);
      final size = await file.length();
      final ext = name.split('.').last.toLowerCase();
      final isImage = ['jpg', 'jpeg', 'png', 'webp'].contains(ext);
      final maxBytes = isImage ? 10 * 1024 * 1024 : 20 * 1024 * 1024;
      if (size > maxBytes) {
        _snack(isImage ? _tr('Images must be under 10 MB.')
            : _tr('Files must be under 20 MB.'));
        return;
      }
      _chat?.sendAttachment(path, name);
      _scrollToBottom();
    } catch (_) {
      _snack(_tr('Could not attach this file.'));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Widget _attachmentAction(BuildContext ctx, String label, IconData icon, String value) =>
      ListTile(
        leading: Icon(icon, color: AppColors.logoTurquoiseDark),
        title: Text(_tr(label), style: const TextStyle(color: AppColors.navy)),
        onTap: () => Navigator.pop(ctx, value),
      );

  Future<void> _openEventContract(ChatMessage message) async {
    final id = message.event?.contractId;
    if (id == null || id <= 0 || !mounted) return;
    final role = (await UserSessionStorage.getRole())?.toLowerCase();
    if (!mounted) return;
    if (role == 'company') {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => CompanyContractDetailScreen(contractId: id)));
    } else if (role == 'pilot') {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PilotContractDetailScreen(contractId: id)));
    }
  }

  Future<void> _openAttachment(ChatMessage msg) async {
    final chat = _chat;
    if (chat == null || msg.deleted || !msg.isServerMessage || msg.isImage) return;
    try {
      final url = await chat.mediaLink(msg);
      if (!mounted) return;
      final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!opened) _snack(_tr('Could not open attachment.'));
    } catch (_) {
      _snack(_tr('Attachment is unavailable. Try again.'));
    }
  }

  Future<void> _draftActions(ChatMessage message) async {
    if (message.delivery == ChatDelivery.sending || message.clientId == null) return;
    final action = await showModalBottomSheet<String>(
      context: context, builder: (ctx) => SafeArea(child: ListTile(
        leading: const Icon(Icons.delete_outline, color: Colors.red),
        title: Text(_tr('Remove unsent message')),
        onTap: () => Navigator.pop(ctx, 'discard'),
      )),
    );
    if (action == 'discard') _chat?.discardDraft(message.clientId!);
  }

  Future<void> _actions(ChatMessage message) async {
    if (message.deleted) return;
    final mine = message.senderId == widget.currentUserId;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.bg,
      builder: (ctx) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (message.text.isNotEmpty) ListTile(
          leading: const Icon(Icons.copy_rounded, color: AppColors.navy),
          title: Text(_tr('Copy text')),
          onTap: () => Navigator.pop(ctx, 'copy')),
        if (mine && message.isServerMessage) ListTile(
          leading: const Icon(Icons.delete_outline, color: Colors.red),
          title: Text(_tr('Delete message'), style: const TextStyle(color: Colors.red)),
          onTap: () => Navigator.pop(ctx, 'delete')),
      ])),
    );
    if (!mounted) return;
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: message.text));
    } else if (action == 'delete') {
      final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: Text(_tr('Delete message?')),
        content: Text(_tr('A deleted message remains visible as a deletion marker.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_tr('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(_tr('Delete'))),
        ],
      ));
      if (confirmed == true) {
        try { await _chat?.deleteMessage(message); }
        catch (_) { _snack(_tr('Deletion not confirmed. Refresh before retrying.')); }
      }
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg), behavior: SnackBarBehavior.floating,
    ));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _chat?.onResume();
    final chat = _chat;
    if (chat != null &&
        ChatRealtimeService.privateChannel(chat.channel) == null) {
      unawaited(_bindChannelLater(chat.contractId));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resolveTimer?.cancel();
    _chat?.removeListener(_onMessagesUpdated);
    _chat?.dispose();
    _scroll.dispose();
    _focus.dispose();
    _composer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chat = _chat;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.white,
        iconTheme: const IconThemeData(color: AppColors.navy),
        titleSpacing: 0,
        title: Row(children: [
          _Avatar(widget.partnerName, widget.partnerPhotoUrl, radius: 19),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.partnerName, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, color: AppColors.navy,
                    fontWeight: FontWeight.w800)),
            Text(_tr('Contract conversation'),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, color: AppColors.grey)),
          ])),
        ]),
        actions: [IconButton(tooltip: _tr('Refresh messages'),
            onPressed: chat?.refresh,
            icon: const Icon(Icons.refresh_rounded))],
      ),
      body: SafeArea(child: Column(children: [
        if (chat?.liveNotice != null)
          Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Text(chat!.liveNotice!, style: const TextStyle(
                color: AppColors.grey, fontSize: 11))),
        Expanded(child: _buildMessages(chat)),
        // This is part of the chat layout, not a reward for a successful GET.
        // A 503 while fetching previous messages must never hide the input.
        _buildComposer(),
      ])),
      floatingActionButton: _scrolledUp ? Padding(
        padding: const EdgeInsets.only(bottom: 72),
        child: FloatingActionButton.small(
          backgroundColor: Colors.white, onPressed: _scrollToBottom,
          child: const Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.navy),
        ),
      ) : null,
    );
  }

  Widget _buildMessages(ChatController? chat) {
    if (chat == null) {
      if (_resolving) return const _ChatLoadingSkeleton();
      return Center(child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.chat_bubble_outline_rounded,
              size: 45, color: AppColors.grey),
          const SizedBox(height: 14),
          Text(_openError ?? _tr('Unable to open conversation.'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.navy)),
          const SizedBox(height: 12),
          TextButton(onPressed: () {
            setState(() { _resolving = true; _openError = null; });
            _open();
          }, child: Text(_tr('Try again'))),
        ]),
      ));
    }

    // First visit without a disk snapshot: show message-bubble shimmer while
    // history syncs. Never replace a populated local history with a spinner.
    if (chat.messages.isEmpty && !chat.loaded) {
      return Stack(children: [
        const _ChatLoadingSkeleton(),
        if (chat.loadError != null)
          Positioned(bottom: 10, left: 0, right: 0,
            child: Center(child: TextButton.icon(
              onPressed: chat.refresh,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: Text(_tr('Retry loading messages')),
            ))),
      ]);
    }
    final messages = chat.messages;
    if (messages.isEmpty) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.mark_chat_unread_outlined, size: 46,
            color: AppColors.logoTurquoiseDark),
        const SizedBox(height: 15),
        Text(_tr('Start a conversation'), style: const TextStyle(
            color: AppColors.navy, fontWeight: FontWeight.w700)),
      ]));
    }
    return ListView.builder(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(15, 12, 15, 20),
      itemCount: messages.length + (chat.hasMore ? 1 : 0),
      itemBuilder: (ctx, index) {
        if (chat.hasMore && index == 0) {
          return Center(child: TextButton.icon(
            onPressed: chat.loadingOlder ? null : _loadPrevious,
            icon: chat.loadingOlder ? const SizedBox(width: 15, height: 15,
                child: CircularProgressIndicator(strokeWidth: 2)) :
                const Icon(Icons.history_rounded, size: 18),
            label: Text(_tr('Load earlier messages')),
          ));
        }
        final actual = index - (chat.hasMore ? 1 : 0);
        final message = messages[actual];
        final mine = message.senderId == widget.currentUserId;
        final id = int.tryParse(message.id) ?? 0;
        final receipt = chat.partnerReceipt;
        final isRead = mine && id > 0 && (receipt?.readId ?? 0) >= id;
        final delivered = mine && id > 0 && (receipt?.deliveredId ?? 0) >= id;
        final newDay = actual == 0 ||
            !DateUtils.isSameDay(
              DateTime.fromMillisecondsSinceEpoch(messages[actual - 1].sentAt),
              DateTime.fromMillisecondsSinceEpoch(message.sentAt),
            );
        return Column(children: [
          if (newDay) Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Text(DateFormat('MMM d, yyyy').format(
              DateTime.fromMillisecondsSinceEpoch(message.sentAt)),
              style: const TextStyle(color: AppColors.grey,
                  fontSize: 10, fontWeight: FontWeight.w700)),
          ),
          _MessageTile(
          message: message, mine: mine,
          isRead: isRead, delivered: delivered,
          onRetry: () => chat.retry(message.clientId ?? ''),
          onOpen: () => message.isContractEvent
              ? _openEventContract(message) : _openAttachment(message),
          resolveImage: () => chat.mediaLink(message),
          onActions: () => message.isContractEvent ? null :
              (message.isPending ? _draftActions(message) : _actions(message)),
        ),
        ]);
      },
    );
  }

  Widget _buildComposer() => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: AppColors.cardBorder.withOpacity(.8))),
    ),
    padding: const EdgeInsets.fromLTRB(12, 9, 12, 12),
    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      IconButton(onPressed: _uploading || _chat?.readyToSend != true ? null : _attach,
          icon: Icon(Icons.add_circle_outline_rounded,
              color: _uploading || _chat?.readyToSend != true
                  ? AppColors.grey : AppColors.logoTurquoiseDark)),
      Expanded(child: TextField(
        controller: _composer,
        focusNode: _focus,
        maxLines: 5, minLines: 1, maxLength: 4000,
        buildCounter: (BuildContext ctx, {
          required int currentLength, required bool isFocused,
          required int? maxLength,
        }) => null,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          hintText: _tr('Write a message...'),
          fillColor: AppColors.bg, filled: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
          border: OutlineInputBorder(borderSide: BorderSide.none,
              borderRadius: BorderRadius.circular(22)),
        ),
        onSubmitted: (_) => _send(),
      )),
      const SizedBox(width: 8),
      Material(color: _chat?.readyToSend == true
              ? AppColors.logoTurquoiseDark : AppColors.grey.withOpacity(.5),
          borderRadius: BorderRadius.circular(17),
          child: IconButton(onPressed: _chat?.readyToSend == true ? _send : null,
              icon: const Icon(Icons.send_rounded, color: Colors.white))),
    ]),
  );
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({required this.message, required this.mine,
    required this.isRead, required this.delivered,
    required this.onRetry, required this.onOpen, required this.onActions,
    required this.resolveImage});
  final ChatMessage message;
  final bool mine;
  final bool isRead;
  final bool delivered;
  final VoidCallback onRetry;
  final VoidCallback onOpen;
  final VoidCallback onActions;
  final Future<Uri> Function() resolveImage;

  @override
  Widget build(BuildContext context) {
    final textRtl = RegExp(r'[\u0600-\u06FF]').hasMatch(message.text);
    if (message.isContractEvent) {
      // Backend-authored events only. No client-side fabricated contract
      // lifecycle events or special Pusher event assumptions.
      return Center(child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 24),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFFE8EFF2),
            borderRadius: BorderRadius.circular(14),
          ),
          child: InkWell(
            onTap: message.event == null ? null : onOpen,
            borderRadius: BorderRadius.circular(14),
            child: Padding(padding: const EdgeInsets.all(10),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(message.event?.localized(message.text,
                    language: AppLanguage.locale.value.languageCode) ??
                    (message.text.isEmpty ? _tr('Contract update') : message.text),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, color: AppColors.navy))),
                if (message.event != null) ...[
                  const SizedBox(width: 5),
                  const Icon(Icons.open_in_new, size: 13,
                      color: AppColors.logoTurquoiseDark),
                ],
              ])),
          ),
        ),
      ));
    }
    final typeLabel = message.isFile
        ? (message.fileName.isEmpty ? 'File' : message.fileName) : '';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .80),
        child: GestureDetector(
          onLongPress: onActions,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 8),
            decoration: BoxDecoration(
              color: mine ? AppColors.logoTurquoiseDark : Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(mine ? 18 : 4),
                bottomRight: Radius.circular(mine ? 4 : 18),
              ),
              border: mine ? null : Border.all(color: AppColors.cardBorder),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (message.deleted)
                Text(_tr('This message was deleted'),
                    style: TextStyle(color: mine ? Colors.white70 : AppColors.grey,
                        fontStyle: FontStyle.italic, fontSize: 12))
              else ...[
                if (message.isImage)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _InlineChatPhoto(
                      key: ValueKey('image:${message.id}:${message.mediaUrl}'),
                      message: message,
                      resolve: resolveImage,
                    ),
                  ),
                if (typeLabel.isNotEmpty)
                  InkWell(onTap: message.isPending ? null : onOpen,
                    child: Padding(padding: const EdgeInsets.only(bottom: 7),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(message.isImage ? Icons.image_outlined : Icons.insert_drive_file_outlined,
                            color: mine ? Colors.white : AppColors.logoTurquoiseDark),
                        const SizedBox(width: 7),
                        Flexible(child: Text(typeLabel, maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: mine ? Colors.white : AppColors.navy,
                                decoration: TextDecoration.underline))),
                      ]))),
                if (message.text.isNotEmpty)
                  Directionality(textDirection: textRtl ? ui.TextDirection.rtl : ui.TextDirection.ltr,
                    child: Text(message.text,
                      style: TextStyle(color: mine ? Colors.white : AppColors.navy,
                          fontSize: 13.5, height: 1.45))),
              ],
              const SizedBox(height: 5),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Text(message.sentAt <= 0 ? '' : DateFormat('h:mm a').format(
                    DateTime.fromMillisecondsSinceEpoch(message.sentAt)),
                  style: TextStyle(fontSize: 9, color: mine ? Colors.white70 : AppColors.grey)),
                if (mine) ...[
                  const SizedBox(width: 7),
                  if (message.delivery == ChatDelivery.failed)
                    InkWell(onTap: onRetry,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.error_outline, color: Colors.amberAccent, size: 14),
                        const SizedBox(width: 4),
                        Text(_tr('Retry'), style: const TextStyle(
                            color: Colors.amberAccent, fontSize: 10)),
                      ]))
                  else Icon(message.delivery == ChatDelivery.sending ||
                      message.delivery == ChatDelivery.queued
                      ? Icons.schedule : isRead ? Icons.done_all_rounded :
                      delivered ? Icons.done_all_rounded : Icons.done_rounded,
                      size: 15, color: isRead ? Colors.lightBlueAccent : Colors.white70),
                ],
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A normal inline image preview, never tappable, dialog, or lightbox.
/// Pusher/REST may provide a short-lived mediaUrl; show that immediately and
/// request a fresh signed URL only when missing or rejected by the CDN.
class _InlineChatPhoto extends StatefulWidget {
  const _InlineChatPhoto({super.key, required this.message, required this.resolve});
  final ChatMessage message;
  final Future<Uri> Function() resolve;

  @override
  State<_InlineChatPhoto> createState() => _InlineChatPhotoState();
}

class _InlineChatPhotoState extends State<_InlineChatPhoto> {
  Uri? _url;
  bool _loading = false;
  bool _refreshed = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final candidate = Uri.tryParse(widget.message.mediaUrl);
    if (candidate != null && candidate.scheme == 'https' &&
        candidate.host.isNotEmpty) {
      _url = candidate;
    } else {
      _fetch();
    }
  }

  Future<void> _fetch() async {
    if (_loading || !widget.message.isServerMessage) {
      if (!widget.message.isServerMessage) setState(() => _failed = true);
      return;
    }
    setState(() { _loading = true; _failed = false; });
    try {
      final uri = await widget.resolve();
      if (!mounted) return;
      setState(() { _url = uri; _loading = false; });
    } catch (_) {
      if (!mounted) return;
      setState(() { _loading = false; _failed = true; });
    }
  }

  void _refreshExpiredUrl() {
    if (_refreshed || _loading) return;
    _refreshed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fetch();
    });
  }

  @override
  Widget build(BuildContext context) {
    const width = 240.0;
    const height = 178.0;
    final uri = _url;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: width, height: height,
        child: uri != null && !_loading
          ? Image.network(uri.toString(),
              width: width, height: height, fit: BoxFit.cover,
              errorBuilder: (context, error, stack) {
                _refreshExpiredUrl();
                return _photoFallback();
              })
          : _photoFallback(),
      ),
    );
  }

  Widget _photoFallback() => ColoredBox(
    color: const Color(0xFFE9F0F2),
    child: Center(child: _loading
      ? const CircularProgressIndicator(strokeWidth: 2)
      : TextButton.icon(
          onPressed: _fetch,
          icon: const Icon(Icons.image_not_supported_outlined),
          label: Text(_failed ? _tr('Retry image') : _tr('Load image')),
        )),
  );
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.name, this.url, {this.radius = 22});
  final String name;
  final String url;
  final double radius;
  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: radius, backgroundColor: AppColors.logoTurquoiseDark.withOpacity(.12),
    foregroundImage: url.startsWith('http') ? NetworkImage(url) : null,
    child: Text(name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
      style: const TextStyle(color: AppColors.logoTurquoiseDark,
          fontWeight: FontWeight.bold)),
  );
}

class _ChatLoadingSkeleton extends StatefulWidget {
  const _ChatLoadingSkeleton();
  @override
  State<_ChatLoadingSkeleton> createState() => _ChatLoadingSkeletonState();
}

class _ChatLoadingSkeletonState extends State<_ChatLoadingSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  @override
  void initState() {
    super.initState();
    _animation = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 1150))..repeat(reverse: true);
  }
  @override
  void dispose() { _animation.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _animation,
    builder: (_, __) => ListView.builder(
      padding: const EdgeInsets.all(18), itemCount: 7,
      itemBuilder: (_, index) => Align(
        alignment: index.isEven ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: index.isEven ? 210 : 175, height: index.isEven ? 64 : 82,
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            color: Color.lerp(AppColors.cardBorder, Colors.white, _animation.value),
            borderRadius: BorderRadius.circular(17),
          ),
        ),
      ),
    ),
  );
}
