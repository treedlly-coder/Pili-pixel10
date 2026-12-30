import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/utils/pixel_display.dart';
import 'package:material_ui/material_ui.dart';

class SetDisplayMode extends StatefulWidget {
  const SetDisplayMode({super.key, this.controller});

  final PixelDisplay? controller;

  @override
  State<SetDisplayMode> createState() => _SetDisplayModeState();
}

class _SetDisplayModeState extends State<SetDisplayMode> with WidgetsBindingObserver {
  late final _display = widget.controller ?? PixelDisplay.shared;
  DisplaySnapshot? _data;
  String? _pending;
  String? _error;
  int _ticket = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _display.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _display.removeListener(_refresh);
    super.dispose();
  }

  @override
  void didChangeMetrics() => _refresh();

  Future<void> _refresh() async {
    if (_pending != null) return;
    final ticket = ++_ticket;
    final next = await _display.readSettings();
    if (!mounted || ticket != _ticket) return;
    setState(() {
      _data = next;
      _error = next == null ? '暂时无法读取屏幕信息，请刷新重试。' : null;
    });
  }

  Future<void> _choose(String? key) async {
    if (key == null || key == _pending ||
        (_pending == null && key == _data?.selected && _data?.pending == false)) return;
    final ticket = ++_ticket;
    setState(() {
      _pending = key;
      _error = null;
    });
    final ok = await _display.select(key);
    if (!mounted || ticket != _ticket) return;
    final next = await _display.readSettings();
    if (!mounted || ticket != _ticket) return;
    setState(() {
      _pending = null;
      _data = next;
      _error = !ok ? '设置未能保存，请重试。'
          : next == null ? '暂时无法读取屏幕信息，请刷新重试。' : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final applying = _pending;
    final padding = MediaQuery.viewPaddingOf(context);
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('屏幕刷新率'),
        actions: [
          IconButton(
            tooltip: '刷新屏幕信息',
            icon: const Icon(Icons.refresh),
            onPressed: _pending == null ? _refresh : null,
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(padding.left, 0, padding.right, padding.bottom),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (data == null && _error == null) const LinearProgressIndicator(),
          if (data != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Text(
                '偏好　${applying == null ? data.preference : '正在应用 ${DisplaySnapshot.label(applying)}'}\n'
                '系统报告　${data.actual.toStringAsFixed(2)} Hz\n'
                '自动模式下触摸和滚动优先高刷新率，播放时根据帧率调整。'
                '温度升高或开启省电时交由系统调节。',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
            RadioGroup<String>(
              groupValue: applying ?? (data.pending ? null : data.selected),
              onChanged: _choose,
              child: Column(
                children: [
                  for (final mode in [DisplaySnapshot.auto, ...data.modes])
                    RadioListTile<String>(
                      value: mode,
                      title: Text(DisplaySnapshot.label(mode)),
                      subtitle: mode == data.active ? const Text('当前系统模式') : null,
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
