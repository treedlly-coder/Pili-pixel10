part of 'view.dart';

/// Portrait VOD controls. The video, previews and subtitles stay in their
/// original surface. No player instance or media subscription is created here.
class PixelPortraitControls extends StatelessWidget {
  const PixelPortraitControls({
    super.key,
    required this.controller,
    required this.detail,
  });

  final PlPlayerController controller;
  final VideoDetailController detail;

  void _jump(int delta) {
    final player = controller.videoPlayerController;
    if (player == null || controller.isLive || controller.isSeeking.value) return;
    final target = player.state.position + Duration(seconds: delta);
    final limit = player.state.duration;
    if (limit <= Duration.zero) return;
    final next = target.isNegative ? Duration.zero : target > limit ? limit : target;
    if (next == player.state.position) return;
    pixelTouch(PixelTouch.tick);
    controller.seekTo(next);
  }

  Widget _quality(ColorScheme colors) => Obx(() {
    final current = detail.currentVideoQa.value;
    if (current == null) return const SizedBox.shrink();
    final source = detail.data;
    final videos = source.dash?.video;
    final formats = source.supportFormats;
    if (formats == null || videos == null || videos.isEmpty) {
      return const SizedBox.shrink();
    }
    final available = videos.availableVideoQualities;
    if (!formats.any((item) => item.quality != null && available.contains(item.quality))) {
      return const SizedBox.shrink();
    }
    return StaticPopupMenuButton<int>(
      frosted: true,
      tooltip: '画质',
      initialValue: current.code,
      requestFocus: false,
      itemBuilder: (context) => [
        for (final format in formats)
          if (available.contains(format.quality) && format.quality != null)
            PopupMenuItem<int>(
              value: format.quality,
              onTap: () {
                if (!context.mounted || !identical(source, detail.data) ||
                    controller.isLive || current.code == format.quality) return;
                pixelTouch(PixelTouch.tick);
                final quality = VideoQuality.fromCode(format.quality!);
                controller.cacheVideoQa = quality.code;
                detail.currentVideoQa.value = quality;
                detail.updatePlayer();
                detail.persistVideoQa(quality.code);
              },
              child: Text(format.newDesc ?? format.quality.toString()),
            ),
      ],
      child: _chip(current.shortDesc, colors),
    );
  });

  Widget _chip(String text, ColorScheme colors) => Container(
    constraints: const BoxConstraints(minHeight: 34, minWidth: 48, maxWidth: 96),
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 9),
    decoration: ShapeDecoration(
      color: colors.surfaceContainerHigh,
      shape: const StadiumBorder(),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, style: TextStyle(
        fontSize: 13, fontWeight: FontWeight.w600, color: colors.onSurface,
      )),
    ),
  );

  Widget _speed(ColorScheme colors) => Obx(() {
    final rate = controller.playbackSpeed;
    return StaticPopupMenuButton<double>(
      frosted: true,
      tooltip: '倍速',
      initialValue: rate,
      requestFocus: false,
      itemBuilder: (context) => [
        for (final speed in controller.speedList)
          PopupMenuItem<double>(
            value: speed,
            onTap: () {
              if (context.mounted && !controller.isLive) controller.setManualPlaybackSpeed(speed);
            },
            child: Text('$speed×'),
          ),
      ],
      child: _chip('${rate == rate.round() ? rate.round() : rate}×', colors),
    );
  });

  Widget _volume() => Obx(() => StaticPopupMenuButton<int>(
    frosted: true,
    tooltip: Pref.enableAppVolume ? '应用音量' : '系统音量',
    requestFocus: false,
    itemBuilder: (context) => [
      PopupMenuItem<int>(
        enabled: false,
        padding: EdgeInsets.zero,
        child: Obx(() {
          final value = controller.volume.value;
          final limit = value > controller.gestureVolumeMax
              ? value : controller.gestureVolumeMax;
          return Row(children: [
            Expanded(child: Slider(
              value: value.clamp(0.0, limit).toDouble(),
              max: limit,
              onChangeStart: (_) => controller.startVolumeTouch(),
              onChanged: (v) => controller.setVolume(v, showIndicator: false),
              onChangeEnd: (_) => controller.onVolumeGestureEnd(),
            )),
            SizedBox(width: 58, child: FittedBox(fit: BoxFit.scaleDown, child: Text('${(value * 100).round()}%'))),
          ]);
        }),
      ),
    ],
    child: SizedBox.square(
      dimension: 48,
      child: Icon((Pref.enableAppVolume ? controller.volume.value <= 0 : controller.systemSilent.value)
          ? Icons.volume_off_rounded : Icons.volume_up_rounded),
    ),
  ));

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.of(context);
    return PixelFrost(
      color: colors.surfaceContainerLow,
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
      child: BottomControl(
        docked: true,
        maxWidth: MediaQuery.sizeOf(context).width,
        isFullScreen: false,
        controller: controller,
        videoDetailController: detail,
        buildBottomControl: () => Padding(
          padding: const EdgeInsets.fromLTRB(13, 0, 13, 7),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(height: pixelTimeHeight(MediaQuery.textScalerOf(context).scale(13)), child: Row(children: [
              Expanded(child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: FittedBox(fit: BoxFit.scaleDown, child: Obx(() => Text(
                    '${DurationUtils.formatDuration(controller.progress)} / '
                    '${DurationUtils.formatDuration(controller.duration.value)}',
                    style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [ui.FontFeature.tabularFigures()]),
                  ))),
                ),
              )),
              _quality(colors),
              const SizedBox(width: 5),
              _speed(colors),
            ])),
            const SizedBox(height: 3),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              _volume(),
              IconButton(
                tooltip: '后退 10 秒', icon: const Icon(Icons.replay_10_rounded),
                onPressed: () => _jump(-10),
              ),
              Obx(() {
                final playing = controller.playerStatus.isPlaying;
                return Semantics(
                  button: true, label: playing ? '暂停' : '播放',
                  child: Material(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(playing ? 18 : 30),
                    animationDuration: pixelDuration(context, PixelMotion.shape),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        if (controller.videoPlayerController != null) controller.onDoubleTapCenter();
                      },
                      child: SizedBox(width: 68, height: 48, child: Center(
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(end: playing ? 1.0 : 0.0),
                          duration: pixelDuration(context, PixelMotion.shape),
                          curve: PixelMotion.settle,
                          builder: (_, value, _) => sdk.AnimatedIcon(
                            icon: sdk.AnimatedIcons.play_pause,
                            progress: AlwaysStoppedAnimation<double>(value),
                            color: colors.onPrimaryContainer,
                            size: 32,
                          ),
                        ),
                      )),
                    ),
                  ),
                );
              }),
              IconButton(
                tooltip: '前进 10 秒', icon: const Icon(Icons.forward_10_rounded),
                onPressed: () => _jump(10),
              ),
              IconButton(
                tooltip: '全屏', icon: const Icon(Icons.fullscreen_rounded),
                onPressed: () => controller.triggerFullScreen(status: true),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
