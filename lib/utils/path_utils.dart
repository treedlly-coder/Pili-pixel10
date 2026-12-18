import 'dart:io' show Platform, Process;

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

late final String tmpDirPath;

late final String appSupportDirPath;

abstract final class PathUtils {
  static const subtitleDir = 'subtitles';
  static const subtitleExt = '.subtitle';


  static Future<void> openDir(String dirPath) async {
    try {
      final String executable;
      if (Platform.isWindows) {
        executable = 'explorer';
      } else if (Platform.isMacOS) {
        executable = 'open';
      } else if (Platform.isLinux) {
        executable = 'xdg-open';
      } else {
        throw UnimplementedError();
      }
      await Process.run(executable, [dirPath]);
    } catch (e) {
      SmartDialog.showToast(e.toString());
    }
  }
}
