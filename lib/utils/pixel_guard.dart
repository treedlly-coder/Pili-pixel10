/// Scrub URLs and credential-bearing messages before serializing diagnostic data.
final _sensitive = RegExp(
  r'dedeuserid|buvid|x-bili-metadata-bin|access[_-]?key|api[_-]?key|sessdata|csrf|bili_jct|cookie|authorization|bearer|password|refresh[_-]?token|access[_-]?token',
  caseSensitive: false,
);
final _url = RegExp(r'https?://\S+', caseSensitive: false);

Object? redactLog(Object? value) {
  if (value is Map) {
    return {for (final e in value.entries)
      if (!_sensitive.hasMatch(e.key.toString())) e.key.toString(): redactLog(e.value)};
  }
  if (value is List) return value.map(redactLog).toList();
  if (value is! String) return value;
  if (_sensitive.hasMatch(value)) return '[redacted]';
  return value.replaceAll(_url, '[url]');
}

bool canRetrySource({required bool sameSource, required bool foreground,
    required bool stalled}) => sameSource && foreground && stalled;

bool replaceFeed({required bool snapshot, required bool invalidated,
    required bool hasItems}) => snapshot || invalidated || !hasItems;

final _coverExtension = RegExp(r'\.(jpe?g|png|webp)$', caseSensitive: false);
final _coverQuality = RegExp(r'@(\d{1,3}q\.webp)$');

/// Only transform bare Bilibili CDN covers. Never rewrite signed links, GIFs
/// or upstream transformations. Keep the original aspect ratio.
String pixelCoverUrl(String source, String fallback, int height) {
  final uri = Uri.tryParse(source);
  if (height <= 0 || uri == null || (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.hasPort || uri.authority.contains('@') ||
      !uri.host.endsWith('.hdslb.com') || uri.hasQuery || uri.hasFragment ||
      uri.userInfo.isNotEmpty || uri.path.contains('@') ||
      !_coverExtension.hasMatch(uri.path)) {
    return fallback;
  }
  final quality = _coverQuality.firstMatch(fallback);
  if (quality == null) return fallback;
  final secure = uri.scheme == 'http' ? uri.replace(scheme: 'https').toString() : source;
  return '$secure@' '${height}h_' '${quality[1]}';
}
