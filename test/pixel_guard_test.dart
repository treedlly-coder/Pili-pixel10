import 'dart:convert';
import 'package:PiliPlus/utils/pixel_guard.dart';
import 'package:PiliPlus/utils/pixel_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('remove nested credentials and signed URLs from reports', () {
    final report = jsonEncode(redactLog({
      'stack': ['HTTP https://i.example.org/path?sign=secret', 'access_key=secret'],
      'extra': [{'DedeUserID': 'secret', 'buvid3': 'secret'}, 'x-bili-metadata-bin: secret'],
      'meta': {'webdavPassword': 'secret', 'aiApiKey': 'secret', 'error': 'timeout'},
    }));
    expect(report, isNot(contains('secret')));
    expect(report, contains('timeout'));
  });
  test('retry requires the original foreground stall', () {
    for (var mask = 0; mask < 8; mask++) {
      expect(canRetrySource(sameSource: mask.isOdd, foreground: mask & 2 != 0,
          stalled: mask & 4 != 0), mask == 7);
    }
  });
  test('first success after failed refresh replaces snapshot even on pagination', () {
    expect(replaceFeed(snapshot: true, invalidated: false, hasItems: true), isTrue);
    expect(replaceFeed(snapshot: false, invalidated: false, hasItems: true), isFalse);
    expect(replaceFeed(snapshot: false, invalidated: true, hasItems: true), isTrue);
  });
  test('only plain grid covers get a size suffix', () {
    const src = 'https://i0.hdslb.com/bfs/archive/cover.jpg';
    const old = '$src@80q.webp';
    expect(pixelCoverUrl(src, old, 320), '$src@320h_80q.webp');
    expect(pixelCoverUrl(src.replaceFirst('https:', 'http:'), old, 320), '$src@320h_80q.webp');
    for (final other in ['http://i0.hdslb.com:8080/x.jpg', 'http://user@i0.hdslb.com/x.jpg',
        'http://i0.hdslb.com/x.jpg?token=1', '$src?token=1', '$src@42w', '$src.gif', 'https://other.com/x.jpg']) {
      expect(pixelCoverUrl(other, other, 320), other);
    }
  });
  test('row budgets use actual small fonts, never scaled containers', () {
    expect(pixelRowHeight(110, (n) => n, 4), 110);
    expect(pixelRowHeight(110, (n) => n == 12 ? 20 : n == 14 ? 22 : n, 4), 158);
  });
}
