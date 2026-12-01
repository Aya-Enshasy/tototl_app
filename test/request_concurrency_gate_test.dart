import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/core/network/request_concurrency_gate.dart';

void main() {
  test('limits concurrent requests, preserves FIFO, and drains cleanly', () async {
    final gate = RequestConcurrencyGate(maxConcurrent: 2);
    final pending = List.generate(4, (_) => Completer<void>());
    final started = <int>[];
    final tasks = List.generate(4, (i) => gate.run(() async {
      started.add(i);
      await pending[i].future;
      return i;
    }));
    await Future<void>.delayed(Duration.zero);
    expect(started, [0, 1]);
    expect(gate.activeCount, 2);
    expect(gate.waitingCount, 2);
    pending[1].complete();
    await tasks[1];
    await Future<void>.delayed(Duration.zero);
    expect(started, [0, 1, 2]);
    pending[0].complete();
    await tasks[0];
    await Future<void>.delayed(Duration.zero);
    expect(started, [0, 1, 2, 3]);
    pending[2].complete();
    pending[3].complete();
    expect(await Future.wait(tasks), [0, 1, 2, 3]);
    expect(gate.activeCount, 0);
    expect(gate.waitingCount, 0);
  });

  test('contract payment waits behind active requests but bypasses queued background reads', () async {
    final gate = RequestConcurrencyGate(maxConcurrent: 1);
    final active = Completer<void>();
    final order = <String>[];
    final first = gate.run(() async {
      order.add('active background');
      await active.future;
    });
    final background = gate.run(() async {
      order.add('queued applicants');
    });
    final payment = gate.run(() async {
      order.add('contract payment');
    }, priority: RequestPriority.foreground);
    await Future<void>.delayed(Duration.zero);
    expect(order, ['active background']);
    expect(gate.waitingCount, 2);
    active.complete();
    await Future.wait([first, background, payment]);
    expect(order, ['active background', 'contract payment', 'queued applicants']);
    expect(gate.activeCount, 0);
  });

  test('foreground priority remains FIFO and does not starve normal reads', () async {
    final gate = RequestConcurrencyGate(maxConcurrent: 1);
    final active = Completer<void>();
    final order = <String>[];
    final first = gate.run(() async {
      await active.future;
    });
    final normal = gate.run(() async { order.add('normal'); });
    final foreground = List.generate(5, (i) => gate.run(() async {
      order.add('foreground $i');
    }, priority: RequestPriority.foreground));
    await Future<void>.delayed(Duration.zero);
    active.complete();
    await Future.wait([first, normal, ...foreground]);
    expect(order, [
      'foreground 0', 'foreground 1', 'foreground 2',
      'normal', 'foreground 3', 'foreground 4',
    ]);
  });

  test('error releases permit for queued requests', () async {
    final gate = RequestConcurrencyGate(maxConcurrent: 1);
    final first = Completer<void>();
    final failed = gate.run<void>(() async {
      await first.future;
      throw StateError('network error');
    });
    final next = gate.run<String>(() async => 'ok');
    first.complete();
    await expectLater(failed, throwsStateError);
    expect(await next, 'ok');
    expect(gate.activeCount, 0);
  });
}

