import 'package:flutter/widgets.dart';

/// An [AnimatedBuilder] for animations that run continuously (pulses, glows, spinners).
///
/// It paints on its own layer, so each frame of the loop repaints only this widget
/// instead of everything around it up to the nearest boundary — often the whole screen.
class LoopingAnimatedBuilder extends StatelessWidget {
  final Listenable animation;
  final TransitionBuilder builder;
  final Widget? child;

  const LoopingAnimatedBuilder({
    super.key,
    required this.animation,
    required this.builder,
    this.child,
  });

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: AnimatedBuilder(animation: animation, builder: builder, child: child),
      );
}
