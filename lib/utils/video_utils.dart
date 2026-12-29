import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart'
    show AudioItem, VideoItem, FormatItem;
import 'package:PiliPlus/models_new/live/live_room_play_info/codec.dart';
import 'package:PiliPlus/utils/cdn_node_store.dart';
import 'package:PiliPlus/utils/extension/iterable_ext.dart';
import 'package:PiliPlus/utils/pixel_media_address.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

abstract final class VideoUtils {
  static CDNService cdnService = Pref.defaultCDNService;
  static String? customCDNUrl = Pref.customCDNUrl;
  static String? liveCdnUrl = Pref.liveCdnUrl;
  static bool disableAudioCDN = Pref.disableAudioCDN;

  static const _mediaHostSuffixes = [
    '.bilivideo.com',
    '.bilivideo.cn',
    '.acgvideo.com',
    '.edge.mountaintoys.cn',
  ];

  // host 首段为 API/上报类前缀的域名不参与自定义节点替换
  static final _blockedHostPrefix = RegExp(r'^(?:bvc|data|pbp|api)\w*\.');

  static bool _isReplaceableMediaHost(String host) {
    final lower = host.toLowerCase();
    if (_blockedHostPrefix.hasMatch(lower)) {
      return false;
    }
    return lower == 'edge.mountaintoys.cn' ||
        _mediaHostSuffixes.any(lower.endsWith);
  }

  /// 完整 URL 提取 host；纯 host 不得含路径/查询/锚点；空白视为 null
  static String? normalizeCustomCDNHost(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null) {
      return null;
    }
    if (uri.hasScheme) {
      return uri.host.isEmpty ? null : uri.host;
    }
    if (trimmed.contains('/') ||
        trimmed.contains('?') ||
        trimmed.contains('#') ||
        trimmed.contains(' ')) {
      return null;
    }
    return trimmed;
  }

  /// 当前生效 CDN 的展示文本：自定义节点优先反查节点表标注地区运营商
  static String effectiveCdnDesc() {
    final host = customCDNUrl;
    if (host == null) {
      return cdnService.desc;
    }
    return CdnNodeStore.labelOf(host) ?? '自定义：$host';
  }

  /// [customHost] 显式指定自定义节点（节点测速用）；未传时按 [applyCustomCDN]
  /// 决定是否采用全局自定义节点。全局自定义生效时完全旁路枚举语义。
  static String getCdnUrl(
    Iterable<String> urls, {
    CDNService? defaultCDNService,
    String? customHost,
    bool applyCustomCDN = true,
    bool isAudio = false,
  }) {
    final service = defaultCDNService ?? cdnService;
    final fixedAudio = isAudio && disableAudioCDN;
    final custom = fixedAudio
        ? null
        : customHost ?? (applyCustomCDN ? customCDNUrl : null);
    if (custom == null && service == CDNService.baseUrl) {
      return urls.firstOrNull ?? '';
    }

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    String automatic() => defaultMediaCandidates(urls, now).firstOrNull ?? '';
    if (!fixedAudio && custom == null && service == CDNService.backupUrl) {
      return automatic();
    }

    final host = custom ?? service.host;
    if (fixedAudio || host == CDNService.akamai.host) {
      // Keep the original signatures and the same direct/relay safety checks.
      final candidates = defaultMediaCandidates(urls, now);
      for (final url in candidates) {
        final uri = Uri.parse(url);
        if (fixedAudio ? isUposMirror(uri) : uri.host == host) return url;
      }
      return candidates.firstOrNull ?? '';
    }

    // Explicit routing only. Keep a real mirror ahead of edge URLs, even
    // when os=mcdn, and never move /v1/resource/... onto an UPOS host.
    String? mirror, edge, unsignedPath;
    for (final url in urls) {
      final uri = Uri.tryParse(url);
      if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasFragment ||
          !(uri.isScheme('https') || uri.isScheme('http')) ||
          !freshMediaUri(uri, now) || !canReplaceAsUpos(uri)) continue;
      final mcdn = uri.queryParameters['os'] == 'mcdn';
      // The original mirror may work as-is. Only transfer a tagged path
      // when its signature lists at least one parameter.
      if (mcdn && !(uri.queryParameters['uparams'] ?? '')
          .split(',').any((key) => key.trim().isNotEmpty)) continue;
      if (!_isReplaceableMediaHost(uri.host)) {
        // Legacy unsigned paths can use the built-in mirror only. Never
        // forward an unknown host's signature to a configured destination.
        if (!uri.hasQuery) unsignedPath ??= url;
        continue;
      }
      if (!isUposMirror(uri)) {
        edge ??= url;
      } else if (mcdn) {
        mirror ??= url;
      } else {
        mirror = url;
        break;
      }
    }

    final source = mirror ?? edge;
    final selected = source ?? unsignedPath;
    if (selected == null) return automatic();
    final target = source != null ? host : service.host;
    if (target == null || target == CDNService.akamai.host) return automatic();
    // Replace only the origin. Preserve the signed path and query byte for
    // byte, including percent-escape case, and discard the old scheme/port.
    final path = selected.indexOf('/upgcxcode/');
    if (path < 0) return automatic();
    return Uri(scheme: 'https', host: target).origin + selected.substring(path);
  }

  static String getLiveCdnUrl(CodecItem e, {int index = 0}) {
    final urlInfo = e.urlInfo.getOrFirst(index);
    return (liveCdnUrl ?? urlInfo.host) + e.baseUrl + urlInfo.extra;
  }

  static VideoDecodeFormatType selectCodec(
    Iterable<String> codecs,
    List<VideoDecodeFormatType> preferCodecs,
  ) {
    if (preferCodecs.isNotEmpty) {
      int bestIndex = preferCodecs.length;
      for (final e in codecs) {
        for (int i = 0; i < bestIndex; i++) {
          if (preferCodecs[i].codes.any(e.startsWith)) {
            bestIndex = i;
            if (bestIndex == 0) {
              return preferCodecs[0];
            }
            break;
          }
        }
      }
      if (bestIndex < preferCodecs.length) {
        return preferCodecs[bestIndex];
      }
    }
    return VideoDecodeFormatType.fromString(codecs.first);
  }

  static int _findAvailableVideoQuality(
    List<VideoItem> videoList,
    List<int>? acceptQuality,
    int preferQuality,
  ) {
    final highestVideoQa = videoList.first.id;
    if (preferQuality >= highestVideoQa) {
      return highestVideoQa;
    }

    if (acceptQuality != null && acceptQuality.isNotEmpty) {
      return acceptQuality.findTargetMedia((e) => e, preferQuality);
    }

    return videoList.findTargetMedia((e) => e.id, preferQuality).quality.code;
  }

  static (
    int targetQuality,
    FormatItem targetFormat,
    VideoDecodeFormatType targetDecode,
    VideoItem targetVideo,
  )
  findTargetVideo(
    List<VideoItem> videoList,
    int preferQuality,
    List<int>? acceptQuality,
    List<FormatItem> supportFormats,
    List<VideoDecodeFormatType> preferCodecs,
  ) {
    assert(videoList.isNotEmpty);

    final targetQuality = _findAvailableVideoQuality(
      videoList,
      acceptQuality,
      preferQuality,
    );

    final targetFormat = supportFormats.firstWhere(
      (e) => e.quality == targetQuality,
      orElse: () => supportFormats.first,
    );

    // Prefer the codecs offered by the actual DASH streams. The format
    // summary can advertise a decoder for which no URL was returned.
    final targetQaVideoList = videoList
        .where((e) => e.id == targetQuality)
        .toList();
    final streams = targetQaVideoList.map((e) => e.codecs).whereType<String>().toList();
    final targetDecode = VideoUtils.selectCodec(
      streams.isEmpty ? targetFormat.codecs! : streams,
      preferCodecs,
    );

    final targetVideo = targetQaVideoList.firstWhere(
      (e) => targetDecode.codes.any(e.codecs!.startsWith),
      orElse: () => targetQaVideoList.first,
    );

    return (targetVideo.id, targetFormat, targetDecode, targetVideo);
  }

  static AudioItem findTargetAudio(
    List<AudioItem> audioList,
    int preferQuality,
  ) {
    assert(audioList.isNotEmpty);

    final preferredRank = AudioQuality.fromCode(preferQuality).rank;
    return audioList.findTargetMedia(
      (audio) => AudioQuality.fromCode(audio.id).rank,
      preferredRank,
    );
  }
}
