import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/core/network/server_throttle.dart';

void main() {
  test('simultaneous 429s share an incident and a common quiet period', () {
    var now = DateTime.utc(2026, 11, 30);
    final gate = ServerThrottle(clock: () => now);
    expect(gate.onRateLimited(), const Duration(seconds: 15));
    now = now.add(const Duration(milliseconds: 200));
    gate.onRateLimited();
    expect(gate.incidents, 1);
    expect(gate.remaining, greaterThanOrEqualTo(const Duration(seconds: 14)));
  });

  test('repeated throttles back off globally without shortening cooldown', () {
    var now = DateTime.utc(2026, 11, 30);
    final gate = ServerThrottle(clock: () => now);
    gate.onRateLimited();
    now = now.add(const Duration(seconds: 16));
    expect(gate.remaining, Duration.zero);
    expect(gate.onRateLimited(), const Duration(seconds: 30));
    now = now.add(const Duration(seconds: 31));
    expect(gate.onRateLimited(), const Duration(seconds: 45));
    now = now.add(const Duration(seconds: 46));
    expect(gate.onRateLimited(), const Duration(seconds: 60));
    expect(gate.incidents, 4);
  });

  test('Retry-After longer than local schedule is respected', () {
    final gate = ServerThrottle(clock: () => DateTime.utc(2026, 11, 30));
    expect(gate.onRateLimited(serverDelay: const Duration(seconds: 120)),
        const Duration(seconds: 120));
    gate.onRateLimited();
    expect(gate.remaining, const Duration(seconds: 120));
  });

  test('rate limited dispatch stays paced after the cooldown expires', () {
    var now = DateTime.utc(2026, 11, 30);
    final gate = ServerThrottle(clock: () => now);
    expect(gate.dispatchSpacing, const Duration(milliseconds: 280));
    gate.onRateLimited();
    now = now.add(const Duration(seconds: 17));
    expect(gate.remaining, Duration.zero);
    expect(gate.dispatchSpacing, const Duration(milliseconds: 1600));
    gate.onRateLimited();
    now = now.add(const Duration(seconds: 31));
    gate.onRateLimited();
    expect(gate.dispatchSpacing, const Duration(seconds: 3));
    now = now.add(const Duration(minutes: 4));
    expect(gate.dispatchSpacing, const Duration(milliseconds: 280));
  });

  test('an old incident resets progressive penalty', () {
    var now = DateTime.utc(2026, 11, 30);
    final gate = ServerThrottle(clock: () => now);
    gate.onRateLimited();
    now = now.add(const Duration(minutes: 4));
    expect(gate.onRateLimited(), const Duration(seconds: 15));
    expect(gate.incidents, 1);
  });
}
