abstract final class BuildConfig {
  static const pixelChannel = String.fromEnvironment('pili.pixel10');
  static const isPixel10 = pixelChannel == 'preview' || pixelChannel == 'stable';

  static const int versionCode = int.fromEnvironment(
    'pili.code',
    defaultValue: 1,
  );
  static const String versionName = String.fromEnvironment(
    'pili.name',
    defaultValue: 'SNAPSHOT',
  );

  static const int buildTime = int.fromEnvironment('pili.time');
  static const String commitHash = String.fromEnvironment(
    'pili.hash',
    defaultValue: 'N/A',
  );
}
