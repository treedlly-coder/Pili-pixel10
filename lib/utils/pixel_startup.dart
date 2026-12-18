import 'dart:async';

/// Optional platform services must not hold the Android launch screen open.
/// Never retry a timed-out service: its original future can still finish.
abstract final class PixelStartup {
  static Future<T?> optional<T>(
    Future<T> Function() start, {
    required Duration budget,
  }) async {
    try {
      return await start().timeout(budget);
    } catch (_) {
      return null;
    }
  }
}
