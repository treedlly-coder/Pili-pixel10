// Bounded, in-memory planning. Inputs are seconds at normal speed.
class PixelClip {
  const PixelClip(this.bvid, this.cid, this.title, this.author, this.cover,
      this.seconds, {this.vertical = false});
  final String bvid, title, author;
  final String? cover;
  final int cid, seconds;
  final bool vertical;
}

class PixelSession {
  PixelSession(this.generation);
  final int generation;
  final progress = <String, int>{};
  final queue = <PixelClip>[];
  PixelClip? resume;
  int minutes = 30;

  int remaining(PixelClip v) =>
      (v.seconds - (progress[v.bvid] ?? 0)).clamp(0, v.seconds).toInt();

  void remember(PixelClip v, int seconds) {
    if (seconds < 5 || seconds >= v.seconds || remaining(v) == 0) return;
    progress[v.bvid] = seconds;
    resume = v;
  }

  void complete(PixelClip v) {
    progress[v.bvid] = v.seconds;
    queue.removeWhere((e) => e.bvid == v.bvid);
    if (resume?.bvid == v.bvid) resume = null;
  }

  // At most 60 inputs and 6 videos. Round costs up to five seconds to
  // keep the table small and never overbook the requested time.
  List<PixelClip> suggest(Iterable<PixelClip> source, double rate, {int offset = 0}) {
    if (!rate.isFinite || rate <= 0 || rate > 5) return [];
    final seen = <String>{};
    final pool = source.where((v) => v.cid > 0 && v.seconds > 0 &&
        remaining(v) > 0 && seen.add(v.bvid)).take(60).toList();
    if (pool.isEmpty) return [];
    final cap = minutes * 12;
    final best = List<int>.filled(cap + 1, -1)..[0] = 0;
    final masks = List<int>.filled(cap + 1, 0);
    final count = List<int>.filled(cap + 1, 0);
    for (var n = 0; n < pool.length; n++) {
      final i = (n + offset) % pool.length;
      final v = pool[i];
      final cost = (remaining(v) / rate / 5).ceil();
      final score = cost * 10 + (progress.containsKey(v.bvid) ? 30 : 0) +
          (pool.length - n) ~/ 5;
      for (var j = cap; j >= cost; j--) {
        final from = j - cost;
        if (best[from] < 0 || count[from] >= 6 || best[from] + score <= best[j]) continue;
        best[j] = best[from] + score;
        count[j] = count[from] + 1;
        masks[j] = masks[from] | (1 << i);
      }
    }
    var winner = 0;
    for (var j = 1; j <= cap; j++) {
      if (best[j] > best[winner]) winner = j;
    }
    final result = <PixelClip>[];
    for (var n = 0; n < pool.length; n++) {
      final i = (n + offset) % pool.length;
      if ((masks[winner] & (1 << i)) != 0) result.add(pool[i]);
    }
    return result;
  }
}

// This object is passed to one explicit playback route only. A source
// change outside the queue must not auto-advance an unrelated video.
class PixelRun {
  PixelRun(this.session) : clips = List<PixelClip>.unmodifiable(session.queue);
  final PixelSession session;
  final List<PixelClip> clips;
  int index = 0;
  bool changing = false;
  PixelClip get current => clips[index];
  bool get hasNext => index + 1 < clips.length;
  bool matches(int generation, String bvid, int cid) =>
      generation == session.generation && current.bvid == bvid && current.cid == cid;
}
