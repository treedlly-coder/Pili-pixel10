import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/pixel_shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('an invalid content identifier cannot open a player', () async {
    expect(await PiliScheme.routePushFromUrl('bilibili://video/123?cid=bad'), isFalse);
  });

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

  test('incomplete or non-numeric deep links do not start navigation', () async {
    for (final link in [
      'bilibili://comment/detail/1',
      'bilibili://comment/msg_fold/11/123',
      'bilibili://comment/detail/x/123/456',
      'bilibili://comment/detail/1/bad/456',
      'bilibili://comment/detail/17/123/bad',
      'https://www.bilibili.com/h5/comment/sub?oid=bad&pageType=1&root=456',
      'https://www.bilibili.com/h5/comment/sub?oid=123&pageType=17&root=x',
      'https://space.bilibili.com/123/lists?sid=bad',
    ]) {
      expect(await PiliScheme.routePushFromUrl(link, selfHandle: true), isFalse, reason: link);
    }
  });

  test('service host matching requires a full DNS label', () async {
    for (final link in [
      'https://account.bilibili.com/123',
      'https://notbilibili.com/space/123',
      'https://space.bilibili.com.example.org/123',
    ]) {
      expect(await PiliScheme.routePushFromUrl(link, selfHandle: true), isFalse, reason: link);
    }
  });

  testWidgets('automatic shortcut returns preserve login and per-page search drafts', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: const SizedBox()));
    Future<Route<void>> push(String name, {TextEditingController? field, bool launcher = true}) async {
      final route = MaterialPageRoute<void>(
        settings: RouteSettings(name: name),
        builder: (context) {
          if (field != null) PixelShortcutPage.bindSearch(ModalRoute.of(context), field);
          return const SizedBox();
        },
      );
      unawaited(nav.currentState!.push(route));
      if (launcher) PixelShortcutPage.opened(route);
      await tester.pumpAndSettle();
      return route;
    }

    final first = TextEditingController(text: '未提交');
    final second = TextEditingController();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    expect(PixelShortcutPage.canDismiss(await push('/history', launcher: false)), isFalse);
    expect(PixelShortcutPage.canDismiss(await push('/history')), isTrue);
    final draft = await push('/search', field: first);
    final empty = await push('/search', field: second);
    expect(PixelShortcutPage.canDismiss(empty), isTrue);
    expect(PixelShortcutPage.canDismiss(draft), isFalse);
    first.clear();
    expect(PixelShortcutPage.canDismiss(draft), isTrue);
    final login = await push('/loginPage');
    expect(PixelShortcutPage.canDismiss(login), isFalse);
    expect(await nav.currentState!.maybePop(), isTrue);
    await tester.pumpAndSettle();
    expect(empty.isCurrent, isTrue);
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
