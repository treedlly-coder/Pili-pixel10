import 'pixel_volume.dart';

/// Compatibility for the optional Material controls in pinned media_kit_video.
/// No plugin registrar or independent platform event source.
abstract final class FlutterVolumeController {
  static final Object _owner = Object();
  static Future<double?> getVolume() async => (await PixelVolume.read())?.value;
  static void addListener(void Function(double) callback) {
    PixelVolume.shared.attach(_owner, callback);
  }
  static void removeListener() => PixelVolume.shared.detach(_owner);
  static void setVolume(double value) => PixelVolume.shared.request(value);
  // System buttons use Android UI. App gestures always use the player overlay.
  static void updateShowSystemUI(bool show) {}
}
