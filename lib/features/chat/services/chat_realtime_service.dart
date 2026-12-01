import 'dart:async';
import 'dart:convert';

import 'package:pusher_channels_flutter/pusher_channels_flutter.dart';

import 'chat_api_service.dart';

/// Only a public Pusher key and cluster belong in the mobile binary.
/// Server-generated private-channel signatures come from Sanctum auth.
class ChatPusherConfig {
  static const String appKey = '487a6f74fe57fd43a70d';
  static const String cluster = 'mt1';
}

class ChatRealtimeEvent {
  const ChatRealtimeEvent(this.channel, this.kind, this.data);
  final String channel;
  final String kind;
  final Map<String, dynamic> data;
}

abstract class ChatRealtimeSource {
  Stream<ChatRealtimeEvent> get events;
  Future<void> watch(String channel);
  void unwatch(String channel);
}

class ChatRealtimeService implements ChatRealtimeSource {
  ChatRealtimeService._();
  static final ChatRealtimeService instance = ChatRealtimeService._();

  final PusherChannelsFlutter _pusher = PusherChannelsFlutter.getInstance();
  final ChatApiService _api = ChatApiService();
  final StreamController<ChatRealtimeEvent> _events =
      StreamController<ChatRealtimeEvent>.broadcast();
  final Map<String, int> _activeChannels = {};
  final Map<String, Future<void>> _subscriptions = {};
  final Set<String> _subscribed = {};
  bool _initialized = false;
  Future<void>? _initializing;
  bool _hasConnected = false;

  Stream<ChatRealtimeEvent> get events => _events.stream;

  static String? privateChannel(String raw) {
    final value = raw.trim();
    if (RegExp(r'^messages\.\d+\.\d+$').hasMatch(value)) {
      return 'private-$value';
    }
    if (RegExp(r'^private-messages\.\d+\.\d+$').hasMatch(value)) {
      return value;
    }
    return null;
  }

  Future<void> _initialize() {
    if (_initialized) return Future<void>.value();
    if (_initializing != null) return _initializing!;
    final work = _pusher.init(
      apiKey: ChatPusherConfig.appKey,
      cluster: ChatPusherConfig.cluster,
      useTLS: true,
      onAuthorizer: (String channelName, String socketId, dynamic options) async {
        return _api.authorizeChannel(socketId, channelName);
      },
      onEvent: (PusherEvent event) {
        if (!_activeChannels.containsKey(event.channelName)) return;
        final type = event.eventName.startsWith('.')
            ? event.eventName.substring(1) : event.eventName;
        if (type != 'message.created' && type != 'message.deleted' &&
            type != 'conversation.receipt.updated') return;
        try {
          final raw = event.data;
          final decoded = raw is String ? jsonDecode(raw) : raw;
          if (decoded is Map) {
            _events.add(ChatRealtimeEvent(event.channelName, type,
                Map<String, dynamic>.from(decoded)));
          }
        } catch (_) {
          _emitResync(event.channelName);
        }
      },
      onConnectionStateChange: (dynamic state, dynamic previous) {
        if ('$state'.toUpperCase() == 'CONNECTED') {
          if (_hasConnected) {
            for (final channel in _activeChannels.keys) {
              _emitResync(channel);
            }
          }
          _hasConnected = true;
        }
      },
      onSubscriptionSucceeded: (String channel, dynamic data) {
        _emitResync(channel);
      },
      onSubscriptionError: (String message, dynamic error) {
        // REST history remains available even if Pusher authorization fails.
        for (final channel in _activeChannels.keys) {
          _emitResync(channel);
        }
      },
    ).then((_) { _initialized = true; });
    _initializing = work;
    return work.whenComplete(() => _initializing = null);
  }

  void _emitResync(String channel) {
    if (!_events.isClosed) {
      _events.add(ChatRealtimeEvent(channel, 'resync', const {}));
    }
  }

  /// Reference-count channel listeners: inbox and an open chat can share one
  /// authenticated subscription without re-registering it on every build.
  Future<void> watch(String rawChannel) async {
    final channel = privateChannel(rawChannel);
    if (channel == null) throw ArgumentError.value(rawChannel, 'realtime channel');
    _activeChannels[channel] = (_activeChannels[channel] ?? 0) + 1;
    try {
      await _initialize();
      if (_subscribed.contains(channel)) {
        // A route reopening after network loss may need a fresh connect.
        await _pusher.connect();
        return;
      }
      final running = _subscriptions[channel];
      if (running != null) {
        await running;
      } else {
        final task = _pusher.subscribe(channelName: channel).then((_) async {
          _subscribed.add(channel);
          await _pusher.connect();
        });
        _subscriptions[channel] = task;
        try {
          await task;
        } finally {
          _subscriptions.remove(channel);
        }
      }
    } catch (_) {
      unwatch(channel);
      rethrow;
    }
  }

  void unwatch(String rawChannel) {
    final channel = privateChannel(rawChannel);
    if (channel == null) return;
    final count = _activeChannels[channel] ?? 0;
    if (count <= 1) {
      _activeChannels.remove(channel);
      // Allow any outstanding subscription to finish before unsubscribing.
      final pending = _subscriptions[channel];
      Future<void>(() async {
        try { await pending; } catch (_) { /* subscribe already failed */ }
        if (!_activeChannels.containsKey(channel)) {
          try {
            await _pusher.unsubscribe(channelName: channel);

          } catch (_) { /* offline */ }
          _subscribed.remove(channel);
          if (_activeChannels.isEmpty) {
            try { await _pusher.disconnect(); } catch (_) { /* offline */ }
            // Another widget may have attached while disconnect was in flight.
            if (_activeChannels.isNotEmpty) {
              try { await _pusher.connect(); } catch (_) { /* offline */ }
            }
          }
        }
      });
    } else {
      _activeChannels[channel] = count - 1;
    }
  }
}
