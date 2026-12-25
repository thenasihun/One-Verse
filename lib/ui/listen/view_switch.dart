import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../widgets/line_icon.dart';

/// The three ways to follow a recitation, one screen each.
enum ListenView {
  player('Player', LineIcons.player),
  list('Ayah list', LineIcons.list),
  focus('Focus window', LineIcons.focus);

  final String label;

  /// Line icon path data (see [LineIcons]).
  final String icon;
  const ListenView(this.label, this.icon);
}

/// Player, Ayah list and Focus as three icons in a pill. The light thumb
/// slides to the chosen one with a small spring; a thin cut separates the
/// icons that are not next to it. Long press shows the name.
class ViewSwitch extends StatefulWidget {
  final ListenView value;
  final ValueChanged<ListenView> onChanged;
  const ViewSwitch({super.key, required this.value, required this.onChanged});

  @override
  State<ViewSwitch> createState() => _ViewSwitchState();
}

class _ViewSwitchState extends State<ViewSwitch> with SingleTickerProviderStateMixin {
  static const _tab = 52.0, _pad = 4.0;
  static const _spring = Cubic(0.34, 1.45, 0.55, 1);

  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late double _from = widget.value.index.toDouble();
  int? _tip;
  Timer? _hold, _hide;
  bool _held = false;

  @override
  void didUpdateWidget(ViewSwitch old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      // Where the thumb is now, on its way to the old value.
      _from = _posTo(old.value.index.toDouble());
      if (_calm) {
        _a.value = 1;
      } else {
        _a.forward(from: 0);
      }
    }
  }

  bool get _calm => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  double get _pos => _posTo(widget.value.index.toDouble());
  double _posTo(double to) => _from + (to - _from) * _spring.transform(_a.value);

  @override
  void dispose() {
    _hold?.cancel();
    _hide?.cancel();
    _a.dispose();
    super.dispose();
  }

  void _pick(ListenView v) {
    if (_held) {
      _held = false;
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _tip = null);
    if (v != widget.value) widget.onChanged(v);
  }

  void _down(int i) {
    _hold?.cancel();
    _hide?.cancel();
    _held = false;
    _hold = Timer(const Duration(milliseconds: 420), () {
      if (!mounted) return;
      _held = true;
      HapticFeedback.lightImpact();
      setState(() => _tip = i);
    });
  }

  void _up() {
    _hold?.cancel();
    _hide?.cancel();
    if (_tip != null) {
      _hide = Timer(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _tip = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    final sel = widget.value.index;
    return AnimatedBuilder(
      animation: _a,
      builder: (context, _) {
        final p = _pos;
        // A short squash while the thumb travels.
        final squash = _a.isAnimating ? 1 + 0.18 * math.sin(math.pi * _a.value.clamp(0.0, 1.0)) : 1.0;
        final moving = _a.isAnimating;
        return Container(
          height: 44,
          padding: const EdgeInsets.all(_pad),
          decoration: BoxDecoration(
            color: c.bg.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: c.fg.withValues(alpha: 0.18)),
          ),
          // A faint light along the inside of the top edge.
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0, 1 / 44, 2 / 44, 3 / 44],
              colors: [Colors.transparent, Colors.white.withValues(alpha: 0.06), Colors.white.withValues(alpha: 0.06), Colors.transparent],
            ),
          ),
          child: SizedBox(
            width: _tab * 3,
            child: Stack(clipBehavior: Clip.none, children: [
              // The cuts between icons, hidden next to the thumb.
              for (final at in [1, 2])
                Positioned(
                  left: _tab * at - 1,
                  top: 9,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: !moving && (sel == at || sel == at - 1) ? 0 : 1,
                    child: Container(width: 1, height: 16, color: c.fg.withValues(alpha: 0.22)),
                  ),
                ),
              Positioned(
                left: p * _tab - 2,
                top: -1,
                child: Transform.scale(
                  scaleX: squash,
                  child: Container(
                    width: _tab + 2,
                    height: 36,
                    decoration: BoxDecoration(
                      color: c.fg,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 4))],
                    ),
                  ),
                ),
              ),
              Row(children: [
                for (final v in ListenView.values)
                  Semantics(
                    button: true,
                    selected: v.index == sel,
                    label: v.label,
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _pick(v),
                      onTapDown: (_) => _down(v.index),
                      onTapUp: (_) => _up(),
                      onTapCancel: _up,
                      child: SizedBox(
                        width: _tab,
                        height: 34,
                        child: Center(child: LineIcon(v.icon, size: 21, color: Color.lerp(c.fg2, c.bg, (1 - (p - v.index).abs()).clamp(0.0, 1.0)))),
                      ),
                    ),
                  ),
              ]),
              if (_tip != null)
                // Its point just under the switch.
                Positioned(
                  left: _tab * _tip! + _tab / 2 - 60,
                  top: 46,
                  width: 120,
                  child: IgnorePointer(child: Center(child: _Tip(ListenView.values[_tip!].label))),
                ),
            ]),
          ),
        );
      },
    );
  }
}

class _Tip extends StatelessWidget {
  final String text;
  const _Tip(this.text);
  @override
  Widget build(BuildContext context) {
    final c = context.ov;
    return Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: c.fg,
          borderRadius: BorderRadius.circular(11),
          boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 24, offset: Offset(0, 10))],
        ),
        child: Text(text, style: T.ui(12.5, w: FontWeight.w800, color: c.bg)),
      ),
      // The point, centred on the top edge.
      Positioned(top: -5, child: Transform.rotate(angle: math.pi / 4, child: Container(width: 10, height: 10, color: c.fg))),
    ]);
  }
}
