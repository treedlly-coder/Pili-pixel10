import 'dart:io';

import 'package:PiliPlus/build_config.dart';
import 'package:flutter/services.dart';

enum PixelImageAction { save, copy, share }

/// The image cache owns the file. Only its local path crosses the platform
/// channel. Android publishes a copy and never borrows the source for a URI.
final class PixelImages {
  PixelImages(this._load);

  static bool get enabled => BuildConfig.isPixel10 && Platform.isAndroid;
  static const _channel = MethodChannel('PiliNara');
  final Future<File> Function(String) _load;

  Future<bool> send(PixelImageAction action, String url) async {
    try {
      final file = await _load(url);
      return await _channel.invokeMethod<bool>('pixelImage', {
        'action': action.name,
        'path': file.path,
      }) == true;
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
        if (await send(PixelImageAction.save, urls[next++])) saved++;
      }
    }

    await Future.wait([consume(), if (urls.length > 1) consume()]);
    return saved;
  }
}
