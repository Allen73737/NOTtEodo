import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../enterprise/app_config.dart';
import 'sanctuary_supabase_service.dart';

/// One crash or problem report, as queued on the device and sent to the server.
class CrashReport {
  final String kind; // 'crash' or 'user_report'
  final String signature;
  final String? errorType;
  final String? message;
  final String? stack;
  final String source;
  final String? userNote;
  final String? userEmail;
  final DateTime at;

  const CrashReport({
    required this.kind,
    required this.signature,
    required this.source,
    required this.at,
    this.errorType,
    this.message,
    this.stack,
    this.userNote,
    this.userEmail,
  });

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'signature': signature,
        'errorType': errorType,
        'message': message,
        'stack': stack,
        'source': source,
        'userNote': userNote,
        'userEmail': userEmail,
        'at': at.toIso8601String(),
      };

  factory CrashReport.fromJson(Map<String, dynamic> j) => CrashReport(
        kind: j['kind'] as String? ?? 'crash',
        signature: j['signature'] as String? ?? 'unknown',
        errorType: j['errorType'] as String?,
        message: j['message'] as String?,
        stack: j['stack'] as String?,
        source: j['source'] as String? ?? 'app',
        userNote: j['userNote'] as String?,
        userEmail: j['userEmail'] as String?,
        at: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
      );
}

/// Sends crashes to the admin as they happen, and lets people describe a problem.
///
/// Every uncaught error is turned into a short technical report (error type, a trimmed
/// message with emails and long numbers masked, and the stack) and queued on the device
/// in plain preferences, so a crash before unlock or sign-in is not lost. The queue is
/// sent through `report_crash()` (which works signed out and folds repeats together);
/// a new kind of crash also wakes the `notify-crash` function, which emails or pings
/// the admin. Debug builds keep their crashes on the device.
class CrashReporter {
  static final CrashReporter _instance = CrashReporter._();
  factory CrashReporter() => _instance;
  CrashReporter._();

  static const _queueKey = 'crash_queue_v1';
  static const _installKey = 'crash_install_id';
  static const _maxQueue = 25;

  /// The latest crash this session, offered to the reporting form.
  final ValueNotifier<CrashReport?> lastCrash = ValueNotifier(null);

  final Map<String, DateTime> _recent = {};
  bool _flushing = false;

  /// Records an uncaught error. Repeats of the same crash within five minutes are
  /// counted once.
  void record(Object error, StackTrace? stack, {required String source}) {
    try {
      final report = _build(error, stack, source: source);
      lastCrash.value = report;
      final seen = _recent[report.signature];
      final now = DateTime.now();
      if (seen != null && now.difference(seen) < const Duration(minutes: 5)) return;
      _recent[report.signature] = now;
      if (kDebugMode) return;
      unawaited(_enqueue(report).then((_) => flush()));
    } catch (_) {
      // Reporting must never cause a second failure.
    }
  }

  /// Sends what someone typed about a problem, with the last crash attached if any.
  /// Returns true when it reached the server (otherwise it waits in the queue).
  Future<bool> reportProblem({required String note, String? email, bool attachLastCrash = true}) async {
    final crash = attachLastCrash ? lastCrash.value : null;
    final report = CrashReport(
      kind: 'user_report',
      signature: crash?.signature ?? 'user:${_fold(note).hashCode.toRadixString(16)}',
      errorType: crash?.errorType,
      message: crash?.message,
      stack: crash?.stack,
      source: crash == null ? 'report_form' : 'crash_screen',
      userNote: note.trim().isEmpty ? null : _cut(note.trim(), 2000),
      userEmail: (email ?? '').trim().isEmpty ? null : _cut(email!.trim(), 320),
      at: DateTime.now(),
    );
    await _enqueue(report);
    return flush();
  }

  /// Sends everything queued. Returns true when the queue is empty afterwards.
  Future<bool> flush() async {
    if (_flushing) return false;
    final cloud = SanctuarySupabaseService();
    final client = cloud.client;
    if (!cloud.isInitialized || client == null) return false;
    _flushing = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final installId = await _installId(prefs);
      var queue = _read(prefs);
      while (queue.isNotEmpty) {
        final r = queue.first;
        final rows = await client.rpc('report_crash', params: {
          'p_kind': r.kind,
          'p_signature': r.signature,
          'p_error_type': r.errorType,
          'p_message': r.message,
          'p_stack': r.stack,
          'p_source': r.source,
          'p_app_version': AppConfig.appVersion,
          'p_platform': _platform(),
          'p_device_info': _device(),
          'p_user_note': r.userNote,
          'p_user_email': r.userEmail,
          'p_install_id': installId,
        });
        queue = queue.sublist(1);
        await _write(prefs, queue);
        final row = rows is List && rows.isNotEmpty ? rows.first : null;
        if (row is Map && row['is_new'] == true) {
          // Best effort: the dashboard still shows it if the alert cannot be sent.
          unawaited(client.functions
              .invoke('notify-crash', body: {'report_id': row['report_id']})
              .then((_) {}, onError: (_) {}));
        }
      }
      return true;
    } catch (e) {
      debugPrint('[CrashReporter] Will retry later: $e');
      return false;
    } finally {
      _flushing = false;
    }
  }

  CrashReport _build(Object error, StackTrace? stack, {required String source}) {
    final type = error.runtimeType.toString();
    final lines = (stack?.toString() ?? '').split('\n').where((l) => l.trim().isNotEmpty).toList();
    // The signature is the error type plus the first frames in the app's own code.
    final own = lines.where((l) => l.contains('package:notteodo/')).take(3).map((l) {
      final m = RegExp(r'package:notteodo/([^\s)]+)').firstMatch(l);
      return m?.group(1) ?? l.trim();
    }).toList();
    final signature = _cut([type, ...own].join('|'), 200);
    return CrashReport(
      kind: 'crash',
      signature: signature,
      errorType: _cut(type, 200),
      message: _scrub(error.toString()),
      stack: _cut(lines.take(40).join('\n'), 8000),
      source: source,
      at: DateTime.now(),
    );
  }

  /// Trims a message and masks what could be personal: emails and long numbers.
  static String _scrub(String text) {
    final masked = text
        .replaceAll(RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+'), '<email>')
        .replaceAll(RegExp(r'\d{6,}'), '<number>');
    return _cut(masked, 500);
  }

  static String _cut(String s, int max) => s.length <= max ? s : s.substring(0, max);

  static String _fold(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _platform() {
    if (kIsWeb) return 'web';
    try {
      return _cut('${Platform.operatingSystem} ${Platform.operatingSystemVersion}', 80);
    } catch (_) {
      return 'unknown';
    }
  }

  static String _device() {
    if (kIsWeb) return 'browser';
    try {
      return _cut('${Platform.operatingSystem} · ${Platform.localeName} · ${Platform.numberOfProcessors} cores', 300);
    } catch (_) {
      return 'unknown';
    }
  }

  Future<String> _installId(SharedPreferences prefs) async {
    final existing = prefs.getString(_installKey);
    if (existing != null) return existing;
    final rnd = math.Random.secure();
    final id = List.generate(16, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    await prefs.setString(_installKey, id);
    return id;
  }

  Future<void> _enqueue(CrashReport report) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final queue = [..._read(prefs), report];
      await _write(prefs, queue.length > _maxQueue ? queue.sublist(queue.length - _maxQueue) : queue);
    } catch (_) {}
  }

  List<CrashReport> _read(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(_queueKey);
      if (raw == null) return [];
      return (jsonDecode(raw) as List).map((e) => CrashReport.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _write(SharedPreferences prefs, List<CrashReport> queue) =>
      prefs.setString(_queueKey, jsonEncode(queue.map((r) => r.toJson()).toList()));
}
