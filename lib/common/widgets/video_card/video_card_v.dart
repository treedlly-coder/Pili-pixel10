import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/image/image_save.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/stat/stat.dart';
import 'package:PiliPlus/common/widgets/video_card/feed_card_target.dart';
import 'package:PiliPlus/common/widgets/video_popup_menu.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models_new/video/video_detail/dimension.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/extension/dimension_ext.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/pixel_playback.dart';
import 'package:PiliPlus/utils/pixel_runtime.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

// 视频卡片 - 垂直布局
class VideoCardV extends StatelessWidget {
  final BaseRcmdVideoItemModel videoItem;
  final VoidCallback? onRemove;
  final double? tileWidth;
  final bool fromHome;

  const VideoCardV({
    super.key,
    required this.videoItem,
    this.tileWidth,
    this.fromHome = false,
    this.onRemove,
  });

  Future<void> onPushDetail() async {
    switch (videoItem.goto) {
      case 'bangumi':
        PageUtils.viewPgc(epId: videoItem.param!);
        break;
      case 'av':
        var bvid = videoItem.bvid ?? IdUtils.av2bv(videoItem.aid!);
        final cardAt = PixelRuntime.elapsed;
        var cid = videoItem.cid;
        bool isVertical = false;
        Dimension? dimension;
        if (videoItem is RcmdVideoItemAppModel) {
          if (videoItem.uri case final uri?) {
            isVertical = uri.isVerticalFromUri;
          }
        }
        if (cid == null) {
          if (await SearchHttp.ab2cWithDimension(aid: videoItem.aid, bvid: bvid)
              case final res?) {
            cid = res.cid;
            dimension = res.dimension;
          }
        }
        if (cid != null) {
          PageUtils.toVideoPage(
            aid: videoItem.aid,
            bvid: bvid,
            cid: cid,
            extraArguments: fromHome ? {
              'playFeed': PlayFeed.home,
              'cardAt': cardAt,
              'cidMs': PixelRuntime.elapsed - cardAt,
              'embeddedCid': videoItem.cid != null,
            } : null,
            cover: videoItem.cover,
            title: videoItem.title,
            isVertical: isVertical,
            dimension: dimension,
          );
        }
        break;
      // 动态
      case 'picture':
        try {
          PiliScheme.routePushFromUrl(videoItem.uri!);
        } catch (err) {
          SmartDialog.showToast(err.toString());
        }
        break;
      default:
        if (videoItem.uri?.isNotEmpty == true) {
          PiliScheme.routePushFromUrl(videoItem.uri!);
        }
    }
  }

  Widget _cover(double maxWidth, double maxHeight) => Stack(
      fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            NetworkImgLayer(
              src: videoItem.cover,
              gridCover: BuildConfig.isPixel10,
              // The skeleton already covers the waiting state. Avoid two
              // overlapping opacity animations per card on a 120 Hz fling.
              fadeInDuration: BuildConfig.isPixel10
                  ? Duration.zero : const Duration(milliseconds: 120),
              fadeOutDuration: BuildConfig.isPixel10
                  ? Duration.zero : const Duration(milliseconds: 120),
              width: maxWidth,
              height: maxHeight,
            borderRadius: tileWidth == null ? const .vertical(top: .circular(20)) : const .all(.circular(17)),
            ),
            if (videoItem.duration > 0)
              PBadge(
                bottom: 6,
                right: 7,
                size: .small,
                type: .gray,
                text: DurationUtils.formatDuration(
                  videoItem.duration,
                ),
              ),
            if (videoItem
                case RcmdVideoItemAppModel(
                  :final canPlay,
                )
                when canPlay != 1)
              const PBadge(
                text: '充电专属',
                top: 6,
                right: 6,
                size: .small,
                type: .error,
                fontSize: 10,
              ),
          ],
    );

  @override
  Widget build(BuildContext context) {
    void onLongPress() => imageSaveDialog(
      title: videoItem.title,
      cover: videoItem.cover,
      bvid: videoItem.bvid,
    );
    final card = Column(
      crossAxisAlignment: .start,
      children: [
        AspectRatio(
          aspectRatio: tileWidth == null ? Style.aspectRatio : Style.aspectRatio16x9,
          child: tileWidth == null
              ? LayoutBuilder(
                  builder: (_, box) => _cover(box.maxWidth, box.maxHeight),
                )
              : _cover(tileWidth!, tileWidth! / Style.aspectRatio16x9),
        ),
        content(context),
      ],
    );
    final menu = videoItem.goto == 'av'
        ? Positioned(
            right: 0,
            bottom: 0,
            width: 32,
            height: 32,
            child: VideoPopupMenu(
              iconSize: 17,
              videoItem: videoItem,
              onRemove: onRemove,
            ),
          )
        : null;
    if (fromHome && tileWidth != null) {
      return FeedCardTarget(
        key: ObjectKey(videoItem),
        onTap: onPushDetail,
        onLongPress: onLongPress,
        onSecondaryTap: PlatformUtils.isMobile ? null : onLongPress,
        menu: menu,
        child: card,
      );
    }
    final tapTarget = InkWell(
      onTap: onPushDetail,
      enableFeedback: false,
      onLongPress: onLongPress,
      onSecondaryTap: PlatformUtils.isMobile ? null : onLongPress,
      borderRadius: const .all(.circular(20)),
      child: card,
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (tileWidth == null)
          Card(child: tapTarget)
        else
          Material(type: MaterialType.transparency, child: tapTarget),
        ?menu,
      ],
    );
  }

  Widget content(BuildContext context) {
    final theme = Theme.of(context);
    final owner = videoItem.owner;
    final author = remarkedName(owner.mid, owner.name.toString());
    final showReason = Pref.showRcmdReason &&
        (tileWidth == null || tileWidth! >= MediaQuery.textScalerOf(context).scale(14) * 11);
    return Expanded(
      child: Padding(
        padding: tileWidth == null ? const .fromLTRB(9, 6, 8, 6) : const .fromLTRB(4, 7, 4, 5),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Expanded(
              child: Text(
                videoItem.title,
                maxLines: 2,
                overflow: .ellipsis,
                style: TextStyle(
                  color: theme.colorScheme.onSurface,
                  height: tileWidth == null ? 1.28 : 1.36,
                  fontSize: tileWidth == null ? null : 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            videoStat(theme),
            Row(
              spacing: 2,
              children: [
                if (videoItem.goto == 'bangumi')
                  PBadge(
                    text: videoItem.pgcBadge,
                    isStack: false,
                    size: .small,
                    type: .line_primary,
                    fontSize: 9,
                  ),
                if (showReason && videoItem.rcmdReason != null)
                  PBadge(
                    text: videoItem.rcmdReason,
                    isStack: false,
                    size: .small,
                    type: .secondary,
                  ),
                if (videoItem.goto == 'picture')
                  const PBadge(
                    text: '动态',
                    isStack: false,
                    size: .small,
                    type: .line_primary,
                    fontSize: 9,
                  ),
                if (showReason && videoItem.isFollowed && videoItem.rcmdReason == null)
                  const PBadge(
                    text: '已关注',
                    isStack: false,
                    size: .small,
                    type: .secondary,
                  ),
                Expanded(
                  flex: 1,
                  child: Text(
                    author,
                    maxLines: 1,
                    overflow: .ellipsis,
                    semanticsLabel: 'UP：$author',
                    style: TextStyle(
                      height: 1.35,
                      fontSize: tileWidth == null ? theme.textTheme.labelMedium!.fontSize : 14,
                      fontWeight: FontWeight.w500,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (videoItem.goto == 'av') const SizedBox(width: 22),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static final shortFormat = DateFormat('M-d');
  static final longFormat = DateFormat('yy-M-d');

  Widget videoStat(ThemeData theme) {
    return Row(
      children: [
        StatWidget(
          type: .play,
          value: videoItem.stat.view,
        ),
        if (videoItem.goto != 'picture') ...[
          const SizedBox(width: 4),
        ],
        if (videoItem is RcmdVideoItemModel) ...[
          const SizedBox(width: 4),
          Expanded(child: Text.rich(
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
            TextSpan(
              style: TextStyle(
                fontSize: 12, height: 1.30,
                color: theme.colorScheme.outline.withValues(alpha: 0.8),
              ),
              text: DateFormatUtils.dateFormat(
                videoItem.pubdate,
                short: shortFormat,
                long: longFormat,
                showYesterdayTime: false,
              ),
            ),
          )),
          const SizedBox(width: 2),
        ],
      ],
    );
  }
}
