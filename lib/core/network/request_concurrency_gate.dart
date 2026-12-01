import 'dart:async';
import 'dart:collection';

/// The payment flow should not sit behind background dashboard pagination.
/// Both queues remain FIFO within their class, and normal traffic gets a
/// turn after a bounded burst of foreground requests to avoid starvation.
enum RequestPriority { normal, foreground }

/// Limits actual concurrent HTTP requests, while allowing financial/contract
/// work to move ahead of background reads that have not started yet.
/// Permits are always released, including when the operation throws.
class RequestConcurrencyGate {
  RequestConcurrencyGate({this.maxConcurrent = 3})
      : assert(maxConcurrent > 0);

  final int maxConcurrent;
  final Queue<Completer<void>> _foreground = Queue<Completer<void>>();
  final Queue<Completer<void>> _normal = Queue<Completer<void>>();
  int _active = 0;
  int _foregroundServed = 0;

  int get activeCount => _active;
  int get waitingCount => _foreground.length + _normal.length;
  int get waitingForegroundCount => _foreground.length;

  Future<T> run<T>(Future<T> Function() action, {
    RequestPriority priority = RequestPriority.normal,
  }) async {
    // Do not jump the queue if earlier waiters have already lined up.
    if (_active < maxConcurrent && waitingCount == 0) {
      _active++;
    } else {
      final turn = Completer<void>();
      if (priority == RequestPriority.foreground) {
        _foreground.addLast(turn);
      } else {
        _normal.addLast(turn);
      }
      await turn.future;
      // The completed request transfers its permit to this waiter.
    }
    try {
      return await action();
    } finally {
      if (waitingCount == 0) {
        _active--;
        _foregroundServed = 0;
      } else if (_foreground.isNotEmpty &&
          (_normal.isEmpty || _foregroundServed < 3)) {
        _foregroundServed++;
        _foreground.removeFirst().complete();
      } else {
        _foregroundServed = 0;
        _normal.removeFirst().complete();
      }
    }
  }
}
