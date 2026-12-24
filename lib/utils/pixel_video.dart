/// Common limits for DASH, single-file playback, live streams and the decoder.
abstract final class PixelVideo {
  static const vod = {116, 112, 80, 74, 64, 32, 16, 6};
  static const live = {400, 250, 150, 80};
  static const codecs = ['avc1', 'hev1', 'hvc1', 'av01'];
  static final _unsupported = RegExp(
    r'hdr|dolby|杜比|dvh[1e]|dvhe|dva1|dvav|dovi|hlg|arib.std.b67|smpte.?2084|\bpq\b|\b[248]k\b|[248]k原画|2160p|1440p',
    caseSensitive: false,
  );

  static bool sdr(Object? value) =>
      !_unsupported.hasMatch(value?.toString() ?? '');

  static bool fits({Object? width, Object? height, Object? fps}) {
    final w = int.tryParse(width.toString()) ?? 0;
    final h = int.tryParse(height.toString()) ?? 0;
    if (w > 1920 || h > 1920 || (w > 1080 && h > 1080)) return false;
    if (fps == null || fps == '' || fps == 'N/A') return true;
    final parts = fps.toString().split('/');
    if (parts.length > 2) return false;
    final n = double.tryParse(parts.first);
    final d = parts.length == 1 ? 1.0 : double.tryParse(parts.last);
    return n != null &&
        n.isFinite &&
        n >= 0 &&
        d != null &&
        d.isFinite &&
        d > 0 &&
        // Allow minor container/VFR rounding only; higher quality tiers remain blocked.
        n / d <= 60.5;
  }

  static bool allowed(Map item, {bool isLive = false, bool file = false}) {
    final code =
        item[isLive
            ? 'current_qn'
            : file
            ? 'quality'
            : 'id'];
    if (!(isLive ? live : vod).contains(code)) return false;
    final codec =
        item[isLive ? 'codec_name' : 'codecs']?.toString().toLowerCase() ?? '';
    if (!isLive && !file && !codecs.any(codec.startsWith)) return false;
    final transfer =
        item['color_transfer'] ??
        item['transfer_characteristics'] ??
        item['transfer'];
    if (transfer == 16 ||
        transfer == 18 ||
        transfer == '16' ||
        transfer == '18')
      return false;
    for (final flag in [item['is_hdr'], item['hdr'], item['is_dolby']]) {
      if (flag == true || flag == 1 || flag == '1' || !sdr(flag)) return false;
    }
    return [
          codec,
          transfer,
          item['format'],
          item['dynamic_range'],
          item['hdr_type'],
          item['video_range'],
        ].every(sdr) &&
        fits(
          width: item['width'],
          height: item['height'],
          fps: item['frameRate'] ?? item['frame_rate'] ?? item['fps'],
        );
  }
}
