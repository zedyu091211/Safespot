import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/auth/password_reset_guard.dart';

void main() {
  test('reset cooldown expires and rounds remaining seconds up', () {
    var now = DateTime.utc(2026, 10, 21);
    final guard = PasswordResetGuard(now: () => now);
    expect(guard.waitSeconds, 0);
    guard.hold();
    expect(guard.waitSeconds, 60);
    now = now.add(const Duration(milliseconds: 59500));
    expect(guard.waitSeconds, 1);
    now = now.add(const Duration(milliseconds: 500));
    expect(guard.waitSeconds, 0);
    now = now.add(const Duration(days: 1));
    expect(guard.waitSeconds, 0);
  });

  test('quota errors can apply a longer cooldown', () {
    final guard = PasswordResetGuard(now: () => DateTime.utc(2026, 10, 21));
    guard.hold(const Duration(minutes: 5));
    expect(guard.waitSeconds, 300);
  });
}
