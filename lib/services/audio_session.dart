import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:audio_session/audio_session.dart';

class AudioSessionHandler {
  late AudioSession _session;
  late final Future<void> _ready;
  void Function()? _resume;

  AudioSessionHandler() {
    _ready = initSession();
  }

  Future<bool> setActive(bool active) async {
    try {
      await _ready;
      if (active && Platform.isAndroid && Pref.mixWithOthers) return true;
      return await _session.setActive(active);
    } catch (_) {
      return false;
    }
  }

  Future<void> _configureSession() async {
    if (Pref.mixWithOthers && Platform.isIOS) {
      await _session.configure(
        const AudioSessionConfiguration(
          avAudioSessionCategory: AVAudioSessionCategory.playback,
          avAudioSessionCategoryOptions:
              AVAudioSessionCategoryOptions.mixWithOthers,
          avAudioSessionMode: AVAudioSessionMode.defaultMode,
          avAudioSessionRouteSharingPolicy:
              AVAudioSessionRouteSharingPolicy.defaultPolicy,
          avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
        ),
      );
    } else {
      await _session.configure(const AudioSessionConfiguration.music());
    }
  }

  Future<void> reconfigure() async {
    await _ready;
    _resume = null;
    await _session.setActive(false);
    await _configureSession();
  }

  Future<void> initSession() async {
    _session = await AudioSession.instance;
    await _configureSession();
    _session.interruptionEventStream.listen(_onInterrupted);
    _session.becomingNoisyEventStream.listen((_) {
      _resume = null;
      PlPlayerController.pauseIfExists();
    });
  }

  void _onInterrupted(AudioInterruptionEvent event) {
    final player = PlPlayerController.instance;
    if (event.type == AudioInterruptionType.duck) {
      if (player != null && (!event.begin || player.playerStatus.isPlaying)) {
        player.handleDuck(event.begin);
      }
      return;
    }
    if (event.begin) {
      if (Platform.isIOS && Pref.mixWithOthers && event.type == AudioInterruptionType.pause) {
        return;
      }
      if (player != null && player.playerStatus.isPlaying) {
        final owner = PlPlayerController.playOwner;
        player.pause(isInterrupt: true);
        final ticket = player.resumeTicket;
        _resume = () {
          if (identical(PlPlayerController.instance, player) &&
              PlPlayerController.playOwner == owner &&
              player.canResume(ticket)) {
            player.play();
          }
        };
      }
    } else {
      final resume = _resume;
      _resume = null;
      if (event.type == AudioInterruptionType.pause) resume?.call();
    }
  }
}
