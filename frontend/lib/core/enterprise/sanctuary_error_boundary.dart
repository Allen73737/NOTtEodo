import 'package:flutter/material.dart';
import '../services/crash_reporter.dart';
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
      _logOnce(_errorDetails!);
      // Its own small app, so the report form has text fields, a keyboard and dialogs
      // even though this boundary sits above the main MaterialApp.
      return _CrashApp(onRestore: resetError);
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
    CrashReporter().record(details.exception, details.stack, source: 'error_boundary');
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

/// The full-screen crash page: the same recovery card, plus a way to tell the team
/// what happened. The crash itself has already been reported automatically.
class _CrashApp extends StatelessWidget {
  final VoidCallback onRestore;
  const _CrashApp({required this.onRestore});

  @override
  Widget build(BuildContext context) {
    final dark = (MediaQuery.maybePlatformBrightnessOf(context) ??
            WidgetsBinding.instance.platformDispatcher.platformBrightness) ==
        Brightness.dark;
    const oxblood = Color(0xFF8E2433);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        colorScheme: ColorScheme.fromSeed(seedColor: oxblood, brightness: dark ? Brightness.dark : Brightness.light),
        scaffoldBackgroundColor: dark ? Colors.black : const Color(0xFFFAF7F0),
      ),
      home: _CrashScreen(onRestore: onRestore, dark: dark),
    );
  }
}

class _CrashScreen extends StatefulWidget {
  final VoidCallback onRestore;
  final bool dark;
  const _CrashScreen({required this.onRestore, required this.dark});

  @override
  State<_CrashScreen> createState() => _CrashScreenState();
}

class _CrashScreenState extends State<_CrashScreen> {
  static const _oxblood = Color(0xFF8E2433);
  final _note = TextEditingController();
  final _email = TextEditingController();
  bool _open = false;
  bool _sending = false;
  String? _result;

  @override
  void dispose() {
    _note.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_note.text.trim().isEmpty) {
      setState(() => _result = 'Add a few words about what you were doing.');
      return;
    }
    setState(() {
      _sending = true;
      _result = null;
    });
    final sent = await CrashReporter().reportProblem(note: _note.text, email: _email.text);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _result = sent ? 'Sent. Thank you, the team will look into it.' : 'Saved. It will be sent as soon as you are online.';
      if (sent) _open = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.dark;
    final text = dark ? Colors.white70 : Colors.black87;
    final field = InputDecoration(
      isDense: true,
      filled: true,
      fillColor: dark ? const Color(0xFF1C1C20) : const Color(0xFFF6F2EA),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
    );
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 460),
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: dark ? const Color(0xFF141416) : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _oxblood, width: 1.5),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 18, offset: Offset(0, 8))],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.shield_outlined, size: 48, color: _oxblood),
                  const SizedBox(height: 16),
                  const Text(
                    'Sanctuary equilibrium preserved',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 0.1, color: _oxblood),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Something went wrong on this screen. Your data is safe, and a report has been sent to the team.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, height: 1.45, color: text),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: _oxblood, foregroundColor: Colors.white, shape: buttonShape),
                    onPressed: widget.onRestore,
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Restore equilibrium', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: dark ? const Color(0xFFD0485A) : _oxblood),
                    onPressed: () => setState(() {
                      _open = !_open;
                      _result = null;
                    }),
                    icon: Icon(_open ? Icons.expand_less : Icons.bug_report_outlined, size: 16),
                    label: const Text('Report this problem'),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: !_open
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: _note,
                                  minLines: 3,
                                  maxLines: 6,
                                  maxLength: 2000,
                                  textCapitalization: TextCapitalization.sentences,
                                  decoration: field.copyWith(hintText: 'What were you doing when this happened?'),
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _email,
                                  keyboardType: TextInputType.emailAddress,
                                  decoration: field.copyWith(hintText: 'Email, if you would like a reply (optional)'),
                                ),
                                const SizedBox(height: 12),
                                FilledButton(
                                  style: FilledButton.styleFrom(backgroundColor: _oxblood, foregroundColor: Colors.white, shape: buttonShape),
                                  onPressed: _sending ? null : _send,
                                  child: Text(_sending ? 'Sending…' : 'Send report'),
                                ),
                              ],
                            ),
                          ),
                  ),
                  if (_result != null) ...[
                    const SizedBox(height: 10),
                    Text(_result!, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: text)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
