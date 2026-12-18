// Keep the release selector independent of Flutter and network state.
typedef PixelRelease = ({
  int code,
  Map<String, dynamic> release,
  Map<String, dynamic> asset,
});

PixelRelease? latestPixelRelease(
  List<dynamic> releases, {
  required bool includePreRelease,
}) {
  final tagPattern = RegExp(r'^pixel10-v(\d+\.\d+\.\d+)$');
  final filePattern = RegExp(
    r'^PiliPixel-(\d+\.\d+\.\d+)-([1-9]\d*)-arm64-v8a\.apk$',
  );
  PixelRelease? latest;
  for (final release in releases.whereType<Map<String, dynamic>>()) {
    final tag = release['tag_name'];
    final assets = release['assets'];
    if (release['draft'] == true ||
        (!includePreRelease && release['prerelease'] == true) ||
        tag is! String ||
        !tagPattern.hasMatch(tag) ||
        assets is! List) {
      continue;
    }
    final version = tagPattern.firstMatch(tag)!.group(1);
    for (final asset in assets.whereType<Map<String, dynamic>>()) {
      final name = asset['name'];
      if (name is! String || asset['browser_download_url'] is! String) continue;
      final match = filePattern.firstMatch(name);
      if (match == null || match[1] != version) continue;
      final code = int.tryParse(match[2]!);
      if (code == null || code > 2100000000) continue;
      if (latest == null || code > latest.code) {
        latest = (code: code, release: release, asset: asset);
      }
    }
  }
  return latest;
}
