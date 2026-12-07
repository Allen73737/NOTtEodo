import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../editorial/editorial_mode.dart';
import '../state/app_settings.dart';
import '../widgets/app_toast_engine.dart';

/// Pinch-to-Flatten / Spread-to-Card Gesture Wrapper
///
/// Enables natural two-finger physical gesture navigation:
/// - Pinch Inward (< 0.85 scale with 2 fingers) on Cards View:
///   Fluidly dissolves bento containers and shadows into pure Editorial paper hairlines.
/// - Spread Outward (> 1.22 scale with 2 fingers) on Editorial View:
///   Expands the typographic lines back into tactile Cards.
///
/// It watches raw pointers instead of joining the gesture arena, so one-finger
/// scrolling, swipes and horizontal carousels underneath are never claimed by it (a
/// scale recognizer would win slightly diagonal drags and stall the scroll).
///
/// Can be toggled on/off in Settings ([UiPrefs.pinchToSwitchView], enabled by default).
class PinchViewSwitcher extends ConsumerStatefulWidget {
  final Widget child;

  const PinchViewSwitcher({super.key, required this.child});

  @override
  ConsumerState<PinchViewSwitcher> createState() => _PinchViewSwitcherState();
}

class _PinchViewSwitcherState extends ConsumerState<PinchViewSwitcher> {
  DateTime _lastToggle = DateTime.fromMillisecondsSinceEpoch(0);
  final Map<int, Offset> _pointers = {};

  /// Distance between the first two fingers when the second one landed.
  double? _startSpan;

  double? _span() {
    if (_pointers.length < 2) return null;
    final points = _pointers.values.take(2).toList();
    return (points[0] - points[1]).distance;
  }

  void _down(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2) _startSpan = _span();
  }

  void _move(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    final start = _startSpan;
    final span = _span();
    if (start == null || span == null || start < 20) return;
    _onScale(span / start);
  }

  void _up(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length < 2) _startSpan = null;
  }

  void _onScale(double scale) {
    final now = DateTime.now();
    if (now.difference(_lastToggle).inMilliseconds < 800) return;

    final s = ref.read(appSettingsProvider);
    final p = UiPrefs.of(s);
    if (!p.pinchToSwitchView) return;

    final currentStyle = s.cardStyle;

    // Pinch inward: Cards -> Editorial
    if (currentStyle == 'bento' && scale < 0.84) {
      _lastToggle = now;
      _startSpan = null;
      HapticFeedback.mediumImpact();
      toggleViewStyle(context, ref, to: 'editorial');
      if (mounted) {
        AppToastEngine().showToast(
          context,
          title: 'Editorial View',
          message: 'Words on paper · Minimalist typography',
        );
      }
    }
    // Spread outward: Editorial -> Cards
    else if (currentStyle == 'editorial' && scale > 1.22) {
      _lastToggle = now;
      _startSpan = null;
      HapticFeedback.mediumImpact();
      toggleViewStyle(context, ref, to: 'bento');
      if (mounted) {
        AppToastEngine().showToast(
          context,
          title: 'Cards View',
          message: 'Tactile bento pods with depth',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: widget.child,
    );
  }
}
