import 'dart:io';

import 'package:PiliPlus/utils/pixel_shortcuts.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all launcher entries use the isolated fixed destination relay', () {
    const base = 'android/app/src/main';
    final shortcuts = File('$base/res/xml-v25/shortcuts.xml').readAsStringSync();
    final relay = File('$base/kotlin/com/example/pilinara/PixelShortcutActivity.kt')
        .readAsStringSync();
    final targets = RegExp(r'android:data="([^"]+)"').allMatches(shortcuts);
    expect(targets, hasLength(PixelShortcut.values.length));
    expect(
      RegExp('com.example.pilinara.PixelShortcutActivity').allMatches(shortcuts),
      hasLength(PixelShortcut.values.length),
    );
    for (final item in PixelShortcut.values) {
      final uri = 'pilipixel-shortcut://${item.name}';
      expect(shortcuts, contains('android:data="$uri"'));
      expect(relay, contains('"$uri"'));
      expect(PixelShortcut.parse(Uri.parse(uri)), item);
      expect(File('$base/res/drawable/pixel_shortcut_${item.name}.xml').existsSync(), isTrue);
    }
  });

  test('no URL, payload, authority, account or video arguments are accepted', () {
    for (final uri in [
      'bilibili://search',
      'pilipixel-shortcut://search?keyword=abc',
      'pilipixel-shortcut://following/123',
      'pilipixel-shortcut://video',
      'pilipixel-shortcut://favorites#id',
      'pilipixel-shortcut://id@history',
      'pilipixel-shortcut://search:8080',
    ]) {
      expect(PixelShortcut.parse(Uri.parse(uri)), isNull, reason: uri);
    }
  });

  String? target(
    PixelShortcut item, {
    bool login = true,
    bool tab = true,
    List<String> stack = const ['/'],
  }) => item.target(signedIn: login, hasFollowingTab: tab, routes: stack);

  test('follows the configured tab or falls back to a hidden tab route', () {
    expect(target(.following), '/');
    expect(target(.following, tab: false), '/dynamics');
    expect(target(.history), '/history');
    expect(target(.favorites), '/fav');
    expect(target(.search, login: false), '/search');
    for (final item in PixelShortcut.values.skip(1)) {
      expect(target(item, login: false), '/loginPage');
    }
  });

  test('playback anywhere in the route stack prevents navigation', () {
    for (final item in PixelShortcut.values) {
      expect(target(item, stack: ['/videoV', '/']), isNull);
      expect(target(item, stack: ['/member', '/liveRoom', '/']), isNull);
    }
  });

  testWidgets('launcher requests wait for resume and coalesce per frame', (tester) async {
    final opened = <PixelShortcut>[];
    final queue = PixelShortcutQueue(opened.add);
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    queue.request(.search);
    queue.request(.history);
    expect(opened, isEmpty);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(opened, [PixelShortcut.history]);
    queue.request(.following);
    queue.request(.following);
    await tester.pump();
    expect(opened, [PixelShortcut.history, PixelShortcut.following]);
    queue.request(.favorites);
    queue.cancel();
    await tester.pump();
    expect(opened, hasLength(2));
  });
}
