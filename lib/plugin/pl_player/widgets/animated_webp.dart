import 'dart:io';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/utils/pixel_media_address.dart';
import 'package:flutter/services.dart';
import 'package:get/get_rx/get_rx.dart';

enum WebpQuality {
  compact('小体积', 58),
  standard('标准', 80),
  clear('高清', 93);

  const WebpQuality(this.label, this.percent);
  final String label;
  final int percent;
}

/// A native export owns its own temporary file until the save operation ends.
final class AnimatedWebp {
  static const _channel = MethodChannel('PiliPixel/webp');
  static const maxSeconds = 12;
  static AnimatedWebp? _active;

  final String _id = DateTime.now().microsecondsSinceEpoch.toString();
  final progress = 0.0.obs;
  bool _cancelled = false;

  Future<File?> export(
    Iterable<String> sources,
    double start,
    double end,
    WebpQuality quality,
  ) async {
    if (_active != null || _cancelled || !start.isFinite || !end.isFinite ||
        start < 0 || end <= start || end - start > maxSeconds) {
      return null;
    }
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final url = defaultMediaCandidates(sources, now).firstOrNull;
    if (url == null) return null;
    _active = this;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress' && !_cancelled && call.arguments['id'] == _id) {
        progress.value = (call.arguments['value'] as num).toDouble();
      }
    });
    try {
      final path = await _channel.invokeMethod<String>('export', {
        'id': _id,
        'url': url,
        'start': (start * 1000).round(),
        'end': (end * 1000).round(),
        'quality': quality.percent,
        'userAgent': BrowserUa.pc,
      });
      if (path == null) return null;
      final file = File(path);
      if (!_cancelled) return file;
      await file.delete();
      return null;
    } finally {
      _channel.setMethodCallHandler(null);
      _active = null;
    }
  }

  Future<void> cancel() async {
    if (_cancelled || !identical(_active, this)) return;
    _cancelled = true;
    try {
      await _channel.invokeMethod<void>('cancel', {'id': _id});
    } on PlatformException {
      // A late reply is discarded while the export is cancelled.
    } on MissingPluginException {
      // An engine detached during export already releases its worker.
    }
  }
}
