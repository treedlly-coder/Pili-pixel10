import 'dart:async';

import 'package:PiliPlus/common/widgets/pixel_motion.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:PiliPlus/plugin/pl_player/media3_player.dart' show Player;

class PlayOrPauseButton extends StatefulWidget {
  final PlPlayerController plPlayerController;

  const PlayOrPauseButton({super.key, required this.plPlayerController});

  @override
  PlayOrPauseButtonState createState() => PlayOrPauseButtonState();
}

class PlayOrPauseButtonState extends State<PlayOrPauseButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;
  StreamSubscription<bool>? subscription;
  Player? player;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(vsync: this);
    _bindPlayer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    controller.duration = pixelDuration(context, PixelMotion.shape);
    if (controller.duration == Duration.zero && controller.isAnimating) {
      controller.value = player?.state.playing == true ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(covariant PlayOrPauseButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bindPlayer();
  }

  void _bindPlayer() {
    final current = widget.plPlayerController.videoPlayerController;
    if (identical(current, player)) return;
    unawaited(subscription?.cancel());
    player = current;
    controller.value = current?.state.playing == true ? 1 : 0;
    subscription = current?.stream.playing.listen((playing) {
      if (!mounted || !identical(current, player)) return;
      setState(() {}); // Refresh the semantic label alongside the animation.
      if (playing) {
        controller.forward();
      } else {
        controller.reverse();
      }
    });
  }

  @override
  void dispose() {
    unawaited(subscription?.cancel());
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 42,
      height: 34,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.plPlayerController.onDoubleTapCenter,
        child: Center(
          child: AnimatedIcon(
            semanticLabel: player?.state.playing == true ? '暂停' : '播放',
            progress: controller,
            icon: AnimatedIcons.play_pause,
            color: Colors.white,
            size: 20,
          ),
        ),
      ),
    );
  }
}
