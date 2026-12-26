import 'package:flutter/material.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/extension/dimension_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/pixel_session.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

String _clock(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

class PixelShelf extends StatefulWidget {
  const PixelShelf({super.key, required this.items, required this.session});
  final Iterable<BaseRcmdVideoItemModel> items;
  final PixelSession session;

  @override
  State<PixelShelf> createState() => _PixelShelfState();
}

class _PixelShelfState extends State<PixelShelf> {
  bool busy = false;
  Iterable<PixelClip> _pool(PixelSession s) sync* {
    if (s.resume case final last?) yield last;
    yield* s.queue;
    for (final m in widget.items.take(100)) {
      final id = m.bvid;
      final cid = m.cid;
      if (m.goto != 'av' || id == null || !id.startsWith('BV') ||
          cid == null || cid <= 0 || m.duration <= 0) continue;
      yield PixelClip(id, cid, m.title, m.owner.name ?? '', m.cover, m.duration,
        vertical: m.uri?.isVerticalFromUri ?? false);
    }
  }

  Future<void> _open({int? minutes, bool resume = false}) async {
    if (busy) return;
    final s = widget.session;
    if (s.generation != Accounts.feedGeneration) return;
    busy = true;
    pixelTouch(PixelTouch.soft);
    try {
      if (!resume) {
        if (minutes != null) s.minutes = minutes;
        final seen = <String>{};
        final videos = _pool(s).where((v) => s.remaining(v) > 0 && seen.add(v.bvid)).take(60).toList();
        final ok = await showModalBottomSheet<bool>(
          context: context, useSafeArea: true, isScrollControlled: true,
          useRootNavigator: true, showDragHandle: true,
          builder: (context) => FractionallySizedBox(heightFactor: .86,
            child: _Planner(session: s, pool: videos, generate: minutes != null)),
        );
        if (!mounted || ok != true) return;
      }
      if (s.generation != Accounts.feedGeneration || s.queue.isEmpty || !mounted ||
          ModalRoute.of(context)?.isCurrent == false) return;
      final run = PixelRun(s);
      final v = run.current;
      final pos = s.progress[v.bvid];
      await PageUtils.toVideoPage(bvid: v.bvid, cid: v.cid, cover: v.cover,
        title: v.title, isVertical: v.vertical,
        progress: pos == null ? null : pos * 1000,
        extraArguments: {'pixelRun': run});
    } finally {
      busy = false;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final c = Theme.of(context).colorScheme;
    final v = s.queue.firstOrNull;
    final active = s.queue.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(color: c.surfaceContainer, borderRadius: BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.playlist_play_rounded, color: c.primary, size: 27),
              const SizedBox(width: 8),
              Expanded(child: Text(active ? '本轮剩余 ${s.queue.length} 条' : '这次想看多久？',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
              TextButton(onPressed: () => _open(), child: Text(active ? '编辑看单' : '自己选')),
            ]),
            if (v != null)
              InkWell(onTap: () => _open(resume: true),
                borderRadius: BorderRadius.circular(16),
                child: Row(children: [
                  NetworkImgLayer(src: v.cover, width: 92, height: 56),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 5),
                    LinearProgressIndicator(value: 1 - s.remaining(v) / v.seconds),
                  ])),
                  IconButton.filled(tooltip: '继续本轮', onPressed: () => _open(resume: true),
                    icon: const Icon(Icons.play_arrow_rounded)),
                ]))
            else
              Row(children: [
                for (final n in [15,30,60])
                  Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        backgroundColor: n == s.minutes ? c.primary : c.secondaryContainer,
                        foregroundColor: n == s.minutes ? c.onPrimary : c.onSecondaryContainer,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(
                          left: Radius.circular(n == 15 ? 24 : 8),
                          right: Radius.circular(n == 60 ? 24 : 8))),
                      ),
                      onPressed: () => _open(minutes: n), child: Text('$n 分钟')))),
              ]),
          ])),
      ),
    );
  }
}

class _Planner extends StatefulWidget {
  const _Planner({required this.session, required this.pool, required this.generate});
  final PixelSession session;
  final List<PixelClip> pool;
  final bool generate;
  @override
  State<_Planner> createState() => _PlannerState();
}

class _PlannerState extends State<_Planner> {
  late final s = widget.session;
  late final q = s.queue;
  late final double rate = Pref.playSpeedDefault.clamp(.25, 5.0).toDouble();
  int offset = 0;
  List<PixelClip>? undo;
  String? message;

  @override
  void initState() {
    super.initState();
    if (widget.generate) _plan();
  }

  void _plan() {
    final result = s.suggest(widget.pool, rate, offset: offset++);
    if (result.isEmpty) {
      message = '没有能在这段时间看完的片子，可以手选或刷新推荐';
      return;
    }
    message = null;
    undo = q.toList();
    q..clear()..addAll(result);
  }

  Widget _item(PixelClip v, int i) {
    return Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
      NetworkImgLayer(src: v.cover, width: 80, height: 50),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        Text('${_clock((s.remaining(v)/rate).ceil())} · ${v.author}',
          maxLines: 1, overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall),
      ])),
      if (i > 0) IconButton(tooltip: '上移', icon: const Icon(Icons.arrow_upward_rounded),
        onPressed: () => setState(() {q.insert(i-1,q.removeAt(i));})),
      IconButton(tooltip: i < 0 ? '加入看单' : '移出看单',
        icon: Icon(i < 0 ? Icons.add_circle_outline_rounded : Icons.close_rounded),
        onPressed: i < 0 && q.length >= 6 ? null : () => setState(() {
          message = null;
          if (i < 0) {q.add(v);} else {q.removeAt(i);}
        })),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final used = (q.fold<int>(0, (t, v) => t + s.remaining(v)) / rate).ceil();
    final free = s.minutes * 60 - used;
    final extras = widget.pool.where((v) => !q.any((e) => v.bvid == e.bvid)).toList();
    return SafeArea(top: false, child: Padding(
      padding: const EdgeInsets.fromLTRB(18,0,18,10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: ListView(padding: EdgeInsets.zero, children: [
          Row(children: [
            const Expanded(child: Text('这一轮看什么', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold))),
            IconButton(tooltip: '收起，保留看单', icon: const Icon(Icons.keyboard_arrow_down_rounded),
              onPressed: () => Navigator.pop(context)),
          ]),
          Wrap(spacing: 8, children: [
            for (final n in [15,30,60])
              ChoiceChip(label: Text('$n 分钟'), selected: s.minutes == n,
                onSelected: (_) => setState(() {s.minutes = n; message = null;})),
          ]),
          const SizedBox(height: 10),
          DecoratedBox(decoration: BoxDecoration(color: c.secondaryContainer, borderRadius: BorderRadius.circular(24)),
            child: Padding(padding: const EdgeInsets.all(16), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('预计 ${_clock(used)}　·　${rate}×', style: TextStyle(fontSize: 22,
                  color: c.onSecondaryContainer, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                LinearProgressIndicator(value: (used / (s.minutes * 60)).clamp(0.0,1.0).toDouble(),
                  minHeight: 7, borderRadius: BorderRadius.circular(12), color: free < 0 ? c.error : c.primary),
                const SizedBox(height: 8),
                Text(free < 0 ? '超出 ${_clock(-free)} · 不会中途截断' : '还可安排 ${_clock(free)} · 播完即停',
                  style: TextStyle(color: free < 0 ? c.error : c.onSecondaryContainer)),
              ]))),
          Wrap(alignment: WrapAlignment.spaceBetween, children: [
            TextButton.icon(onPressed: () => setState(_plan),
              icon: const Icon(Icons.auto_awesome_rounded), label: Text(q.isEmpty ? '自动排单' : '按时长重排')),
            if (undo != null) TextButton(onPressed: () => setState(() {
              q..clear()..addAll(undo!); undo = null; message = null;
            }), child: const Text('撤销重排')),
            if (q.isNotEmpty) TextButton(onPressed: () => setState(() {
              undo = q.toList(); q.clear(); message = null;
            }), child: const Text('清空')),
          ]),
          if (message != null) Text(message!, style: TextStyle(color: c.error)),
          for (final (i,v) in q.indexed) _item(v,i),
          const Divider(),
          const Text('从推荐里选', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 5),
          Text('仅限本次运行 · 最多 6 条 · 按默认倍速估算，分集、续播与缓冲会影响实际用时。', style: Theme.of(context).textTheme.bodySmall),
          if (widget.pool.isEmpty) const Text('暂时没有可排入的普通视频，请刷新推荐后重试。'),
          ...extras.take(24).map((v) => _item(v,-1)),
        ])),
        FilledButton.icon(onPressed: q.isEmpty ? null : () => Navigator.pop(context, true),
          icon: const Icon(Icons.play_arrow_rounded), label: Text('进入播放 · ${q.length} 条 · ${_clock(used)}')),
      ])));
  }
}