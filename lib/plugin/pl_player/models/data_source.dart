sealed class DataSource {
  final String videoSource;
  final String? audioSource;
  final List<({String url, int ms})> segments;

  DataSource({
    required this.videoSource,
    this.segments = const [],
    required this.audioSource,
  });
}

class NetworkSource extends DataSource {
  NetworkSource({
    required super.videoSource,
    super.segments,
    required super.audioSource,
  });
}
