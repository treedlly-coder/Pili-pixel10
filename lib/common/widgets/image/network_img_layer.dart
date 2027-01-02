import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/models/common/image_type.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/pixel_covers.dart';
import 'package:PiliPlus/utils/pixel_guard.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/pixel_policy.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

class NetworkImgLayer extends StatelessWidget {
  const NetworkImgLayer({
    super.key,
    required this.src,
    required this.width,
    required this.height,
    this.type = .def,
    this.fadeOutDuration = const Duration(milliseconds: 120),
    this.fadeInDuration = const Duration(milliseconds: 120),
    this.quality = 1,
    this.borderRadius = Style.mdRadius,
    this.getPlaceHolder,
    this.fit = .cover,
    this.alignment = .center,
    this.cacheWidth,
    this.gridCover = false,
  });

  final String? src;
  final double width;
  final double height;
  final ImageType type;
  final Duration fadeOutDuration;
  final Duration fadeInDuration;
  final int quality;
  final BorderRadius borderRadius;
  final ValueGetter<Widget>? getPlaceHolder;
  final BoxFit fit;
  final Alignment alignment;
  final bool? cacheWidth;
  final bool gridCover;

  static Color? reduceLuxColor = Pref.reduceLuxColor;
  static bool reduce = false;

  // Keep only bounded cache keys, never decoded images. A miss simply
  // follows the normal queue. Do not resolve or download here.
  static final _keys = CoverKeyIndex();

  static bool _decoded(Object key) {
    final status = PaintingBinding.instance.imageCache.statusForKey(key);
    return status.keepAlive || (status.live && !status.pending);
  }

  static Future<void> _remember(String url, int pixels) async {
    try {
      final provider = ResizeImage.resizeIfNeeded(
        null, pixels, CachedNetworkImageProvider(url),
      );
      _keys.record(url, pixels, await provider.obtainKey(ImageConfiguration.empty));
    } catch (_) {
      // A cache probe cannot prevent the image itself from loading.
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEmote = type == ImageType.emote;
    final isAvatar = type == ImageType.avatar;
    if (src?.isNotEmpty == true) {
      if (gridCover && !isAvatar && !isEmote) {
        // A moving tile may probe and build in the same frame. Share URL
        // normalization but re-check decoded availability after a queued miss.
        final pixels = height.isFinite && height > 0
            ? PixelPolicy.thumbnailHeight(height.cacheSize(context)!) : null;
        late final fallback = ImageUtils.thumbnailUrl(src, quality);
        late final primary = pixels == null ? fallback : pixelCoverUrl(src!, fallback, pixels);
        String? hit;
        return RepaintBoundary(
          child: PixelCover(
            key: ValueKey(src),
            paced: PixelRuntime.g5,
            decodeBytes: pixels == null ? 1024 * 1024 : pixels * pixels * 8,
            cached: () {
              if (pixels == null) return false;
              hit = _keys.cached(primary, fallback, pixels, _decoded);
              return hit != null;
            },
            // A parked cover is just a rounded fill. Draw that directly,
            // without clipping a full rectangle on every new grid tile.
            placeholder: (context) => SizedBox(
              width: width,
              height: height,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  color: _placeholderColor(context),
                ),
              ),
            ),
            childBuilder: (context) {
              final cached = hit;
              hit = null;
              return ClipRRect(
                borderRadius: borderRadius,
                child: _buildImage(context, isEmote: false, isAvatar: false,
                    coverHeight: pixels, original: fallback, resized: primary, decoded: cached),
              );
            },
          ),
        );
      }
      final child = _buildImage(context, isEmote: isEmote, isAvatar: isAvatar);
      if (isEmote) {
        return child;
      } else if (isAvatar) {
        return ClipOval(child: child);
      } else {
        return ClipRRect(borderRadius: borderRadius, child: child);
      }
    } else {
      return getPlaceHolder?.call() ??
          _placeholder(context, isEmote: isEmote, isAvatar: isAvatar);
    }
  }

  Widget _buildImage(
    BuildContext context, {
    required bool isEmote,
    required bool isAvatar,
    int? coverHeight,
    String? original,
    String? resized,
    String? decoded,
  }) {
    int? memCacheWidth, memCacheHeight;
    if (coverHeight != null) {
      memCacheHeight = coverHeight;
    } else if (cacheWidth ?? width <= height) {
      memCacheWidth = width.cacheSize(context);
    } else {
      memCacheHeight = height.cacheSize(context);
    }
    final fallback = original ?? ImageUtils.thumbnailUrl(src, quality);
    final pixels = coverHeight;
    final primary = resized ?? fallback;
    final cached = decoded ?? (pixels == null ? null : _keys.cached(primary, fallback, pixels, _decoded));
    Widget placeholder() => getPlaceHolder?.call() ??
        _placeholder(context, isEmote: isEmote, isAvatar: isAvatar);
    Widget image(String url) {
      if (pixels != null && cached != url) _remember(url, pixels);
      return CachedNetworkImage(
        gaplessPlayback: true,
        imageUrl: url,
        width: width,
        height: height,
        memCacheWidth: memCacheWidth,
        memCacheHeight: memCacheHeight,
        fit: fit,
        alignment: alignment,
        fadeOutDuration: fadeOutDuration,
        fadeInDuration: fadeInDuration,
        filterQuality: FilterQuality.low,
        placeholder: (_, _) => placeholder(),
        errorBuilder: (_, _, _) {
          if (pixels != null) _keys.forget(url, pixels);
          return url == fallback ? placeholder() : image(fallback);
        },
        colorBlendMode: reduce ? BlendMode.modulate : null,
        color: reduce ? reduceLuxColor : null,
      );
    }
    return image(cached ?? primary);
  }

  Color _placeholderColor(BuildContext context) =>
      ColorScheme.of(context).onInverseSurface.withValues(alpha: 0.4);

  Widget _placeholder(
    BuildContext context, {
    required bool isEmote,
    required bool isAvatar,
  }) {
    if (gridCover && !isAvatar && !isEmote && src?.isNotEmpty == true &&
        getPlaceHolder == null) {
      // Already clipped by the cover. Avoid a second rounded clip/layer.
      return SizedBox(
        width: width,
        height: height,
        child: ColoredBox(
          color: _placeholderColor(context),
        ),
      );
    }
    return Container(
      width: width,
      height: height,
      clipBehavior: isEmote ? Clip.none : Clip.antiAlias,
      decoration: BoxDecoration(
        shape: isAvatar ? BoxShape.circle : BoxShape.rectangle,
        color: _placeholderColor(context),
        borderRadius: isEmote || isAvatar ? null : borderRadius,
      ),
      child: gridCover ? null : Center(
        child: Image.asset(
          isAvatar ? Assets.avatarPlaceHolder : Assets.loading,
          width: width,
          height: height,
          cacheWidth: width.cacheSize(context),
          colorBlendMode: reduce ? BlendMode.modulate : null,
          color: reduce ? reduceLuxColor : null,
        ),
      ),
    );
  }
}
