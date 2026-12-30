import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/build_config.dart';
import 'package:flutter/services.dart';

enum PixelImageAction { save, copy, share }

/// The image cache owns the file. Only its local path crosses the platform
/// channel. Android publishes a copy and never borrows the source for a URI.
final class PixelImages {
  PixelImages(this._load, {this.loadTimeout = const Duration(seconds: 30)});

  static bool get enabled => BuildConfig.isPixel10 && Platform.isAndroid;
  static const _channel = MethodChannel('PiliNara');
  final Future<File> Function(String) _load;
  final Duration loadTimeout;

  Future<bool> send(PixelImageAction action, String url) async =>
      await _send(action, url) == true;

  // A timeout stops this worker. The cache owns the underlying download and
  // may still finish later. Never time out a MediaStore commit already in flight.
  Future<bool?> _send(PixelImageAction action, String url) async {
    try {
      final file = await _load(url).timeout(loadTimeout);
      return await _channel.invokeMethod<bool>('pixelImage', {
        'action': action.name,
        'path': file.path,
      }) == true;
    } on TimeoutException {
      return null;
    } catch (_) {
      // A cache miss, disconnected host or failed save affects just this item.
      return false;
    }
  }

  Future<int> save(List<String> urls) async {
    var next = 0, saved = 0;
    // Keep at most two downloads outstanding. MediaStore writes are serial.
    Future<void> consume() async {
      while (next < urls.length) {
        final accepted = await _send(PixelImageAction.save, urls[next++]);
        if (accepted == null) return;
        if (accepted) saved++;
      }
    }

    await Future.wait([consume(), if (urls.length > 1) consume()]);
    return saved;
  }
}
