import 'dart:async';

import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:material_ui/material_ui.dart';

/// A visual response only. The InkWell remains the sole recognizer for card
/// actions, and its hit box doesn't change when the content scales down.
class FeedCardTarget extends StatefulWidget {
  const FeedCardTarget({
    super.key,
    required this.onTap,
    required this.onLongPress,
    this.onSecondaryTap,
    this.menu,
    required this.child,
  });

  final Future<void> Function() onTap;
  final VoidCallback onLongPress;
  final VoidCallback? onSecondaryTap;
  final Widget? menu;
  final Widget child;

  @override
  State<FeedCardTarget> createState() => _FeedCardTargetState();
}

class _FeedCardTargetState extends State<FeedCardTarget>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  AnimationController? _scale;
  int? _pointer;
  Offset _origin = Offset.zero;
  double _slop = kTouchSlop;
  bool _enabled = true;
  bool _observing = false;
  Timer? _hint;
  bool _waiting = false;
  int _ticket = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    _enabled = active && !MediaQuery.disableAnimationsOf(context);
    _slop = MediaQuery.gestureSettingsOf(context).touchSlop ?? kTouchSlop;
    if (!active) {
      _suspend();
    } else if (!_enabled) {
      _cancelPress();
    }
  }

  void _observe() {
    if (_observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(this);
  }

  // Observe only touched tiles. Never cancel the underlying card action.
  void _suspend() {
    _cancelPress();
    _ticket++;
    _hint?.cancel();
    _hint = null;
    _waiting = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    if (_waiting) {
      setState(_suspend);
    } else {
      _suspend();
    }
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null || event.buttons != kPrimaryButton) return;
    _observe();
    _pointer = event.pointer;
    _origin = event.position;
    if (_scale == null) {
      // Scrolling through a new row must not create an animation controller
      // per tile. Attach one only when that tile has actually been touched.
      setState(() => _scale = AnimationController(vsync: this, value: 1));
    }
    _scale!.animateTo(
      .985,
      duration: const Duration(milliseconds: 80),
      curve: Curves.easeOut,
    );
  }

  void _move(PointerMoveEvent event) {
    if (_pointer == event.pointer &&
        (event.position - _origin).distanceSquared > _slop * _slop) {
      _cancelPress();
    }
  }

  void _up(PointerUpEvent event) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    _scale!.animateTo(
      1,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
    );
  }

  void _cancelPress() {
    _pointer = null;
    if (_scale != null && (_scale!.isAnimating || _scale!.value != 1)) {
      _scale!.value = 1;
    }
  }

  Future<void> _tap() async {
    _observe();
    final ticket = ++_ticket;
    _hint?.cancel();
    _hint = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || ticket != _ticket) return;
      setState(() => _waiting = true);
      // A stalled lookup must never leave a permanent busy indicator. This
      // timer expires only the visual hint, not the underlying operation.
      _hint = Timer(const Duration(seconds: 5), () => _finish(ticket));
    });
    try {
      await widget.onTap();
    } finally {
      _finish(ticket);
    }
  }

  void _finish(int ticket) {
    if (!mounted || ticket != _ticket) return;
    _hint?.cancel();
    _hint = null;
    if (_waiting) setState(() => _waiting = false);
  }

  @override
  void dispose() {
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    _hint?.cancel();
    _pointer = null;
    _scale?.dispose();
    _scale = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final target = Listener(
      onPointerDown: _enabled ? _down : null,
      onPointerMove: _enabled ? _move : null,
      onPointerUp: _enabled ? _up : null,
      onPointerCancel: (event) {
        if (event.pointer == _pointer) _cancelPress();
      },
      child: InkWell(
        onTap: _tap,
        onTapCancel: _cancelPress,
        enableFeedback: false,
        onLongPress: widget.onLongPress,
        onSecondaryTap: widget.onSecondaryTap,
        borderRadius: const .all(.circular(20)),
        child: ScaleTransition(
          scale: _scale ?? kAlwaysCompleteAnimation,
          child: widget.child,
        ),
      ),
    );
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        Material(type: MaterialType.transparency, child: target),
        if (_waiting)
          PositionedDirectional(
            top: 8,
            start: 8,
            child: IgnorePointer(
              child: Semantics(
                liveRegion: true,
                label: '正在打开',
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(
                      Icons.hourglass_top_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ?widget.menu,
      ],
    );
  }
}
