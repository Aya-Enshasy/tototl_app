/// One server-wide quiet period shared by every REST call.
///
/// 429 from a reverse proxy is often a *window* limit, not a request whose
/// failure should be immediately retried. Two concurrent 429 responses within
/// a short burst are counted as one incident. The server's Retry-After is a
/// minimum, not permission for other screens to keep polling.
class ServerThrottle {
  ServerThrottle({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  DateTime? _until;
  DateTime? _lastIncident;
  int _incidents = 0;

  Duration get remaining {
    final until = _until;
    if (until == null) return Duration.zero;
    final duration = until.difference(_clock());
    return duration > Duration.zero ? duration : Duration.zero;
  }

  int get incidents => _incidents;

  /// Prevent a fresh burst the moment a throttled window expires. Normal
  /// traffic is paced lightly; recent 429s require deliberately slower sends.
  Duration get dispatchSpacing {
    final last = _lastIncident;
    if (last == null || _clock().difference(last) >= const Duration(minutes: 4)) {
      return const Duration(milliseconds: 280);
    }
    return _incidents >= 3
        ? const Duration(seconds: 3)
        : const Duration(milliseconds: 1600);
  }

  /// Register a 429 response; [serverDelay] is derived from Retry-After, if
  /// supplied. Never shorten an existing backoff when another 429 arrives.
  Duration onRateLimited({Duration? serverDelay}) {
    final now = _clock();
    final previous = _lastIncident;
    if (previous == null || now.difference(previous) > const Duration(minutes: 3)) {
      _incidents = 0;
    }
    // Requests already in flight may all fail together. That is one incident.
    if (previous == null || now.difference(previous) >= const Duration(seconds: 2)) {
      _incidents++;
      _lastIncident = now;
    }
    const schedule = <int>[15, 30, 45, 60, 90];
    final index = (_incidents - 1).clamp(0, schedule.length - 1).toInt();
    var quiet = Duration(seconds: schedule[index]);
    if (serverDelay != null && serverDelay > quiet) quiet = serverDelay;
    final proposed = now.add(quiet);
    if (_until == null || proposed.isAfter(_until!)) _until = proposed;
    return remaining;
  }
}
