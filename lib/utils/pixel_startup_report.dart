import 'package:PiliPlus/utils/pixel_playback.dart';

/// Reads existing startup notifications. No timers, player handles, addresses
/// or raw errors. An attempted switch alone does not prove a backup was opened.
final class StartupRouteReport {
  ({OpenReport row, int at, int? position, bool growth})? _primary;
  ({OpenReport row, String snapshot})? _failure;

  void observe(OpenReport? row, String event, int now) {
    if (row == null || row.advanced || row.manualRetries != 0) return;
    final trigger = row.triggerMs;
    if (trigger == null) return;
    if (event == 'V03 备用线路重试' && row.reopens == 0) {
      _primary = (
        row: row,
        at: now,
        position: row.observed,
        growth: row.firstGrowthMs != null,
      );
      return;
    }
    final first = _primary;
    if (event != 'V03 起播无进展' ||
        first == null ||
        !identical(first.row, row) ||
        row.reopens != 1 ||
        row.route != '备用线路' ||
        now < first.at) {
      return;
    }
    _primary = null;
    String position(int? value) => value == null ? '无正值采样' : '$value ms';
    // Position is reset on reopen. Growth is cumulative from the original
    // open, so never attribute a first growth signal to the new route.
    final growth = first.growth
        ? '切换前已观测'
        : row.firstGrowthMs != null
        ? '切换请求后首次观测'
        : '截至失败未观测';
    _failure = (
      row: row,
      snapshot:
          '最近一次备用线路 V03 · 主线路触发恢复 $trigger ms'
          '　位置 ${position(first.position)}\n'
          '切换请求至失败 ${now - first.at} ms（含换源）'
          '　备用位置 ${position(row.observed)}　缓冲增长 $growth',
    );
  }

  String get summary {
    final failure = _failure;
    if (failure == null) return '';
    final row = failure.row;
    final retry = row.manualRetries == 0 ? '' : '　手动重试 ${row.manualRetries} 次';
    final progress = row.advanced ? '已恢复推进' : '未确认推进';
    return '${failure.snapshot}$retry　$progress\n';
  }
}
