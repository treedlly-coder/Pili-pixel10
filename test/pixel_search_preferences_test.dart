import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/http/loading_state.dart' as http;
import 'package:PiliPlus/models/search/suggest.dart';
import 'package:PiliPlus/pages/search/controller.dart'
    show DebounceStreamMixin, SearchSection, usableSuggestions;
import 'package:PiliPlus/utils/pixel_search_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _SuggestionInput with DebounceStreamMixin<String> {
  final terms = <String>[];

  @override
  void onValueChanged(String value) => terms.add(value);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = PixelSearchPreferences.channel;
  final bus = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xff475b78), brightness: Brightness.dark,
  );
  late Map<SearchPreference, bool> store;
  late PixelSearchPreferences bridge;
  late List<Map> requests;

  Future<Object?> fromHost(String method, Object? data) async {
    final result = Completer<Object?>();
    await bus.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method, data)),
      (raw) => result.complete(raw == null ? null : channel.codec.decodeEnvelope(raw)),
    );
    return result.future;
  }

  Future<Object?> change(Object key, Object value, {String? session}) =>
      fromHost('change', {
        'session': session ?? requests.last['session'],
        'key': key,
        'value': value,
      });

  setUp(() {
    store = {for (final field in SearchPreference.values) field: field != SearchPreference.hint};
    requests = [];
    bridge = PixelSearchPreferences(
      read: (field) => store[field]!,
      save: (field, value) async { store[field] = value; },
    );
    bus.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'open');
      requests.add(call.arguments as Map);
      return true;
    });
  });

  tearDown(() {
    bus.setMockMethodCallHandler(channel, null);
    channel.setMethodCallHandler(null);
  });

  test('each suggestion needs a usable term, even after a valid result', () {
    final response = SearchSuggestModel.fromJson({
      'tag': [
        {'name': 'missing'},
        {'name': '<em>one</em>', 'term': 'one'},
        {'name': 'null', 'term': null},
        {'name': 'blank', 'term': '  '},
        {'name': '', 'term': 'two'},
      ],
    });
    expect(usableSuggestions(response), [
      (term: 'one', textRich: '<em>one</em>'),
      (term: 'two', textRich: 'two'),
    ]);
    expect(usableSuggestions(null), isEmpty);
  });

  test('late discovery results and errors cannot replace the newest refresh', () async {
    final section = SearchSection<int>();
    final first = Completer<http.LoadingState<int>>();
    final second = Completer<http.LoadingState<int>>();
    final stale = section.refresh(() => first.future);
    final failing = section.refresh(() => second.future);
    await section.refresh(() async => const http.Success(3));
    first.complete(const http.Success(1));
    second.completeError(const FormatException());
    await Future.wait([stale, failing]);
    expect(section.state.value.data, 3);
    final pending = Completer<http.LoadingState<int>>();
    final hidden = section.refresh(() => pending.future);
    section.invalidate();
    pending.complete(const http.Success(4));
    await hidden;
    expect(section.state.value.data, 3);
    await section.refresh(() async => throw const FormatException());
    expect(section.state.value, isA<http.Error>());
  });

  testWidgets('closing and reopening suggestions cancels the old debounce', (tester) async {
    final input = _SuggestionInput()..subInit();
    try {
      input.ctr!.add('old');
      await tester.pump();
      input.subDispose();
      expect(input.ctr, isNull);
      input.subInit();
      input.ctr!.add('new');
      await tester.pump();
      await tester.pump(input.duration);
      expect(input.terms, ['new']);
    } finally {
      input.subDispose();
    }
  });

  test('one window, exact Hive keys, theme and no history or credentials', () async {
    expect(await bridge.open(scheme, haptics: false), isTrue);
    expect(await bridge.open(scheme, haptics: false), isTrue);
    final data = requests.single;
    expect(data.keys, unorderedEquals(['session', 'dark', 'colors', 'values', 'haptics']));
    expect(data['dark'], isTrue);
    expect(data['haptics'], isFalse);
    expect((data['colors'] as Map)['secondary'], scheme.secondary.toARGB32());
    expect((data['colors'] as Map)['surfaceContainerLow'], scheme.surfaceContainerLow.toARGB32());
    expect(data['values'], {
      'searchSuggestion': true, 'recordSearchHistory': true, 'enableHotKey': true,
      'enableSearchRcmd': true, 'enableSearchWord': false,
    });
    final ui = File('android/app/src/main/kotlin/com/example/pilinara/PixelSearchActivity.kt')
        .readAsStringSync();
    for (final field in SearchPreference.values) {
      expect(ui, contains('SearchKey.${field.key}, "${field.label}"'));
      final value = !store[field]!;
      final reply = await change(field.key, value);
      expect(reply, bridge.snapshot);
      expect(store[field], value);
    }
  });

  test('invalid writes and closed session callbacks never reach storage', () async {
    await bridge.open(scheme, haptics: true);
    final original = bridge.snapshot;
    final id = requests.single['session'] as String;
    expect(await change('other', true), isNull);
    expect(await change('searchSuggestion', 0), isNull);
    expect(await change('searchSuggestion', false, session: 'wrong'), isNull);
    await fromHost('closed', id);
    expect(await change('searchSuggestion', false), isNull);
    await bridge.open(scheme, haptics: true);
    expect(requests.last['session'], isNot(id));
    await fromHost('closed', id);
    expect(await change('searchSuggestion', false, session: id), isNull);
    expect(bridge.snapshot, original);
    expect(await change('searchSuggestion', false), isNotNull);
  });

  test('failed persistence never reports a successful change', () async {
    final failing = PixelSearchPreferences(
      read: (field) => store[field]!,
      save: (_, _) => Future<void>.error(StateError('disk full')),
    );
    await failing.open(scheme, haptics: true);
    expect(await change('recordSearchHistory', false), isNull);
    expect(failing.snapshot['recordSearchHistory'], isTrue);
  });

  test('back while saving finishes one write without reviving the old window', () async {
    final gate = Completer<void>();
    final entered = Completer<void>();
    final slow = PixelSearchPreferences(
      read: (field) => store[field]!,
      save: (field, value) async {
        entered.complete();
        await gate.future;
        store[field] = value;
      },
    );
    await slow.open(scheme, haptics: true);
    final first = change('enableHotKey', false);
    await entered.future;
    expect(await change('searchSuggestion', false), isNull);
    await fromHost('closed', requests.single['session']);
    expect(slow.saving, isTrue);
    expect(await slow.open(scheme, haptics: true), isFalse);
    expect(requests, hasLength(1));
    gate.complete();
    expect(await first, isNull);
    expect(slow.saving, isFalse);
    await slow.open(scheme, haptics: true);
    expect((requests.last['values'] as Map)['enableHotKey'], isFalse);
    expect(store[SearchPreference.suggestion], isTrue);
  });

  test('unavailable host permits Flutter fallback and a later retry', () async {
    bus.setMockMethodCallHandler(channel, null);
    expect(await bridge.open(scheme, haptics: true), isFalse);
    bus.setMockMethodCallHandler(channel, (_) async => false);
    expect(await bridge.open(scheme, haptics: true), isFalse);
    bus.setMockMethodCallHandler(channel, (_) async => true);
    expect(await bridge.open(scheme, haptics: true), isTrue);
  });
}
