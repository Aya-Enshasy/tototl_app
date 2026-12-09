import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../../core/localization/app_language.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/user_session_storage.dart';
import '../../../core/theme/app_colors.dart';
import '../models/chat_conversation.dart';
import '../services/chat_api_service.dart';
import '../services/chat_local_cache.dart';
import '../services/chat_realtime_service.dart';
import 'chat_screen.dart';

String _tr(String text) => AppLanguage.text(text);

class ChatInboxScreen extends StatefulWidget {
  const ChatInboxScreen({super.key, this.defaultRecipientId,
    this.defaultRecipientName, this.initialConversationId});
  /// FCM message_received.related_id is the shared conversation ID.
  final int? initialConversationId;
  @Deprecated('The inbox is resolved by authenticated server conversations.')
  final String? defaultRecipientId;
  @Deprecated('The inbox is resolved by authenticated server conversations.')
  final String? defaultRecipientName;

  @override
  State<ChatInboxScreen> createState() => _ChatInboxScreenState();
}

class _ChatInboxScreenState extends State<ChatInboxScreen>
    with WidgetsBindingObserver {
  final TextEditingController _search = TextEditingController();
  final ChatApiService _api = ChatApiService();
  final ChatRealtimeService _realtime = ChatRealtimeService.instance;
  final Set<String> _watched = {};
  StreamSubscription<ChatRealtimeEvent>? _realtimeEvents;
  Timer? _poll;
  Timer? _debounce;
  Timer? _transientRetry;
  bool _localHydrated = false;
  DateTime? _lastServerSync;
  DateTime? _lastAttempt;
  // Keep empty successful inbox distinct from a first-ever offline startup.
  bool _hasAuthoritativeList = false;

  String? _userId;
  String _userName = 'User';
  String _userPhoto = '';
  bool _loading = true;
  String _query = '';
  String? _error;
  List<ChatConversation> _chats = [];
  Future<void>? _inFlight;
  bool _initialFetchScheduled = false;
  bool _openedInitial = false;

  void _openRequestedConversation(List<ChatConversation> list) {
    final id = widget.initialConversationId;
    if (_openedInitial || id == null || id <= 0 || !mounted) return;
    for (final chat in list) {
      if (chat.id == id.toString() && chat.contractId > 0) {
        _openedInitial = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_openConversation(chat));
        });
        break;
      }
    }
  }
  static const _inboxMaxAge = Duration(minutes: 3);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (kDebugMode) debugPrint('[TOTOTL][CHAT_V13][LOCAL_FIRST_INBOX]');
    ChatLocalCache.instance.inboxRevision.addListener(_hydrateRevisedInbox);
    _realtimeEvents = _realtime.events.listen((event) {
      if (!_watched.contains(event.channel)) return;
      if (event.kind == 'message.created') {
        final raw = event.data['message'];
        if (raw is Map) {
          final item = _chats.where((c) =>
              ChatRealtimeService.privateChannel(c.realtimeChannel) == event.channel);
          if (item.isNotEmpty) {
            unawaited(ChatLocalCache.instance.noteMessage(_userId ?? '',
              item.first.contractId, ChatMessage.fromApi(
                Map<String, dynamic>.from(raw))));
          }
        }
        return;
      }
      // Reconnect: reconcile only when the cached index has become stale.
      if (event.kind == 'resync') {
        _debounce?.cancel();
        _debounce = Timer(const Duration(seconds: 4), _syncIfDue);
      }
    });
    _initialize();
    // Pusher updates previews instantly. REST is a safety-net every few
    // minutes, not a precondition for opening or returning to the inbox.
    _poll = Timer.periodic(const Duration(minutes: 5), (_) {
      if (_isInboxVisible && ApiClient().rateLimitRemaining == Duration.zero) {
        unawaited(_syncIfDue());
      }
    });
  }

  Future<void> _initialize() async {
    // Hydrate the encrypted index BEFORE scheduling a network call or
    // declaring the screen empty. A rebuild while loading local data must
    // never queue a second GET ahead of the disk read.
    final id = (await UserSessionStorage.getUserId())?.toString();
    if (id == null || id.isEmpty) {
      if (mounted) setState(() {
        _loading = false;
        _error = _tr('Please sign in to use messages.');
        _localHydrated = true;
      });
      return;
    }
    final persisted = await ChatLocalCache.instance.loadInbox(id);
    final cached = ChatApiService.cachedConversations(id);
    final local = persisted.isNotEmpty ? persisted : cached;
    final name = await UserSessionStorage.getName();
    final photo = await UserSessionStorage.getProfilePhotoUrl();
    if (!mounted) return;
    setState(() {
      _userId = id;
      _userName = (name?.trim().isNotEmpty ?? false) ? name!.trim() : 'User';
      _userPhoto = photo?.trim() ?? '';
      _chats = local;
      _lastServerSync = ChatLocalCache.instance.inboxSyncedAt(id);
      _localHydrated = true;
      _loading = local.isEmpty;
    });
    if (local.isNotEmpty) {
      _watchRecentConversations(local);
      _openRequestedConversation(local);
      if (kDebugMode) debugPrint('[TOTOTL][CHAT_V13][INBOX_FROM_DISK] '
          'conversations=${local.length}');
    }
    if (_isInboxVisible) {
      _initialFetchScheduled = true;
      // A tapped push may target a newly created conversation missing from
      // the last three-minute snapshot; reconcile once even if index is fresh.
      if (widget.initialConversationId != null && !_openedInitial) {
        unawaited(_refresh(force: true));
      } else {
        unawaited(_syncIfDue());
      }
    }
  }

  void _hydrateRevisedInbox() {
    final user = _userId;
    if (!mounted || user == null || !_localHydrated) return;
    unawaited(() async {
      final result = await ChatLocalCache.instance.loadInbox(user);
      if (!mounted || _userId != user) return;
      setState(() {
        _chats = result;
        _loading = false;
      });
      _watchRecentConversations(result);
    }());
  }

  Future<void> _syncIfDue() {
    if (!_isInboxVisible || !_localHydrated) return Future<void>.value();
    final last = _lastServerSync;
    final attempt = _lastAttempt;
    final now = DateTime.now();
    if (last != null && now.difference(last) < _inboxMaxAge) {
      return Future<void>.value();
    }
    // Prevent screen navigation, resumed lifecycle and Pusher from creating
    // overlapping/rapid GETs when a slow API is already rate-limited.
    if (attempt != null && now.difference(attempt) <
        const Duration(seconds: 80)) return Future<void>.value();
    if (ApiClient().rateLimitRemaining > Duration.zero) {
      return Future<void>.value();
    }
    return _refresh();
  }

  bool get _isInboxVisible {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!mounted || !TickerMode.of(context) ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      return false;
    }
    return ModalRoute.of(context)?.isCurrent != false;
  }

  Future<void> _refresh({bool force = false}) {
    if (_inFlight != null) return _inFlight!;
    if (!force && !_localHydrated) return Future<void>.value();
    final work = _fetch();
    _inFlight = work;
    return work.whenComplete(() { _inFlight = null; });
  }

  Future<void> _fetch() async {
    if (_userId == null) return;
    _lastAttempt = DateTime.now();
    try {
      final list = await _api.conversations(_userId!);
      if (!mounted) return;
      setState(() {
        _chats = list;
        _loading = false;
        _error = null;
        _hasAuthoritativeList = true;
        _lastServerSync = DateTime.now();
      });
      _transientRetry?.cancel();
      _watchRecentConversations(list);
      _openRequestedConversation(list);
    } catch (error) {
      if (!mounted) return;
      // Neither a 30s timeout nor 503/429 is an empty inbox. Retain local
      // conversations and never replace the entire screen with error text.
      setState(() {
        _loading = _chats.isEmpty && !_hasAuthoritativeList;
        _error = null;
      });
      // One quiet, bounded retry for first-ever no-cache startup. Returning
      // to the tab repeatedly cannot start a GET storm.
      _transientRetry?.cancel();
      final quiet = ApiClient().rateLimitRemaining;
      final delay = quiet > const Duration(seconds: 90)
          ? quiet : const Duration(seconds: 90);
      _transientRetry = Timer(delay, () {
        if (_isInboxVisible) unawaited(_syncIfDue());
      });
      if (kDebugMode) debugPrint('[TOTOTL][CHAT_V13][INBOX_OFFLINE] '
          'cached=${_chats.length} type=${error.runtimeType}');
    }
  }

  void _watchRecentConversations(List<ChatConversation> conversations) {
    // Eight concurrent private subscriptions are a deliberate upper bound:
    // other conversations refresh on resume, scroll-in/open and 60s polling.
    final required = conversations
        .take(8)
        .map((c) => ChatRealtimeService.privateChannel(c.realtimeChannel))
        .whereType<String>()
        .toSet();
    for (final channel in _watched.toList()) {
      if (!required.contains(channel)) {
        _realtime.unwatch(channel);
        _watched.remove(channel);
      }
    }
    for (final channel in required) {
      if (_watched.add(channel)) {
        _realtime.watch(channel).catchError((Object _) {
          _watched.remove(channel);
        });
      }
    }
  }

  Future<void> _openConversation(ChatConversation conversation) async {
    if (_userId == null || conversation.contractId <= 0) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChatScreen(
      currentUserId: _userId!, currentUserName: _userName,
      currentUserPhotoUrl: _userPhoto,
      partnerId: conversation.partnerId,
      partnerName: conversation.partnerName,
      partnerPhotoUrl: conversation.partnerPhotoUrl,
      contractId: conversation.contractId,
      realtimeChannel: conversation.realtimeChannel,
    )));
    // The open conversation updates the local inbox preview on POST/Pusher.
    // Don't force a full conversations GET on every back navigation.
    if (mounted) unawaited(_syncIfDue());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isInboxVisible) {
      unawaited(_syncIfDue());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _debounce?.cancel();
    _transientRetry?.cancel();
    _realtimeEvents?.cancel();
    ChatLocalCache.instance.inboxRevision.removeListener(_hydrateRevisedInbox);
    for (final channel in _watched) { _realtime.unwatch(channel); }
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A kept-alive shell can construct this tab without showing it. Never
    // start a conversations request from a hidden tab, but hydrate promptly
    // when its ticker/route becomes active.
    if (!_initialFetchScheduled && _localHydrated && _userId != null &&
        _isInboxVisible) {
      _initialFetchScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_isInboxVisible) unawaited(_syncIfDue());
      });
    }
    final visible = _query.isEmpty ? _chats : _chats.where((c) =>
      c.partnerName.toLowerCase().contains(_query) ||
      c.lastMessage.toLowerCase().contains(_query)).toList();
    // A ListTile's ink needs an ancestor Material; ColoredBox is not one.
    return Material(
      color: AppColors.bg,
      child: SafeArea(child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 11),
          child: Row(children: [
            Expanded(child: Text(_tr('Messages'), style: const TextStyle(
              fontSize: 20, color: AppColors.navy, fontWeight: FontWeight.w900))),
            IconButton(onPressed: () => _refresh(force: true),
              tooltip: _tr('Refresh'),
              icon: const Icon(Icons.refresh_rounded, color: AppColors.logoTurquoiseDark)),
          ])),
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            controller: _search,
            onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
            decoration: InputDecoration(
              hintText: _tr('Search conversations'),
              prefixIcon: const Icon(Icons.search_rounded, color: AppColors.grey),
              filled: true, fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none),
            ),
          )),
        Expanded(child: (_loading && _chats.isEmpty && !_hasAuthoritativeList)
          ? const _InboxSkeleton()
            : _error != null && _chats.isEmpty
              ? Center(child: Text(_error!,
                  style: const TextStyle(color: AppColors.navy)))
            : RefreshIndicator(
              color: AppColors.logoTurquoiseDark,
              onRefresh: () => _refresh(force: true),
              child: visible.isEmpty ? ListView(children: [
                const SizedBox(height: 110),
                const Icon(Icons.chat_bubble_outline_rounded, size: 55,
                    color: AppColors.logoTurquoiseDark),
                const SizedBox(height: 14),
                Center(child: Text(_query.isEmpty ? _tr('No conversations yet')
                    : _tr('No conversations found'),
                    style: const TextStyle(color: AppColors.grey))),
              ]) : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 100),
                itemCount: visible.length,
                separatorBuilder: (_, __) => const Divider(
                    height: 1, indent: 62, color: AppColors.cardBorder),
                itemBuilder: (ctx, index) {
                  final conversation = visible[index];
                  final lastTime = conversation.lastMessageAt;
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
                    onTap: () => _openConversation(conversation),
                    leading: CircleAvatar(radius: 25,
                      backgroundColor: AppColors.logoTurquoiseDark.withOpacity(.12),
                      foregroundImage: conversation.partnerPhotoUrl.startsWith('http')
                          ? NetworkImage(conversation.partnerPhotoUrl) : null,
                      child: Text(conversation.partnerName.isEmpty ? '?' :
                          conversation.partnerName[0].toUpperCase(),
                          style: const TextStyle(color: AppColors.logoTurquoiseDark,
                              fontWeight: FontWeight.w800))),
                    title: Row(children: [
                      Expanded(child: Text(conversation.partnerName,
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800,
                            color: AppColors.navy, fontSize: 14))),
                      if (lastTime > 0) Text(
                        DateFormat('h:mm a').format(DateTime.fromMillisecondsSinceEpoch(lastTime)),
                        style: const TextStyle(color: AppColors.grey, fontSize: 10)),
                    ]),
                    subtitle: Row(children: [
                      Expanded(child: Text(conversation.lastMessage.isEmpty
                        ? _tr('Start a conversation') :
                        (conversation.lastMessageEvent?.localized(
                          conversation.lastMessage,
                          language: AppLanguage.locale.value.languageCode) ??
                        conversation.lastMessage),
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.grey, fontSize: 11))),
                      if (conversation.unreadCount > 0) Container(
                        margin: const EdgeInsets.only(left: 8),
                        constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        decoration: const BoxDecoration(
                          color: AppColors.logoTurquoiseDark, shape: BoxShape.circle),
                        child: Text(conversation.unreadCount > 99 ? '99+' : '${conversation.unreadCount}',
                          style: const TextStyle(color: Colors.white,
                              fontSize: 10, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  );
                },
              ),
            )),
      ])),
    );
  }
}

class _InboxSkeleton extends StatefulWidget {
  const _InboxSkeleton();
  @override
  State<_InboxSkeleton> createState() => _InboxSkeletonState();
}
class _InboxSkeletonState extends State<_InboxSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  @override
  void initState() {
    super.initState();
    _animation = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 1050))..repeat(reverse: true);
  }
  @override
  void dispose() { _animation.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _animation,
    builder: (_, __) => ListView.builder(
      itemCount: 7,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemBuilder: (_, index) => Container(
        margin: const EdgeInsets.symmetric(vertical: 7), height: 65,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14),
          color: Color.lerp(AppColors.cardBorder, Colors.white, _animation.value)),
      ),
    ),
  );
}
