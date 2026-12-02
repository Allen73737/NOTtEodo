import 'package:flutter/material.dart';
import 'sanctuary_logger.dart';

/// Enterprise Error Boundary & Graceful Recovery Widget
/// Intercepts widget build errors, logs structured diagnostics,
/// and presents a dignified Haute Horlogerie recovery card.
class SanctuaryErrorBoundary extends StatefulWidget {
  final Widget child;
  final Widget Function(FlutterErrorDetails details)? errorBuilder;

  const SanctuaryErrorBoundary({
    super.key,
    required this.child,
    this.errorBuilder,
  });

  static SanctuaryErrorBoundaryState? of(BuildContext context) {
    return context.findAncestorStateOfType<SanctuaryErrorBoundaryState>();
  }

  @override
  State<SanctuaryErrorBoundary> createState() => SanctuaryErrorBoundaryState();
}

class SanctuaryErrorBoundaryState extends State<SanctuaryErrorBoundary> {
  static bool _inErrorBuilder = false;
  static int _detachedDepth = 0;

  /// Runs an offscreen widget render (such as home-screen widget snapshot capture)
  /// without letting errors in its isolated BuildOwner replace the main app UI.
  static Future<T> runDetached<T>(Future<T> Function() action) async {
    _detachedDepth++;
    try {
      return await action();
    } finally {
      _detachedDepth--;
    }
  }

  FlutterErrorDetails? _errorDetails;
  late final Widget Function(FlutterErrorDetails) _originalErrorWidgetBuilder;
  Object? _lastLoggedException;
  DateTime? _lastLoggedAt;

  @override
  void initState() {
    super.initState();
    _originalErrorWidgetBuilder = ErrorWidget.builder;
    ErrorWidget.builder = (FlutterErrorDetails details) {
      if (_inErrorBuilder) {
        return ErrorWidget(details.exception);
      }
      _inErrorBuilder = true;
      try {
        if (_detachedDepth > 0) {
          _logOnce(details);
          return ErrorWidget(details.exception);
        }
        if (mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _errorDetails == null) {
              setState(() {
                _errorDetails = details;
              });
            }
          });
        }
        return _buildEnterpriseFallback(context, details);
      } catch (_) {
        return ErrorWidget(details.exception);
      } finally {
        _inErrorBuilder = false;
      }
    };
  }

  @override
  void dispose() {
    ErrorWidget.builder = _originalErrorWidgetBuilder;
    super.dispose();
  }

  void reportError(FlutterErrorDetails details) {
    if (mounted) {
      setState(() {
        _errorDetails = details;
      });
    }
  }

  void resetError() {
    if (mounted) {
      setState(() {
        _errorDetails = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_errorDetails != null) {
      if (widget.errorBuilder != null) {
        return widget.errorBuilder!(_errorDetails!);
      }
      return _buildEnterpriseFallback(context, _errorDetails!);
    }

    return widget.child;
  }

  void _logOnce(FlutterErrorDetails details) {
    final now = DateTime.now();
    if (identical(_lastLoggedException, details.exception) &&
        _lastLoggedAt != null &&
        now.difference(_lastLoggedAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastLoggedException = details.exception;
    _lastLoggedAt = now;
    SanctuaryLogger().error(
      'ErrorBoundary',
      'UI Rendering Exception Intercepted',
      error: details.exception,
      stackTrace: details.stack,
    );
  }

  Widget _buildEnterpriseFallback(BuildContext context, FlutterErrorDetails details) {
    final isDark = (MediaQuery.maybePlatformBrightnessOf(context) ??
            View.maybeOf(context)?.platformDispatcher.platformBrightness ??
            WidgetsBinding.instance.platformDispatcher.platformBrightness) ==
        Brightness.dark;

    _logOnce(details);

    // Self-contained widget tree with explicit Directionality and no Scaffold/Material/Overlay
    // requirements so this fallback renders safely even when SanctuaryErrorBoundary sits above MaterialApp.
    return Directionality(
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      child: ColoredBox(
        color: isDark ? const Color(0xFF000000) : const Color(0xFFFAF7F0),
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 460),
            margin: const EdgeInsets.all(24),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF141416) : Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF8E2433), width: 1.5),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 18,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.shield_outlined,
                  size: 48,
                  color: Color(0xFF8E2433),
                  textDirection: TextDirection.ltr,
                ),
                const SizedBox(height: 16),
                const DefaultTextStyle(
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.1,
                    color: Color(0xFF8E2433),
                    decoration: TextDecoration.none,
                  ),
                  child: Text(
                    'Sanctuary equilibrium preserved',
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 10),
                DefaultTextStyle(
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: isDark ? Colors.white70 : Colors.black87,
                    decoration: TextDecoration.none,
                  ),
                  child: const Text(
                    'An unexpected rendering aberration was intercepted by the Enterprise Error Boundary. Your encrypted state remains pristine and undisturbed.',
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 20),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: resetError,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xFF8E2433),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.refresh,
                            size: 16,
                            color: Colors.white,
                            textDirection: TextDirection.ltr,
                          ),
                          SizedBox(width: 8),
                          DefaultTextStyle(
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.1,
                              color: Colors.white,
                              decoration: TextDecoration.none,
                            ),
                            child: Text('Restore equilibrium'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
