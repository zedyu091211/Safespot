/// Session-only UX throttle. Firebase must still enforce server-side quotas.
class PasswordResetGuard {
  PasswordResetGuard({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  DateTime? _retryAfter;

  int get waitSeconds {
    final milliseconds = _retryAfter?.difference(_now()).inMilliseconds ?? 0;
    return milliseconds > 0 ? (milliseconds / 1000).ceil() : 0;
  }

  void hold([Duration duration = const Duration(minutes: 1)]) {
    _retryAfter = _now().add(duration);
  }
}
