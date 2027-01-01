import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/models_new/msg/msg_like/cursor.dart';
import 'package:PiliPlus/models_new/msg/msg_like/data.dart';
import 'package:PiliPlus/models_new/msg/msg_like/item.dart';
import 'package:PiliPlus/models_new/msg/msg_like/total.dart';
import 'package:PiliPlus/pages/dynamics_tab/controller.dart';
import 'package:PiliPlus/pages/msg_feed_top/like_me/controller.dart';
import 'package:PiliPlus/pages/rcmd/controller.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/config_archive.dart';
import 'package:PiliPlus/utils/login_utils.dart';
import 'package:PiliPlus/utils/pixel_policy.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:archive/archive.dart' show Archive, ArchiveFile;
import 'package:crypto/crypto.dart' show sha256;
import 'package:dio/dio.dart' show InterceptorsWrapper, Response;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _Likes extends LikeMeController {
  final requests = <Completer<LoadingState<MsgLikeData>>>[];
  @override
  Future<LoadingState<MsgLikeData>> customGetData() {
    final request = Completer<LoadingState<MsgLikeData>>();
    requests.add(request);
    return request.future;
  }

  void finish(int request, int id) {
    requests[request].complete(Success(MsgLikeData(
      total: Total(
        cursor: Cursor(id: id, time: id + 2, isEnd: false),
        items: [MsgLikeItem(id: id)],
      ),
    )));
  }
}

typedef _Cards = List<BaseRcmdVideoItemModel>;

class _Card extends Fake implements BaseRcmdVideoItemModel {}

class _Feed extends RcmdController {
  final requests = <Completer<LoadingState<_Cards>>>[];

  @override
  Future<LoadingState<_Cards>> customGetData({
    void Function(void Function())? stageSnapshot,
    FeedMeasurement? timing,
  }) {
    final request = Completer<LoadingState<_Cards>>();
    requests.add(request);
    return request.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('home07_');
    Hive.init(temp.path);
    GStorage.setting = await Hive.openBox<dynamic>('setting');
    GStorage.localCache = await Hive.openBox<dynamic>('local');
    GStorage.video = await Hive.openBox<dynamic>('video');
    // The anonymous account obtains its device cookies on first access.
    Request();
    Request.dio.interceptors
      ..clear()
      ..add(InterceptorsWrapper(onRequest: (options, handler) {
        handler.resolve(Response(
          requestOptions: options,
          statusCode: 200,
          data: const {'code': 0, 'data': {'b_3': 'test', 'b_4': 'test'}},
        ));
      }));
  });
  tearDownAll(() async {
    Request.dio.close(force: true);
    await Hive.close();
    await temp.delete(recursive: true);
  });

  test('WebView cleanup is confined to Bilibili business origins', () {
    expect(LoginUtils.isWebStorageTarget('https://www.bilibili.com'), isTrue);
    expect(LoginUtils.isWebStorageTarget('https://api.live.bilibili.com'), isTrue);
    for (final url in [null, 'https://passport.bilibili.com',
      'https://captcha.bilibili.com', 'https://bilibili.com.other.test',
      'https://notbilibili.com', 'https://other.test@www.bilibili.com',
      'file://www.bilibili.com']) {
      expect(LoginUtils.isWebStorageTarget(url), isFalse);
    }
  });

  test('weak network keeps cards and retries the same kind of request', () async {
    final feed = _Feed()..enableSaveLastData = false;
    addTearDown(feed.onClose);
    final first = _Card();
    final more = _Card();
    final initial = feed.onRefresh();
    feed.requests.single.complete(Success<_Cards>([first]));
    await initial;
    final append = feed.onLoadMore();
    feed.requests.last.complete(const Error('offline'));
    await append;
    expect(feed.retry.value, FeedRetry.append);
    await feed.onLoadMore();
    expect(feed.requests, hasLength(2));
    final retried = feed.retryVisibleFeed();
    feed.requests.last.complete(Success<_Cards>([more]));
    await retried;
    expect(feed.loadingState.value.data, [first, more]);
    final refresh = feed.onRefresh();
    feed.requests.last.complete(const Success<_Cards>([]));
    await refresh;
    expect(feed.retry.value, FeedRetry.refresh);
    expect(feed.loadingState.value.data, [first, more]);
  });

  test('refresh supersedes append and stale results cannot unlock it', () async {
    final feed = _Feed()..enableSaveLastData = false;
    addTearDown(feed.onClose);
    final initial = feed.onRefresh();
    feed.requests.single.complete(Success<_Cards>([_Card()]));
    await initial;
    final append = feed.onLoadMore();
    final refresh = feed.onRefresh();
    feed.requests[1].complete(Success<_Cards>([_Card()]));
    await append;
    expect(feed.isLoading, isTrue);
    final latest = _Card();
    feed.requests[2].complete(Success<_Cards>([latest]));
    await refresh;
    expect(feed.loadingState.value.data, [latest]);
  });

  test('changing feed owner drops visible cards before the next response', () async {
    final feed = _Feed();
    feed.onInit();
    addTearDown(feed.onClose);
    final initial = feed.queryData();
    expect(feed.requests, hasLength(1));
    feed.requests.single.complete(Success<_Cards>([_Card()]));
    await initial;
    await Accounts.forgetFeed();
    expect(feed.loadingState.value.dataOrNull, isNull);
    final next = feed.queryData();
    expect(feed.requests, hasLength(2));
    feed.requests.last.complete(const Error('offline'));
    await next;
    expect(feed.loadingState.value, isA<Error>());
  });

  test('likes refresh resets both cursors and rejects late pages', () async {
    final likes = _Likes();
    addTearDown(likes.onClose);
    final first = likes.onRefresh();
    likes.finish(0, 11);
    await first;
    final more = likes.onLoadMore();
    final fresh = likes.onRefresh();
    expect(likes.cursor, isNull);
    expect(likes.cursorTime, isNull);
    likes.finish(1, 22);
    await more;
    expect(likes.isLoading, isTrue);
    likes.finish(2, 33);
    await fresh;
    expect(likes.cursor, 33);
    expect(likes.loadingState.value.data.second.single.id, 33);
  });

  test('dynamic confirmation removes only the matching ID after reorder', () {
    final keep = DynamicItemModel.fromJson({'id_str': '2'});
    final rows = [keep, DynamicItemModel.fromJson({'id_str': '1'})];
    expect(DynamicsTabController.removeConfirmed(rows, 1), isTrue);
    expect(DynamicsTabController.removeConfirmed(rows, '1'), isFalse);
    expect(rows, [keep]);
  });

  test('a superseded short link cannot initiate routing', () async {
    expect(await PiliScheme.routePushFromUrl('https://b23.tv/old',
        current: () => false), isFalse);
  });

  test('legacy imports keep native buffering and drop retired engine keys', () async {
    const old = ['enableHA', 'hardwareDecoding', 'audioOutput', 'videoSync',
      'autosync', 'audioNormalization', 'fallbackNormalization'];
    await GStorage.importAllJsonSettings({
      GStorage.setting.name: {
        for (final key in old) key: 'obsolete',
        'bufferSize': 12.0,
        'bufferSec': 4.0,
      },
      GStorage.video.name: <String, dynamic>{},
    });
    expect(old.any(GStorage.setting.containsKey), isFalse);
    expect(GStorage.setting.get('bufferSize'), 12.0);
    expect(GStorage.setting.get('bufferSec'), 4.0);
  });

  test('manifest validates content and rejects missing or altered sections', () {
    const file = ConfigArchive.searchFileName;
    const body = '["word"]';
    Archive archive(String payload) =>
        Archive()..add(ArchiveFile.string(file, payload));
    final meta = {
      'files': [file],
      'formatVersion': 0x10001,
      'sha256': {file: sha256.convert(utf8.encode(body)).toString()},
    };
    expect(ConfigArchive.checkedPayloads(archive(body), meta)[file], ['word']);
    expect(() => ConfigArchive.checkedPayloads(Archive(), meta),
        throwsFormatException);
    expect(() => ConfigArchive.checkedPayloads(archive('[]'), meta),
        throwsFormatException);
    meta.remove('sha256');
    expect(() => ConfigArchive.checkedPayloads(archive(body), meta),
        throwsFormatException);
    meta['formatVersion'] = 0x10000;
    expect(ConfigArchive.checkedPayloads(archive(body), meta)[file], ['word']);
  });
}
