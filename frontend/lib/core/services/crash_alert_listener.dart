import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../widgets/app_toast_engine.dart';
import 'device_notification_service.dart';
import 'sanctuary_supabase_service.dart';

/// Tells a signed-in admin about crashes the moment they are filed: a system
/// notification on the phone and a toast in the app, from a realtime subscription to
/// `crash_reports` (which only admins can read). Repeats of a known crash arrive as
/// updates and stay quiet; only a new kind of crash, or a user's own report, alerts.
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
    DeviceNotificationService().showSystemNotification(title: title, message: message);
    AppToastEngine().notify(title: title, message: message, type: ToastType.alert, duration: const Duration(seconds: 6));
  }
}
