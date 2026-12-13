import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../widgets/app_toast_engine.dart';
import 'sanctuary_supabase_service.dart';

/// Tells an admin about crashes while the admin dashboard is open: a toast there, from
/// a realtime subscription to `crash_reports` (which only admins can read). The dashboard
/// starts and stops it, so nothing about crashes ever shows in the app itself, not even
/// to an admin using it normally. Repeats of a known crash stay quiet.
class CrashAlertListener {
  static final CrashAlertListener _instance = CrashAlertListener._();
  factory CrashAlertListener() => _instance;
  CrashAlertListener._();

  RealtimeChannel? _channel;

  /// Listeners for the admin dashboard, so its Crashes tab refreshes live.
  final ValueNotifier<int> revision = ValueNotifier(0);

  bool get isListening => _channel != null;

  void start() {
    final client = SanctuarySupabaseService().client;
    if (client == null || _channel != null) return;
    _channel = client
        .channel('admin-crash-alerts')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'crash_reports',
          callback: (payload) {
            revision.value++;
            if (payload.eventType != PostgresChangeEvent.insert) return;
            _alert(payload.newRecord);
          },
        )
        .subscribe();
  }

  Future<void> stop() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) await SanctuarySupabaseService().client?.removeChannel(channel);
  }

  void _alert(Map<String, dynamic> row) {
    final userReport = row['kind'] == 'user_report';
    final title = userReport ? 'New problem report' : 'App crash reported';
    final what = (row['error_type'] as String?) ?? 'Unknown error';
    final note = (row['user_note'] as String?)?.trim();
    final message = [
      if (note != null && note.isNotEmpty) '"${note.length > 90 ? '${note.substring(0, 90)}…' : note}"' else what,
      if (row['app_version'] != null) 'v${row['app_version']}',
      if (row['platform'] != null) row['platform'],
    ].join(' · ');
    AppToastEngine().notify(title: title, message: message, type: ToastType.alert, duration: const Duration(seconds: 6));
  }
}
