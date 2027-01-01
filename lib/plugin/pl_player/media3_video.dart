part of 'media3_player.dart';

/// The texture remains owned by the native player across inline/fullscreen
/// transitions. Rebuild only on a frame, size or picture adjustment change.
final class VideoController {
  VideoController._(this.player);
  final Player player;
  static Future<VideoController> create(Player player) async => VideoController._(player);
}

class SimpleVideo extends StatelessWidget {
  const SimpleVideo({super.key, required this.controller, this.fill = const Color(0xff000000), this.aspectRatio});
  final VideoController controller;
  final Color fill;
  final double? aspectRatio;

  @override
  Widget build(BuildContext context) {
    final p = controller.player;
    return ListenableBuilder(
      listenable: p._visual,
      builder: (context, _) {
        final height = (p.state.height ?? 9).toDouble();
        final width = aspectRatio == null ? (p.state.width ?? 16).toDouble() : height * aspectRatio!;
        Widget frame = p.disposed || !p.state.hasFrame
            ? const SizedBox.expand()
            : Texture(textureId: p.textureId);
        final corrections = p._adjustments;
        final matrix = _colorMatrix(corrections);
        if (matrix != null) {
          frame = ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: frame);
        }
        return RotatedBox(
          quarterTurns: (corrections['rotation'] ?? 0) ~/ 90,
          child: SizedBox(width: width, height: height, child: ColoredBox(color: fill, child: frame)),
        );
      },
    );
  }

  // Apply corrections only when explicitly requested. Default rendering
  // consists of the texture itself without an offscreen filter layer.
  static List<double>? _colorMatrix(Map<String, int> controls) {
    double v(String name) => (controls[name] ?? 0) / 100;
    if (['brightness','contrast','saturation','gamma','hue'].every((k) => v(k) == 0)) return null;
    final contrast = 1 + v('contrast');
    final saturation = 1 + v('saturation');
    final angle = v('hue') * math.pi;
    final c = math.cos(angle) * saturation, s = math.sin(angle) * saturation;
    final offset = 127.5 * (1 - contrast + v('brightness')) +
        255 * (math.pow(.5, math.pow(2, -v('gamma'))) - .5);
    const luma = [.213, .715, .072];
    const rotations = [[-.213,-.715,.928],[.143,.140,-.283],[-.787,.715,.072]];
    return <double>[
      for (var i = 0; i < 3; i++) ...[
        for (var j = 0; j < 3; j++)
          contrast * (luma[j] * (1 - c) + (i == j ? c : 0.0) + rotations[i][j] * s),
        0.0, offset.toDouble(),
      ],
      0,0,0,1,0,
    ];
  }
}

typedef _Cue = ({int start, int end, String text});

final class _SubtitleTrack {
  int _revision = 0;
  List<_Cue> _cues = const [];
  List<int> _maxEnds = const [];
  static final _times = RegExp(r'(\d+(?::\d+){1,2}[.,]\d+)\s*-->\s*(\d+(?::\d+){1,2}[.,]\d+)');
  static int? _ms(String time) {
    final parts = time.replaceAll(',', '.').split(':');
    if (parts.length < 2 || parts.length > 3) return null;
    double total = 0;
    for (final part in parts) {
      final value = double.tryParse(part);
      if (value == null || value < 0 || !value.isFinite) return null;
      total = total * 60 + value;
    }
    final ms = total * 1000;
    return ms.isFinite ? ms.round() : null;
  }
  static List<_Cue> _parse(String raw) {
    final result = <_Cue>[];
    final lines = raw.replaceAll('\r', '').split('\n');
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final match = _times.firstMatch(line);
      int? from, to;
      String body;
      if (match != null) {
        from = _ms(match[1]!);
        to = _ms(match[2]!);
        final start = i + 1;
        while (i + 1 < lines.length && lines[i + 1].trim().isNotEmpty) {
          i++;
        }
        body = lines.sublist(start, i + 1).join('\n')
            .replaceAll(RegExp(r'<[^>]*>'), '')
            .replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&amp;', '&');
      } else if (line.startsWith('Dialogue:')) {
        final fields = line.split(',');
        if (fields.length < 10) continue;
        from = _ms(fields[1]);
        to = _ms(fields[2]);
        body = fields.skip(9).join(',').replaceAll(RegExp(r'\{[^}]*\}'), '')
            .replaceAll(r'\N', '\n').replaceAll(r'\n', '\n');
      } else {
        continue;
      }
      if (from != null && to != null && to > from && body.trim().isNotEmpty) {
        result.add((start: from, end: to, text: body.trim()));
      }
    }
    result.sort((a,b) => a.start.compareTo(b.start));
    return result;
  }

  Future<bool> load(String? source, bool Function() stillCurrent) async {
    final rev = ++_revision;
    List<_Cue> cues = const [];
    if (source != null) {
      try {
        final raw = source.startsWith('memory://')
            ? source.substring('memory://'.length)
            : await File(source).readAsString();
        if (rev != _revision || !stillCurrent()) return false;
        cues = _parse(raw);
        if (cues.isEmpty) return false;
      } catch (_) {
        return false;
      }
    }
    if (rev != _revision || !stillCurrent()) return false;
    _cues = cues;
    var maxEnd = 0;
    _maxEnds = [for (final cue in cues) maxEnd = math.max(maxEnd, cue.end)];
    return true;
  }

  String textAt(int ms) {
    var lo = 0, hi = _cues.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_cues[mid].start <= ms) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == 0 || _maxEnds[lo-1] <= ms) return '';
    final matches = <String>[];
    for (int i = lo - 1; i >= 0 && _maxEnds[i] > ms; i--) {
      if (_cues[i].end > ms) matches.add(_cues[i].text);
    }
    return matches.reversed.join('\n');
  }
}

final class SubtitleViewConfiguration {
  const SubtitleViewConfiguration({
    required this.style, required this.secondaryStyle, required this.padding,
    required this.spacing, this.strokeStyle, this.secondaryStrokeStyle,
  });
  final TextStyle style, secondaryStyle;
  final TextStyle? strokeStyle, secondaryStrokeStyle;
  final double spacing;
  final EdgeInsets padding;
}

class SubtitleView extends StatefulWidget {
  const SubtitleView({super.key, required this.controller, required this.configuration,
    required this.enableDragSubtitle, required this.onUpdatePadding});
  final VideoController controller;
  final SubtitleViewConfiguration configuration;
  final bool enableDragSubtitle;
  final ValueChanged<EdgeInsets> onUpdatePadding;
  @override
  State<SubtitleView> createState() => _SubtitleViewState();
}

class _SubtitleViewState extends State<SubtitleView> {
  double? _drag;
  Widget _line(String text, TextStyle style, TextStyle? stroke) {
    Widget draw(TextStyle s) => Text(text, style: s, textAlign: TextAlign.center,
      textScaler: TextScaler.noScaling);
    return stroke == null ? draw(style) : Stack(
      alignment: Alignment.center,
      children: [ExcludeSemantics(child: draw(stroke)), draw(style)],
    );
  }
  @override
  Widget build(BuildContext context) {
    final config = widget.configuration;
    final padding = config.padding.copyWith(bottom: _drag);
    return ValueListenableBuilder(
      valueListenable: widget.controller.player._captions,
      builder: (context, lines, _) {
        if (lines.$1.isEmpty && lines.$2.isEmpty) return const SizedBox.shrink();
        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: padding,
            child: GestureDetector(
              onVerticalDragUpdate: !widget.enableDragSubtitle ? null : (d) {
                setState(() => _drag = ((_drag ?? config.padding.bottom) - d.delta.dy).clamp(0.0, 200.0).toDouble());
              },
              onVerticalDragCancel: () => setState(() => _drag = null),
              onVerticalDragEnd: !widget.enableDragSubtitle ? null : (_) {
                widget.onUpdatePadding(config.padding.copyWith(bottom: _drag));
                setState(() => _drag = null);
              },
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (lines.$1.isNotEmpty) _line(lines.$1, config.style, config.strokeStyle),
                if (lines.$1.isNotEmpty && lines.$2.isNotEmpty) SizedBox(height: config.spacing),
                if (lines.$2.isNotEmpty) _line(lines.$2, config.secondaryStyle, config.secondaryStrokeStyle),
              ]),
            ),
          ),
        );
      },
    );
  }
}
